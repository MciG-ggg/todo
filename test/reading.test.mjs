// POST /api/reading and the #reading web deep link.
import { test, before, after } from "node:test";
import assert from "node:assert/strict";
import { existsSync, readdirSync } from "node:fs";
import { join } from "node:path";
import { startServer } from "./helpers.mjs";
import { COVER_BYTES, COVER_GIF_BYTES, startReadingFixture } from "./reading-fixture.mjs";
import { coverExt } from "../core/covers.mjs";
import { absUrlFor, fetchPage, httpsFallback } from "../core/reading.mjs";
import { renderInBrowser } from "../core/browser.mjs";

// The fallback for a site that blocks a plain fetch opens a browser. The tests must not reach the outside world and
// must not open a browser, so the fallback is off here; the browser itself is tested on its own below.
process.env.TODO_READING_FALLBACK = "none";

let srv;
let fixture;

const req = async (method, path, body, headers = {}) => {
  const r = await fetch(srv.base + path, {
    method,
    headers: { "content-type": "application/json", ...headers },
    body: body === undefined ? undefined : JSON.stringify(body),
  });
  return { status: r.status, body: await r.json() };
};
const readingList = async () => (await req("GET", "/api/todo")).body.extras?.readingList ?? [];

before(async () => {
  fixture = await startReadingFixture();
  srv = await startServer({ data: { sections: [], groups: [], items: [] } });
});
after(async () => {
  srv?.stop();
  await fixture?.close();
});

test("POST /api/reading 新增：抓标题、来源、封面落盘，条目进 extras.readingList", async () => {
  const url = fixture.post("a");
  const before = (await req("GET", "/api/todo")).body.rev;
  const { status, body } = await req("POST", "/api/reading", { url }, { "x-actor": "codex" });

  assert.equal(status, 200);
  assert.ok(body.rev > before);
  const entry = body.extras.readingList[0];
  assert.equal(entry.url, url);
  assert.equal(entry.title, "第一篇");
  assert.equal(entry.source, "示例站");
  assert.match(entry.cover, /^\/covers\/[0-9a-f]{20}\.png$/);
  assert.ok(Date.parse(entry.addedAt));

  const doc = await req("GET", "/api/todo");
  assert.deepEqual(doc.body.extras.readingList, body.extras.readingList, "GET /api/todo sees the same entry");

  const cover = await fetch(srv.base + entry.cover);
  assert.equal(cover.status, 200);
  assert.equal(cover.headers.get("content-type"), "image/png");
  assert.deepEqual(Buffer.from(await cover.arrayBuffer()), COVER_BYTES);

  const log = srv.log().at(-1);
  assert.equal(log.actor, "codex");
  assert.equal(log.op, "extras");
});

test("同一 URL 再抓一次：替换旧条目并置顶；别的 URL 保留", async () => {
  await req("POST", "/api/reading", { url: fixture.post("b") });
  let list = await readingList();
  assert.deepEqual(list.map((e) => e.title), ["第二篇", "第一篇"]);

  fixture.setTitle("a", "第一篇（更新）");
  const r = await req("POST", "/api/reading", { url: fixture.post("a") });
  assert.equal(r.status, 200);
  list = r.body.extras.readingList;
  assert.deepEqual(list.map((e) => e.title), ["第一篇（更新）", "第二篇"], "same URL replaced and on top");
  assert.equal(list.filter((e) => e.url === fixture.post("a")).length, 1, "no duplicate for the same URL");
});

test("POST /api/reading/done 保留条目并写入 readAt；remove 删除；找不到返回 404", async () => {
  const url = fixture.post("b");
  const done = await req("POST", "/api/reading/done", { url });
  assert.equal(done.status, 200);
  const entry = done.body.extras.readingList.find((e) => e.url === url);
  assert.ok(entry, "a read entry stays in the data");
  assert.ok(Number.isFinite(Date.parse(entry.readAt)), "readAt is an ISO timestamp");

  const seen = await req("GET", "/api/todo");
  assert.equal(seen.body.extras.readingList.find((e) => e.url === url)?.readAt, entry.readAt, "GET /api/todo sees readAt");

  const removed = await req("POST", "/api/reading/remove", { url });
  assert.equal(removed.status, 200);
  assert.equal(removed.body.extras.readingList.some((e) => e.url === url), false, "remove deletes the entry");

  const missing = await req("POST", "/api/reading/remove", { url });
  assert.equal(missing.status, 404);
  assert.ok(missing.body.error.includes(url), `error says which link is missing: ${missing.body.error}`);

  const missingDone = await req("POST", "/api/reading/done", { url: "https://example.com/not-in-list" });
  assert.equal(missingDone.status, 404);
  assert.ok(missingDone.body.error.includes("https://example.com/not-in-list"));
});

test("POST /api/reading/unread 清掉 readAt、保留位置和其它字段；找不到返回 404", async () => {
  const url = fixture.post("cli");
  const added = await req("POST", "/api/reading", { url });
  assert.equal(added.status, 200);
  const beforeEntry = added.body.extras.readingList.find((e) => e.url === url);
  const done = await req("POST", "/api/reading/done", { url });
  assert.equal(done.status, 200);
  const readEntry = done.body.extras.readingList.find((e) => e.url === url);
  assert.ok(readEntry.readAt, "done writes readAt");

  const unread = await req("POST", "/api/reading/unread", { url }, { "x-actor": "dsh" });
  assert.equal(unread.status, 200);
  const entry = unread.body.extras.readingList.find((e) => e.url === url);
  assert.ok(entry, "the entry stays in the list");
  assert.equal("readAt" in entry, false, "readAt is removed, so the entry is unread again");
  assert.equal(entry.title, readEntry.title, "title is untouched");
  assert.equal(entry.cover, readEntry.cover, "cover is untouched");
  assert.equal(entry.source, readEntry.source, "source is untouched");
  assert.equal(entry.addedAt, beforeEntry.addedAt, "addedAt is untouched");
  assert.equal(
    unread.body.extras.readingList.findIndex((e) => e.url === url),
    done.body.extras.readingList.findIndex((e) => e.url === url),
    "the entry keeps its place in the list"
  );

  const unreadAgain = await req("POST", "/api/reading/unread", { url });
  assert.equal(unreadAgain.status, 200, "unreading an already unread entry is a no-op");
  assert.equal(unreadAgain.body.extras.readingList.find((e) => e.url === url).readAt, undefined);

  const missing = await req("POST", "/api/reading/unread", { url: "https://example.com/not-in-list" });
  assert.equal(missing.status, 404);
  assert.ok(missing.body.error.includes("https://example.com/not-in-list"));
});

test("抓不到标题或抓取失败要报错，不静默跳过；封面抓不到不影响加入", async () => {
  const untitled = await req("POST", "/api/reading", { url: fixture.post("untitled") });
  assert.equal(untitled.status, 400);
  assert.match(untitled.body.error, /找不到标题/);

  const boom = await req("POST", "/api/reading", { url: fixture.post("boom") });
  assert.equal(boom.status, 502);
  assert.match(boom.body.error, /HTTP 500/);

  const badCover = await req("POST", "/api/reading", { url: fixture.post("bad-cover") });
  assert.equal(badCover.status, 200);
  const entry = badCover.body.extras.readingList.find((e) => e.url === fixture.post("bad-cover"));
  assert.equal(entry.title, "没有封面的文章");
  assert.equal(entry.cover, "");
});

test("非 http(s) 链接和缺少 url 被拒", async () => {
  const ftp = await req("POST", "/api/reading", { url: "ftp://example.com/a" });
  assert.equal(ftp.status, 400);
  assert.match(ftp.body.error, /http\(s\)/);

  const empty = await req("POST", "/api/reading", { url: "   " });
  assert.equal(empty.status, 400);

  const missing = await req("POST", "/api/reading", {});
  assert.equal(missing.status, 400);
  assert.match(missing.body.error, /url/);
});

test("arXiv 的 PDF 链接映射到 abs 页；别的链接不映射", () => {
  assert.equal(absUrlFor("https://arxiv.org/pdf/2607.01088"), "https://arxiv.org/abs/2607.01088");
  assert.equal(absUrlFor("https://arxiv.org/pdf/2607.01088v2"), "https://arxiv.org/abs/2607.01088v2");
  assert.equal(absUrlFor("https://arxiv.org/pdf/2607.01088.pdf"), "https://arxiv.org/abs/2607.01088");
  assert.equal(absUrlFor("https://export.arxiv.org/pdf/2607.01088"), "https://arxiv.org/abs/2607.01088");
  assert.equal(absUrlFor("https://arxiv.org/abs/2607.01088"), null);
  assert.equal(absUrlFor("https://example.com/pdf/2607.01088"), null);
  assert.equal(absUrlFor("https://arxiv.org/pdf/notanid"), null);
  assert.equal(absUrlFor("not a url"), null);
});

test("httpsFallback：只把 http 换成 https，其余返回 null", () => {
  assert.equal(httpsFallback("http://arxiv.org/abs/2611.18562"), "https://arxiv.org/abs/2611.18562");
  assert.equal(httpsFallback("http://example.com/a?b=1#c"), "https://example.com/a?b=1#c");
  assert.equal(httpsFallback("https://arxiv.org/abs/2611.18562"), null);
  assert.equal(httpsFallback("ftp://example.com/a"), null);
  assert.equal(httpsFallback("not a url"), null);
});

test("fetchPage：http 连接失败后改用 https 重试，成功就用它", async () => {
  const oldFetch = globalThis.fetch;
  const calls = [];
  globalThis.fetch = async (url) => {
    calls.push(String(url));
    if (String(url).startsWith("http://")) {
      throw Object.assign(new TypeError("fetch failed"), {
        cause: Object.assign(new Error("connect ECONNREFUSED"), { code: "ECONNREFUSED" }),
      });
    }
    return new Response('<html><head><meta property="og:title" content="HTTPS 成功"></head></html>', {
      status: 200,
      headers: { "content-type": "text/html; charset=utf-8" },
    });
  };
  try {
    const html = await fetchPage("http://example.test/a?x=1");
    assert.match(html, /HTTPS 成功/);
    assert.deepEqual(calls, ["http://example.test/a?x=1", "https://example.test/a?x=1"]);
  } finally {
    globalThis.fetch = oldFetch;
  }
});

test("fetchPage：HTTP 4xx 不触发 https 重试", async () => {
  const oldFetch = globalThis.fetch;
  let calls = 0;
  globalThis.fetch = async () => {
    calls += 1;
    return new Response("not found", { status: 404, headers: { "content-type": "text/html; charset=utf-8" } });
  };
  try {
    await assert.rejects(fetchPage("http://example.test/missing"), /返回 HTTP 404/);
    assert.equal(calls, 1);
  } finally {
    globalThis.fetch = oldFetch;
  }
});

test("fetchPage：连接失败说清主机、URL 和底层原因代码", async () => {
  const oldFetch = globalThis.fetch;
  globalThis.fetch = async () => {
    throw Object.assign(new TypeError("fetch failed"), {
      cause: Object.assign(new Error("connect ECONNREFUSED"), { code: "ECONNREFUSED" }),
    });
  };
  try {
    await assert.rejects(fetchPage("https://example.com/a"), (err) => {
      assert.equal(err.message, "连不上 example.com（https://example.com/a）：连不上主机（ECONNREFUSED）");
      assert.equal(err.network, true);
      assert.equal(err.code, "ECONNREFUSED");
      return true;
    });
  } finally {
    globalThis.fetch = oldFetch;
  }
});

test("fetchPage：http 回退 https 也失败时，错误仍指向用户给的 http 链接", async () => {
  const oldFetch = globalThis.fetch;
  const calls = [];
  globalThis.fetch = async (url) => {
    calls.push(String(url));
    throw Object.assign(new TypeError("fetch failed"), {
      cause: Object.assign(new Error("getaddrinfo ENOTFOUND example.test"), { code: "ENOTFOUND" }),
    });
  };
  try {
    await assert.rejects(fetchPage("http://example.test/a"), (err) => {
      assert.equal(err.message, "连不上 example.test（http://example.test/a）：找不到主机（ENOTFOUND）");
      return true;
    });
    assert.deepEqual(calls, ["http://example.test/a", "https://example.test/a"]);
  } finally {
    globalThis.fetch = oldFetch;
  }
});

test("PDF 链接：报清楚的错，不是含糊的「找不到标题」", async () => {
  const { status, body } = await req("POST", "/api/reading", { url: fixture.post("pdf") });
  assert.equal(status, 400);
  assert.match(body.error, /PDF/);
  assert.match(body.error, /网页版地址/);
});

test("相对路径的 og:image 按页面地址解析，封面照常落盘", async () => {
  const url = fixture.post("rel");
  const { status, body } = await req("POST", "/api/reading", { url });
  assert.equal(status, 200);
  const entry = body.extras.readingList.find((e) => e.url === url);
  assert.equal(entry.title, "相对封面");
  assert.match(entry.cover, /^\/covers\/[0-9a-f]{20}\.png$/);
  const cover = await fetch(srv.base + entry.cover);
  assert.equal(cover.status, 200);
  assert.deepEqual(Buffer.from(await cover.arrayBuffer()), COVER_BYTES);
});

test("浏览器兜底：没有浏览器时安静地失败，不抛异常", async () => {
  assert.equal(await renderInBrowser("https://example.com", { chrome: "/nonexistent/chrome" }), null);
});

test("挡抓的站点：报清楚的错，不是「返回 HTTP 429」", async () => {
  const { status, body } = await req("POST", "/api/reading", { url: fixture.post("challenge") });
  assert.equal(status, 502);
  assert.match(body.error, /机器人验证/);
  assert.doesNotMatch(body.error, /HTTP 429/);
});

test("URL 校验：畸形、非 http(s) 和超过 4096 字符的链接都在参数边界返回 400", async () => {
  for (const url of ["https://", "http://", "ftp://example.com/a", "javascript:alert(1)", "not a url"]) {
    const r = await req("POST", "/api/reading", { url });
    assert.equal(r.status, 400, `${url} must be rejected before fetching`);
  }
  const long = await req("POST", "/api/reading", { url: `https://example.com/${"a".repeat(4100)}` });
  assert.equal(long.status, 400);
  assert.match(long.body.error, /太长/);
});

test("响应体上限：页面超过 10 MB 报 502；封面超过 10 MB 降级成无封面", async () => {
  const page = await req("POST", "/api/reading", { url: `${fixture.base}/huge-page` });
  assert.equal(page.status, 502);
  assert.match(page.body.error, /页面太大/);

  const image = await req("POST", "/api/reading", { url: fixture.post("huge-image") });
  assert.equal(image.status, 200);
  const entry = image.body.extras.readingList.find((e) => e.url === fixture.post("huge-image"));
  assert.equal(entry.title, "超大封面");
  assert.equal(entry.cover, "");
});

test("封面按魔数嗅探：GIF 能服务，伪装 content-type 的 PNG 仍保存，未知字节拒绝存盘", async () => {
  assert.equal(coverExt(COVER_BYTES), ".png");
  assert.equal(coverExt(COVER_GIF_BYTES), ".gif");
  assert.equal(coverExt(Buffer.from("not an image")), "");

  const gif = await req("POST", "/api/reading", { url: fixture.post("gif") });
  assert.equal(gif.status, 200);
  const gifEntry = gif.body.extras.readingList.find((e) => e.url === fixture.post("gif"));
  assert.match(gifEntry.cover, /^\/covers\/[0-9a-f]{20}\.gif$/);
  const gifRes = await fetch(srv.base + gifEntry.cover);
  assert.equal(gifRes.status, 200);
  assert.equal(gifRes.headers.get("content-type"), "image/gif");
  assert.deepEqual(Buffer.from(await gifRes.arrayBuffer()), COVER_GIF_BYTES);

  const disguised = await req("POST", "/api/reading", { url: fixture.post("disguised") });
  assert.equal(disguised.status, 200);
  const disguisedEntry = disguised.body.extras.readingList.find((e) => e.url === fixture.post("disguised"));
  assert.match(disguisedEntry.cover, /^\/covers\/[0-9a-f]{20}\.png$/);
  assert.equal((await fetch(srv.base + disguisedEntry.cover)).status, 200);

  const invalid = await req("POST", "/api/reading", { url: fixture.post("invalid-cover") });
  assert.equal(invalid.status, 200);
  const invalidEntry = invalid.body.extras.readingList.find((e) => e.url === fixture.post("invalid-cover"));
  assert.equal(invalidEntry.cover, "");
  const covers = join(srv.dir, "covers");
  const files = existsSync(covers) ? readdirSync(covers) : [];
  assert.equal(files.some((name) => name.endsWith(".bin")), false, "unknown image bytes must not leave a .bin file");
});

test("数据层只保留空串或 /covers/ 相对路径的 cover，拒绝远程热链和目录穿越", async () => {
  const r = await req("PATCH", "/api/extras", {
    readingList: [
      { url: "https://example.com/ok", title: "ok", cover: "/covers/a.jpg" },
      { url: "https://example.com/remote", title: "remote", cover: "https://img.example.com/a.jpg" },
      { url: "https://example.com/traversal", title: "trav", cover: "/covers/../secret.jpg" },
      { url: "https://example.com/blank", title: "blank", cover: "" },
      { url: "https://example.com/noslash", title: "noslash", cover: "covers/a.jpg" },
    ],
  });
  assert.equal(r.status, 200);
  assert.deepEqual(r.body.extras.readingList.map((e) => e.cover), ["/covers/a.jpg", "", "", "", ""]);
});

test("POST /api/canvas/sync 不读取/解析不相关的请求体，不会因非 JSON body 变成 400", async () => {
  const r = await fetch(srv.base + "/api/canvas/sync", {
    method: "POST",
    headers: { "content-type": "application/json" },
    body: "not json",
  });
  assert.notEqual(r.status, 400);
  const body = await r.json();
  assert.doesNotMatch(body.error ?? "", /JSON/);
});

test("启用 TODO_PASSWORD 时 /covers/ 需要鉴权，Bearer 才能取封面", async () => {
  const locked = await startServer({ env: { TODO_PASSWORD: "pw-only-for-this-test" }, data: { sections: [], groups: [], items: [] } });
  try {
    const add = await fetch(locked.base + "/api/reading", {
      method: "POST",
      headers: { authorization: "Bearer pw-only-for-this-test", "content-type": "application/json" },
      body: JSON.stringify({ url: fixture.post("a") }),
    });
    assert.equal(add.status, 200);
    const doc = await add.json();
    const entry = doc.extras.readingList[0];
    assert.equal((await fetch(locked.base + entry.cover)).status, 401);
    const ok = await fetch(locked.base + entry.cover, { headers: { authorization: "Bearer pw-only-for-this-test" } });
    assert.equal(ok.status, 200);
    assert.equal(ok.headers.get("content-type"), "image/png");
  } finally {
    locked.stop();
  }
});

test("网页深链：#reading 打开阅读视图", async () => {
  const { viewFromHash } = await import("../web/components/ctx.js");
  assert.equal(viewFromHash("#reading"), "reading");
  assert.equal(viewFromHash(""), "board");
  assert.equal(viewFromHash("#projects"), "board");
});
