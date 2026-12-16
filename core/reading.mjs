// Fetching an article for the reading list: the page gives a title and a cover image, the cover is downloaded so the
// board can serve it itself.
//
// The title and the cover are read from the page's own metadata (og:title, msg_title for WeChat; og:image, msg_cdn_url
// for WeChat) because that is what the article itself says it is. A page without either is not an article we can list.

/** The browser a page expects; some hosts answer differently to a bare fetch */
export const UA = "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/131.0.0.0 Safari/537.36";

export const MAX_PAGE_BYTES = 10 * 1024 * 1024;
export const MAX_IMAGE_BYTES = 10 * 1024 * 1024;

async function readLimited(response, url, maxBytes, what) {
  const declared = Number(response.headers.get("content-length"));
  const over = () => new Error(`${url} 的${what}太大（超过 ${Math.floor(maxBytes / 1024 / 1024)} MB）`);
  if (Number.isFinite(declared) && declared > maxBytes) {
    try { await response.body?.cancel(); } catch {}
    throw over();
  }
  if (!response.body) {
    const bytes = Buffer.from(await response.arrayBuffer());
    if (bytes.length > maxBytes) throw over();
    return bytes;
  }
  const reader = response.body.getReader();
  const chunks = [];
  let size = 0;
  try {
    for (;;) {
      const { done, value } = await reader.read();
      if (done) break;
      if (!value?.byteLength) continue;
      size += value.byteLength;
      if (size > maxBytes) {
        try { await reader.cancel(); } catch {}
        throw over();
      }
      chunks.push(Buffer.from(value.buffer, value.byteOffset, value.byteLength));
    }
  } finally {
    reader.releaseLock();
  }
  return Buffer.concat(chunks, size);
}

/** Picks the first non-empty value of several meta tags, in order of preference */
function meta(html, patterns) {
  for (const p of patterns) {
    const m = html.match(p);
    if (m && m[1]) return m[1].trim();
  }
  return "";
}

/** The article's title, from og:title or the WeChat variable */
export function titleOf(html) {
  const t = meta(html, [
    /<meta[^>]+property=["']og:title["'][^>]+content=["']([^"']*)["']/i,
    /<meta[^>]+content=["']([^"']*)["'][^>]+property=["']og:title["']/i,
    /<meta[^>]+name=["']twitter:title["'][^>]+content=["']([^"']*)["']/i,
    /var\s+msg_title\s*=\s*['"]([^'"]{0,200})['"]/,
    /<title[^>]*>([\s\S]{0,200}?)<\/title>/i,
  ]);
  return t.replace(/\.html\(false\);?$/, "").replace(/&amp;/g, "&").replace(/&quot;/g, '"').replace(/&#39;/g, "'").trim();
}

/** The cover image's address, from og:image or the WeChat variable */
export function coverOf(html) {
  return meta(html, [
    /<meta[^>]+property=["']og:image["'][^>]+content=["']([^"']*)["']/i,
    /<meta[^>]+content=["']([^"']*)["'][^>]+property=["']og:image["']/i,
    /var\s+msg_cdn_url\s*=\s*["']([^"']+)["']/,
    /var\s+msg_cdn_url\s*=\s*'([^']+)'/,
  ]).replace(/&amp;/g, "&").trim();
}

/** The site's name, from og:site_name or the host */
export function sourceOf(html, url) {
  const s = meta(html, [
    /<meta[^>]+property=["']og:site_name["'][^>]+content=["']([^"']*)["']/i,
    /<meta[^>]+name=["']author["'][^>]+content=["']([^"']*)["']/i,
  ]);
  if (s) return s;
  try { return new URL(url).hostname.replace(/^www\./, ""); } catch { return ""; }
}

/** Downloads a page and returns its text; the HTML of a WeChat article is a few megabytes */
export async function fetchPage(url, timeoutMs = 20_000) {
  const r = await fetch(url, {
    headers: { "user-agent": UA, accept: "text/html,application/xhtml+xml" },
    signal: AbortSignal.timeout(timeoutMs),
  });
  if (!r.ok) throw new Error(`${url} 返回 HTTP ${r.status}`);
  const bytes = await readLimited(r, url, MAX_PAGE_BYTES, "页面");
  return new TextDecoder("utf-8").decode(bytes);
}

/** Downloads an image and returns its bytes */
export async function fetchImage(url, timeoutMs = 20_000) {
  const r = await fetch(url, { headers: { "user-agent": UA, referer: "https://mp.weixin.qq.com/" }, signal: AbortSignal.timeout(timeoutMs) });
  if (!r.ok) throw new Error(`${url} 返回 HTTP ${r.status}`);
  return readLimited(r, url, MAX_IMAGE_BYTES, "封面图片");
}
