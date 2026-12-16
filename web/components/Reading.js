import { html } from "../vendor/preact-htm.js";
import { useBoard } from "./ctx.js";

// The reading list: articles you meant to read, with the cover the article itself shows.
//
// The entries live in doc.extras.readingList (a link, a title and a cover path the board serves). Nothing here is
// fetched from the article again: the board fetched the title and cover through POST /api/reading when the link was
// added, so this page only draws what the board already has.

export function ReadingView() {
  const { doc } = useBoard();
  const list = Array.isArray(doc.extras?.readingList) ? doc.extras.readingList : [];
  if (!list.length) {
    return html`<div class="card"><div class="none" style="padding:0">
      阅读清单是空的。把文章链接给助手（todo read &lt;链接&gt;），标题和封面会落在这里。
    </div></div>`;
  }
  return html`<div class="read-grid">
    ${list.map((e, i) => html`<${ReadCard} key=${i} entry=${e} />`)}
  </div>`;
}

// One article: the cover on top, the title under it, the source in small letters. The whole card is the link.
function ReadCard({ entry }) {
  const { url, title, cover, source } = entry;
  return html`<a class="read-card" href=${url} target="_blank" rel="noopener noreferrer">
    ${cover
      ? html`<div class="read-cover"><img src=${cover} alt="" loading="lazy" /></div>`
      : html`<div class="read-cover read-cover-none" aria-hidden="true"></div>`}
    <div class="read-title">${title}</div>
    ${source ? html`<div class="read-source">${source}</div>` : null}
  </a>`;
}
