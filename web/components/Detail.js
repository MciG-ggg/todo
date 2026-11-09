import { html } from "../vendor/preact-htm.js";
import { useBoard } from "./ctx.js";
import { Md } from "./ui.js";
import { LABEL, groupOf, cardName } from "../lib/model.js";
import { mdBlock } from "../lib/md.js";
import { ago } from "../lib/time.js";
// 优先级中文名直接复用 Item.js 里的 PRIORITY_TEXT（常量留在 Item.js，只加了 export），免得两处各写一份
import { PRIORITY_TEXT } from "./Item.js";

// 详情抽屉：一条长备注在这里单独读，正文按 Markdown 块渲染。遮罩和「看完了」关闭，编辑打开卡片里的编辑器，
// 复制把原始 Markdown 放进剪贴板。
export function Detail({ item: i, shown }) {
  const { doc, setUi, toast } = useBoard();
  const g = groupOf(doc, i.group);
  const close = () => setUi({ detail: null });
  const edit = () => setUi({ detail: null, editing: `i:${i.id}` });
  // 剪贴板在非安全上下文里可能整个不存在，所以先问一句再写
  const copy = () => (navigator.clipboard?.writeText(i.note ?? "") ?? Promise.reject())
    .then(() => toast("已复制 Markdown"), () => toast("复制失败"));
  // 新的评论在上面：agent 刚留下的进展先看到
  const comments = [...(i.comments ?? [])].sort((a, b) => Date.parse(b.ts) - Date.parse(a.ts));
  return html`<div class=${`drawer-mask ${shown ? "on" : ""}`} onClick=${close}></div>
  <aside class=${`drawer detail ${shown ? "on" : ""}`}>
    <div class="drawer-head"><h2><${Md} text=${i.title} /></h2><span class="grow"></span><button class="tbtn" onClick=${close}>关闭</button></div>
    <div class="dmeta">
      <span>${LABEL[i.status]}</span>
      ${i.priority ? html`<span>${PRIORITY_TEXT[i.priority]}</span>` : null}
      ${i.due ? html`<span>截止 ${i.due}</span>` : null}
      ${i.agent?.where ? html`<span>挂在 ${i.agent.where}</span>` : null}
      ${g ? html`<span>${cardName(doc, g)}</span>` : null}
    </div>
    <div class="doc" dangerouslySetInnerHTML=${{ __html: mdBlock(i.note) }}></div>
    <div class="comments">
      <h4>评论${comments.length ? `（${comments.length}）` : ""}</h4>
      ${comments.length ? comments.map((c, k) => html`<div class="comment" key=${k}>
        <div class="cmeta"><span class="cactor">${c.actor}</span><span>${ago(c.ts)}</span></div>
        <${Md} text=${c.text} tag="div" class="ctext" />
      </div>`) : html`<div class="cempty">（没有评论）</div>`}
    </div>
    <div class="row">
      <button class="btn dark" onClick=${edit}>编辑</button>
      <button class="btn" onClick=${copy}>复制 Markdown</button>
      <span class="grow"></span>
      <button class="btn" onClick=${close}>看完了</button>
    </div>
  </aside>`;
}
