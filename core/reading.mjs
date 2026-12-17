// Fetching an article for the reading list: the page gives a title and a cover image, the cover is downloaded so the
// board can serve it itself.
//
// The title and the cover are read from the page's own metadata (og:title, msg_title for WeChat; og:image, msg_cdn_url
// for WeChat) because that is what the article itself says it is. A page without either is not an article we can list.

import { renderInBrowser } from "./browser.mjs";

/** The browser a page expects; some hosts answer differently to a bare fetch */
export const UA = "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/131.0.0.0 Safari/537.36";

export const MAX_PAGE_BYTES = 10 * 1024 * 1024;
export const MAX_IMAGE_BYTES = 10 * 1024 * 1024;

const HTML_TYPES = new Set(["text/html", "application/xhtml+xml"]);
const SNIFF_BYTES = 512;

/** Maps an arXiv PDF link to its abs page; every other URL returns null. */
export function absUrlFor(raw) {
  let url;
  try { url = new URL(raw); } catch { return null; }
  if (url.protocol !== "http:" && url.protocol !== "https:") return null;
  const host = url.hostname.toLowerCase();
  if (host !== "arxiv.org" && !host.endsWith(".arxiv.org")) return null;
  const match = url.pathname.match(/^\/pdf\/(\d{4}\.\d{4,5}(?:v\d+)?)(?:\.pdf)?\/?$/);
  return match ? `https://arxiv.org/abs/${match[1]}` : null;
}

const mediaType = (response) => (response.headers.get("content-type") ?? "").split(";")[0].trim().toLowerCase();

async function cancelBody(response) {
  try { await response.body?.cancel(); } catch {}
}

// A site that answers with a bot challenge (Vercel's checkpoint, Cloudflare's interstitial) is not broken and not
// rate limited: it wants a browser. A plain fetch cannot pass that, so the error has to say so.
const CHALLENGE_MARKERS = [
  "security checkpoint",
  "just a moment",
  "checking your browser",
  "cf-browser-verification",
  "enable javascript and cookies",
];

function looksLikeChallenge(text) {
  const lower = String(text ?? "").toLowerCase();
  return CHALLENGE_MARKERS.some((marker) => lower.includes(marker));
}

/** Reads the first few kilobytes of a response and gives the rest of it back */
async function readHead(response, maxBytes = 4096) {
  if (!response.body) {
    try { return (await response.text()).slice(0, maxBytes); } catch { return ""; }
  }
  const reader = response.body.getReader();
  const chunks = [];
  let size = 0;
  try {
    for (;;) {
      const { done, value } = await reader.read();
      if (done) break;
      if (!value?.byteLength) continue;
      chunks.push(Buffer.from(value.buffer, value.byteOffset, value.byteLength));
      size += value.byteLength;
      if (size >= maxBytes) break;
    }
  } catch {
  } finally {
    try { await reader.cancel(); } catch {}
    reader.releaseLock();
  }
  return Buffer.concat(chunks, size).toString("utf8");
}

function binaryKind(bytes) {
  if (bytes.length >= 5 && bytes.subarray(0, 5).toString("ascii") === "%PDF-") return "pdf";
  if (bytes.length >= 3 && bytes[0] === 0xff && bytes[1] === 0xd8 && bytes[2] === 0xff) return "image";
  if (bytes.length >= 8 && bytes.subarray(0, 8).equals(Buffer.from([0x89, 0x50, 0x4e, 0x47, 0x0d, 0x0a, 0x1a, 0x0a]))) return "image";
  if (bytes.length >= 6) {
    const sig = bytes.subarray(0, 6).toString("ascii");
    if (sig === "GIF87a" || sig === "GIF89a") return "image";
  }
  if (bytes.length >= 12 && bytes.subarray(0, 4).toString("ascii") === "RIFF" && bytes.subarray(8, 12).toString("ascii") === "WEBP") return "image";
  if (bytes.includes(0)) return "binary";
  return "";
}

function nonHtmlError(contentType, kind) {
  const suffix = contentType && contentType !== "text/html" && contentType !== "application/xhtml+xml" ? `（${contentType}）` : "";
  const message = contentType === "application/pdf" || kind === "pdf"
    ? `这个链接是一份 PDF${suffix}，抓不到标题；给我它的网页版地址`
    : `这个链接不是 HTML${suffix}，抓不到标题`;
  // A link that is not an article is the caller's problem, not a failure of the board: the server answers 400.
  const error = new Error(message);
  error.notArticle = true;
  return error;
}

async function readPage(response, url) {
  const contentType = mediaType(response);
  if (contentType && !HTML_TYPES.has(contentType)) {
    await cancelBody(response);
    throw nonHtmlError(contentType, "");
  }
  const over = () => new Error(`${url} 的页面太大（超过 ${Math.floor(MAX_PAGE_BYTES / 1024 / 1024)} MB）`);
  if (!response.body) {
    const bytes = Buffer.from(await response.arrayBuffer());
    if (bytes.length > MAX_PAGE_BYTES) throw over();
    if (!contentType) {
      const kind = binaryKind(bytes);
      if (kind) throw nonHtmlError("", kind);
    }
    return bytes;
  }
  const declared = Number(response.headers.get("content-length"));
  if (Number.isFinite(declared) && declared > MAX_PAGE_BYTES) {
    await cancelBody(response);
    throw over();
  }
  const reader = response.body.getReader();
  const chunks = [];
  const sniffed = [];
  let sniffSize = 0;
  let sniffing = !contentType;
  let size = 0;
  try {
    for (;;) {
      const { done, value } = await reader.read();
      if (done) break;
      if (!value?.byteLength) continue;
      size += value.byteLength;
      if (size > MAX_PAGE_BYTES) {
        try { await reader.cancel(); } catch {}
        throw over();
      }
      const chunk = Buffer.from(value.buffer, value.byteOffset, value.byteLength);
      chunks.push(chunk);
      if (sniffing) {
        sniffed.push(chunk);
        sniffSize += chunk.length;
        if (sniffSize >= SNIFF_BYTES) {
          const kind = binaryKind(Buffer.concat(sniffed).subarray(0, SNIFF_BYTES));
          if (kind) {
            try { await reader.cancel(); } catch {}
            throw nonHtmlError("", kind);
          }
          sniffing = false;
          sniffed.length = 0;
        }
      }
    }
  } finally {
    reader.releaseLock();
  }
  if (sniffing) {
    const kind = binaryKind(Buffer.concat(sniffed));
    if (kind) throw nonHtmlError("", kind);
  }
  return Buffer.concat(chunks, size);
}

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

/** The cover image's address, from og:image or the WeChat variable, resolved against the page URL */
export function coverOf(html, pageUrl) {
  const image = meta(html, [
    /<meta[^>]+property=["']og:image["'][^>]+content=["']([^"']*)["']/i,
    /<meta[^>]+content=["']([^"']*)["'][^>]+property=["']og:image["']/i,
    /var\s+msg_cdn_url\s*=\s*["']([^"']+)["']/,
    /var\s+msg_cdn_url\s*=\s*'([^']+)'/,
  ]).replace(/&amp;/g, "&").trim();
  if (!image) return "";
  try {
    const resolved = new URL(image, pageUrl);
    return resolved.protocol === "http:" || resolved.protocol === "https:" ? resolved.href : "";
  } catch {
    return "";
  }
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
  if (!r.ok) {
    // A bot challenge answers with an error status and a page that asks for a browser. Read a little of it to tell
    // "the site is blocking us" from "the link is broken": the two need different advice.
    const head = await readHead(r);
    if (looksLikeChallenge(head) || (r.headers.get("x-vercel-mitigated") ?? "") === "challenge") {
      const error = new Error(`这个站点挡了自动抓取（机器人验证），抓不到标题`);
      error.challenge = true;
      throw error;
    }
    throw new Error(`${url} 返回 HTTP ${r.status}`);
  }
  const bytes = await readPage(r, url);
  return new TextDecoder("utf-8").decode(bytes);
}

/** Whether the browser fallback may run. The tests turn it off so they never open a browser. */
function browserFallbackAllowed() {
  return (process.env.TODO_READING_FALLBACK ?? "browser").toLowerCase() !== "none";
}

/** The article behind a link, rendered by a browser: for the sites a plain fetch cannot read. */
async function fetchWithBrowser(url, timeoutMs) {
  if (!browserFallbackAllowed()) return null;
  const rendered = await renderInBrowser(url, { timeoutMs: Math.max(timeoutMs, 20_000) });
  if (!rendered) return null;
  const title = titleOf(rendered.dom);
  if (!title) return null;
  return {
    title,
    coverUrl: coverOf(rendered.dom, url),
    coverBytes: rendered.screenshot,
    source: sourceOf(rendered.dom, url),
    url,
    viaBrowser: true,
  };
}

/** The article behind a link: its title, its cover and its source.
 *
 * An arXiv PDF link is answered by its abs page: the PDF carries no title we can read, and downloading several
 * megabytes of PDF only to find that out is wasteful.
 *
 * A site that answers with a bot challenge wants a browser, and a plain fetch is not one. Then the proxy reads the
 * page instead and can hand back a picture of it. */
export async function fetchArticle(url, timeoutMs = 20_000) {
  const abs = absUrlFor(url);
  const pageUrl = abs ?? url;
  try {
    const html = await fetchPage(pageUrl, timeoutMs);
    return {
      title: titleOf(html),
      coverUrl: coverOf(html, pageUrl),
      coverBytes: null,
      source: sourceOf(html, pageUrl),
      url: pageUrl,
      viaProxy: false,
    };
  } catch (err) {
    if (!err.challenge) throw err;
    // The site wants a browser, and a plain fetch is not one. A local headless Chrome is one, and it takes the same
    // network path as the user's browser: the page that opens for them opens here too.
    const rendered = await fetchWithBrowser(pageUrl, timeoutMs);
    if (!rendered) {
      const error = new Error(`${err.message}；换个能直接打开的地址，或者把标题贴给我`);
      error.challenge = true;
      throw error;
    }
    return rendered;
  }
}

/** Downloads an image and returns its bytes */
export async function fetchImage(url, timeoutMs = 20_000) {
  const r = await fetch(url, { headers: { "user-agent": UA, referer: "https://mp.weixin.qq.com/" }, signal: AbortSignal.timeout(timeoutMs) });
  if (!r.ok) throw new Error(`${url} 返回 HTTP ${r.status}`);
  return readLimited(r, url, MAX_IMAGE_BYTES, "封面图片");
}
