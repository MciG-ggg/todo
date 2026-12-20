// The API table: one line per endpoint.
// HANDLERS: handled directly; what they return is the response. A handler that reads the request body sets
// fn.needsBody = true, so unrelated POST endpoints keep ignoring their body.
// EDITS: the endpoints that change data, in core/edits.mjs (the demo site uses the same table in the browser); server.mjs runs
// each in one transaction (mutate), records who made the change and returns the whole updated document.
import * as L from "../lib.mjs";
import { syncCanvas, syncing, readState } from "../canvas-sync.mjs";
import { absUrlFor, fetchArticle, fetchImage, httpsFallback } from "../core/reading.mjs";
import { saveCover } from "../core/covers.mjs";
export { EDITS, match } from "../core/edits.mjs";

// POST /api/reading: fetch an article's title, source and cover, download the cover next to the board's data, and put
// the entry at the top of extras.readingList. The same URL twice replaces the old entry (newest version, on top).
// The fetch happens before mutate: mutate runs one synchronous transaction against SQLite.
function readingURL(raw) {
  const url = String(raw ?? "").trim();
  if (!url) throw L.fail(400, "reading 需要 url");
  if (url.length > 4096) throw L.fail(400, `链接太长（最多 4096 字符）：${url.slice(0, 80)}…`);
  let parsed;
  try { parsed = new URL(url); } catch { throw L.fail(400, `需要一个合法的 http(s) 链接：${url}`); }
  if ((parsed.protocol !== "http:" && parsed.protocol !== "https:") || !parsed.hostname) {
    throw L.fail(400, `需要一个 http(s) 链接：${url}`);
  }
  return url;
}

async function addReading(body, actor) {
  const url = readingURL(body?.url);
  let article;
  try {
    article = await fetchArticle(url);
  } catch (err) {
    // A link that is not an article (a PDF, a binary file) is the caller's problem: 400. A failed fetch is ours: 502.
    throw L.fail(err.notArticle ? 400 : 502, err.message);
  }
  const title = String(body?.title ?? "").trim() || article.title;
  if (!title) throw L.fail(400, `这个页面里找不到标题：${url}`);
  let cover = "";
  if (article.coverUrl) {
    // arXiv's abs page offers its site logo as og:image: that is arXiv's logo, not the paper's cover, but a picture
    // is better than an empty card, so it is kept.
    try { cover = saveCover(await fetchImage(article.coverUrl)); } catch {
      // A missing cover does not refuse the link: the entry still lists, just without a picture.
      cover = "";
    }
  }
  if (!cover && article.coverBytes) {
    // The site's own image is behind the same block as the page: the picture the browser took of the page is the cover.
    try { cover = saveCover(article.coverBytes); } catch { cover = ""; }
  }
  const entry = { url, title, cover, source: article.source, addedAt: new Date().toISOString() };
  return L.mutate((doc) => {
    const list = Array.isArray(doc.extras?.readingList) ? doc.extras.readingList : [];
    // The same paper twice is one entry: an arXiv PDF link and its abs page are the same paper, and so are the http
    // and https forms of one link.
    const canonical = readingKey(url);
    const rest = list.filter((e) => readingKey(e?.url ?? "") !== canonical);
    return L.patchExtras(doc, { readingList: [entry, ...rest] });
  }, actor);
}
addReading.needsBody = true;

function readingKey(url) {
  // The same article can arrive in several shapes: an arXiv PDF link and its abs page are one paper, and so are the
  // http and https forms of one link.
  return absUrlFor(url) ?? httpsFallback(url) ?? url;
}

function doneReading(body, actor) {
  const url = readingURL(body?.url);
  const key = readingKey(url);
  const readAt = new Date().toISOString();
  return L.mutate((doc) => {
    const list = Array.isArray(doc.extras?.readingList) ? doc.extras.readingList : [];
    let found = false;
    const next = list.map((entry) => {
      if (readingKey(entry?.url ?? "") !== key) return entry;
      found = true;
      return { ...entry, readAt };
    });
    if (!found) throw L.fail(404, `阅读清单里没有这条链接：${url}`);
    return L.patchExtras(doc, { readingList: next });
  }, actor);
}
doneReading.needsBody = true;

function unreadReading(body, actor) {
  const url = readingURL(body?.url);
  const key = readingKey(url);
  return L.mutate((doc) => {
    const list = Array.isArray(doc.extras?.readingList) ? doc.extras.readingList : [];
    let found = false;
    const next = list.map((entry) => {
      if (readingKey(entry?.url ?? "") !== key) return entry;
      found = true;
      if (entry.readAt === undefined) return entry;
      const { readAt, ...rest } = entry;
      return rest;
    });
    if (!found) throw L.fail(404, `阅读清单里没有这条链接：${url}`);
    return L.patchExtras(doc, { readingList: next });
  }, actor);
}
unreadReading.needsBody = true;

function removeReading(body, actor) {
  const url = readingURL(body?.url);
  const key = readingKey(url);
  return L.mutate((doc) => {
    const list = Array.isArray(doc.extras?.readingList) ? doc.extras.readingList : [];
    const next = list.filter((entry) => readingKey(entry?.url ?? "") !== key);
    if (next.length === list.length) throw L.fail(404, `阅读清单里没有这条链接：${url}`);
    return L.patchExtras(doc, { readingList: next });
  }, actor);
}
removeReading.needsBody = true;

export const HANDLERS = {
  "GET /api/health": () => ({ ok: true }),
  "GET /api/todo": () => L.load(),
  "POST /api/reading": addReading,
  "POST /api/reading/done": doneReading,
  "POST /api/reading/unread": unreadReading,
  "POST /api/reading/remove": removeReading,
  // Canvas assignment sync: the state of the last run; read Canvas once and merge it in (only one run at a time: clicking again
  // gets the result of the same run)
  "GET /api/canvas": async () => ({ ...(await readState()), running: syncing() }),
  "POST /api/canvas/sync": async () => {
    const r = await syncCanvas();
    if (!r.ok) throw L.fail(502, r.error);
    return r;
  },
};
