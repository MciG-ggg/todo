import { html } from "../vendor/preact-htm.js";
import { useBoard } from "./ctx.js";

// The reading list: articles you meant to read, with the cover the article itself shows.
//
// The entries live in doc.extras.readingList (a link, a title and a cover path the board serves). Nothing here is
// fetched from the article again: the board fetched the title and cover through POST /api/reading when the link was
// added, so this page only draws what the board already has.

export function ReadingView() {
  const { doc, call } = useBoard();
  const all = Array.isArray(doc.extras?.readingList) ? doc.extras.readingList : [];
  const list = all.filter((e) => !e.readAt);
  if (!list.length) {
    return html`<div class="card"><div class="none" style="padding:0">
      ${all.length
        ? "没有未读文章。"
        : html`阅读清单是空的。把文章链接给助手（todo read &lt;链接&gt;），标题和封面会落在这里。`}
    </div></div>`;
  }
  return html`<div class="read-grid">
    ${list.map((e) => html`<${ReadCard} key=${e.url} entry=${e} onDone=${(url) => call("POST", "/api/reading/done", { url }, "已读完，移出未读")} />`)}
  </div>`;
}

// One article: the cover on top, the title under it, the source in small letters. The card link opens the article;
// the check in its top-right corner closes it as read.
function ReadCard({ entry, onDone }) {
  const { url, title, cover, source } = entry;
  return html`<div class="read-card">
    <button class="read-done" type="button" title="读完关掉" aria-label="读完关掉"
      onClick=${(event) => { event.preventDefault(); event.stopPropagation(); onDone(url); }}>✓</button>
    <a class="read-link" href=${url} target="_blank" rel="noopener noreferrer">
      ${cover
        ? html`<div class="read-cover"><img src=${cover} alt="" loading="lazy" /></div>`
        : html`<div class="read-cover read-cover-none" aria-hidden="true"></div>`}
      <div class="read-title">${title}</div>
      ${source ? html`<div class="read-source">${source}</div>` : null}
    </a>
  </div>`;
}
