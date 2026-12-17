// A local fake article host for the reading-list tests: no external network.
//
//   /post/<name>        HTML with og:title, og:site_name and an og:image on this same server
//   /post/untitled      HTML with no title at all
//   /post/bad-cover     HTML whose og:image returns 404 (the entry still lists, without a cover)
//   /post/boom          HTTP 500
//   /post/pdf           a PDF, not an article (the server says so instead of "no title")
//   /post/rel           og:image as a relative path, to be resolved against the page URL
//   /cover.png          the cover image bytes
//   /cover.gif          a GIF cover
//   /cover-disguised.png  PNG bytes sent as application/octet-stream
//   /cover-invalid      bytes that are not an image
//   /huge-page          HTML over 10 MB (streamed, no content-length)
//   /huge.png           PNG over 10 MB (streamed, no content-length)
import { createServer } from "node:http";

export const COVER_BYTES = Buffer.from([
  0x89, 0x50, 0x4e, 0x47, 0x0d, 0x0a, 0x1a, 0x0a, 0x01, 0x02, 0x03, 0x04,
]);
export const COVER_GIF_BYTES = Buffer.from("GIF89a\x01\x00\x01\x00\x00\x00\x00;", "binary");
const HUGE_TOTAL = 10 * 1024 * 1024 + 4096;
const HUGE_CHUNK = Buffer.alloc(1024 * 1024, 0x61);

export async function startReadingFixture() {
  let base = "";
  const posts = new Map([
    ["a", { title: "第一篇", source: "示例站", image: "/cover.png" }],
    ["b", { title: "第二篇", source: "另一个站", image: "/cover.png" }],
    ["cli", { title: "CLI 加的文章", source: "测试站", image: "/cover.png" }],
    ["bad-cover", { title: "没有封面的文章", source: "示例站", image: "/missing.png" }],
    ["gif", { title: "GIF 封面", source: "示例站", image: "/cover.gif" }],
    ["disguised", { title: "伪装类型图片", source: "示例站", image: "/cover-disguised.png" }],
    ["invalid-cover", { title: "未知图片字节", source: "示例站", image: "/cover-invalid" }],
    ["huge-image", { title: "超大封面", source: "示例站", image: "/huge.png" }],
    ["rel", { title: "相对封面", source: "示例站", image: "/cover.png", relative: true }],
  ]);
  const escape = (s) => String(s).replace(/&/g, "&amp;").replace(/"/g, "&quot;").replace(/</g, "&lt;");
  const streamHuge = (res, prefix, total = HUGE_TOTAL) => {
    res.on("error", () => {});
    res.write(prefix);
    for (let left = total - prefix.length; left > 0; left -= HUGE_CHUNK.length) {
      res.write(left >= HUGE_CHUNK.length ? HUGE_CHUNK : HUGE_CHUNK.subarray(0, left));
    }
    res.end();
  };

  const server = createServer((req, res) => {
    const path = new URL(req.url, "http://127.0.0.1").pathname;
    if (path === "/cover.png") {
      res.writeHead(200, { "content-type": "image/png" });
      res.end(COVER_BYTES);
      return;
    }
    if (path === "/cover.gif") {
      res.writeHead(200, { "content-type": "image/gif" });
      res.end(COVER_GIF_BYTES);
      return;
    }
    if (path === "/cover-disguised.png") {
      res.writeHead(200, { "content-type": "application/octet-stream" });
      res.end(COVER_BYTES);
      return;
    }
    if (path === "/cover-invalid") {
      res.writeHead(200, { "content-type": "image/png" });
      res.end("not an image");
      return;
    }
    if (path === "/huge-page") {
      res.writeHead(200, { "content-type": "text/html; charset=utf-8" });
      streamHuge(res, "<!doctype html><html><body>");
      return;
    }
    if (path === "/huge.png") {
      res.writeHead(200, { "content-type": "image/png" });
      streamHuge(res, COVER_BYTES);
      return;
    }
    if (path === "/post/boom") {
      res.writeHead(500, { "content-type": "text/plain" });
      res.end("boom");
      return;
    }
    if (path === "/post/pdf") {
      // A PDF, not an article: the board should say so instead of reading it as text
      res.writeHead(200, { "content-type": "application/pdf" });
      res.end(Buffer.from("%PDF-1.7\nnot really a paper\n"));
      return;
    }
    if (path === "/post/challenge") {
      // A bot challenge: an error status and a page that asks for a browser
      res.writeHead(429, { "content-type": "text/html; charset=utf-8", "x-vercel-mitigated": "challenge" });
      res.end("<!doctype html><html><head><title>Vercel Security Checkpoint</title></head><body>spinner</body></html>");
      return;
    }
    if (path === "/post/untitled") {
      res.writeHead(200, { "content-type": "text/html; charset=utf-8" });
      res.end("<html><body>no title here</body></html>");
      return;
    }
    const name = path.startsWith("/post/") ? decodeURIComponent(path.slice("/post/".length)) : null;
    const post = name ? posts.get(name) : null;
    if (!post) {
      res.writeHead(404, { "content-type": "text/plain" });
      res.end("not found");
      return;
    }
    res.writeHead(200, { "content-type": "text/html; charset=utf-8" });
    res.end(
      "<!doctype html><html><head>" +
        `<meta property="og:title" content="${escape(post.title)}">` +
        `<meta property="og:site_name" content="${escape(post.source)}">` +
        `<meta property="og:image" content="${post.relative ? post.image : base + post.image}">` +
        "</head><body>article</body></html>"
    );
  });
  await new Promise((resolve) => server.listen(0, "127.0.0.1", resolve));
  base = `http://127.0.0.1:${server.address().port}`;

  return {
    base,
    post: (name) => `${base}/post/${name}`,
    setTitle(name, title) {
      posts.get(name).title = title;
    },
    close: () => new Promise((resolve) => server.close(resolve)),
  };
}
