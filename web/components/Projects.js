import { html, useEffect, useState } from "../vendor/preact-htm.js";
import { useBoard } from "./ctx.js";
import { Block, useForm, FormActions, useAutoFocus, onEnter } from "./ui.js";
import { ItemRow } from "./Item.js";
import { projectsOf, unassigned } from "../lib/projects.js";
import { allCards, cardName, cardPath, OPEN } from "../lib/model.js";
import { closedModeOf, splitClosed, visibleClosed } from "../lib/done.js";
import { reducedMotion } from "../lib/motion.js";

// The project view: every project a block, with the items in it from every card. A project is a name on the item, not a
// place to put it, so the items stay in their cards; that is why every row says which card it is in.
export function ProjectsView() {
  const { doc, ui } = useBoard();
  const list = projectsOf(doc);
  const rest = unassigned(doc);
  const focus = ui.projectFocus;
  // Clicking the project on a row in the board brings that project into view here
  useEffect(() => {
    if (!focus) return;
    const el = document.getElementById(`b-p-${encodeURIComponent(focus)}`);
    if (el) el.scrollIntoView({ behavior: reducedMotion() ? "auto" : "smooth", block: "start" });
  }, [focus]);
  if (!list.length && !rest.length) {
    return html`<div class="card"><div class="none" style="padding:0">还没有项目。在条目的编辑框里写上项目名，它就会出现在这里。</div></div>`;
  }
  return [
    ...list.map((p) => html`<${ProjectBlock} key=${p.name} name=${p.name} items=${p.items} open=${p.open} />`),
    ...(rest.length ? [html`<${ProjectBlock} key="none" name="未归类" items=${rest} open=${rest.filter((i) => OPEN.includes(i.status)).length} plain=${true} />`] : []),
  ];
}

// One project: the name and the count on the left, the items on the right
function ProjectBlock({ name, items, open, plain = false }) {
  const { doc, ui, setUi } = useBoard();
  const [expanded, setExpanded] = useState(false);
  const editing = ui.editing === `p:${name}`;
  const done = visibleClosed(items, doc.theme, { expanded });
  const shown = [...items.filter((i) => OPEN.includes(i.status)), ...done];
  const older = closedModeOf(doc.theme) === "recent" ? splitClosed(items, doc.theme).older.length : 0;
  const tools = plain ? null : html`<div class="tools" style="visibility:visible">
    <button class="tool" title="改名字" onClick=${() => setUi({ editing: `p:${name}`, adding: null })}>✎</button>
  </div>`;
  const side = html`<h2>${name}</h2><div class="sub">${open} 条未完成 · 共 ${items.length} 条</div>${tools}`;
  // The card the item is in, so it is clear where it stays on the board
  const where = (i) => {
    const g = doc.groups.find((x) => x.id === i.group);
    const at = g ? cardName(doc, g) : "";
    return at ? html`<span class="where">在 ${at}</span>` : null;
  };
  return html`<${Block} id=${`b-p-${encodeURIComponent(name)}`} toc=${name} side=${side}>
    ${editing ? html`<${ProjectForm} name=${name} count=${items.length} />`
      : html`<div class="card">
        ${shown.length ? html`<div class="items flush">${shown.map((i) => html`<${ItemRow} key=${i.id} item=${i} showProject=${false} extra=${where(i)} />`)}</div>`
          : html`<div class="none">${items.length ? "都做完了。" : "还没有事。"}</div>`}
        ${older ? html`<button class="closed-more" onClick=${() => setExpanded(!expanded)}>${expanded ? "收起" : html`之前还做完了 ${older} 条`}</button>` : null}
        ${plain ? null : html`<${AddToCard} project=${name} items=${items} />`}
      </div>`}
  <//>`;
}

// Renaming a project changes the name on every item that has it; taking it away leaves the items where they are
function ProjectForm({ name, count }) {
  const { act, setUi } = useBoard();
  const { f, bind } = useForm({ name });
  const first = useAutoFocus();
  const save = () => {
    const n = f.name.trim();
    if (!n || n === name) return setUi({ editing: null });
    act.projects.rename(name, n);
    setUi({ editing: null });
  };
  const del = () => {
    if (!confirm(`把 ${count} 条从项目「${name}」里拿出来？条目本身留着。`)) return;
    act.projects.remove(name);
    setUi({ editing: null });
  };
  return html`<div class="card"><div class="form">
    <input class="input" ref=${first} ...${bind("name")} onKeyDown=${onEnter(save)} placeholder="项目名字" />
    <${FormActions} onSave=${save} onDelete=${del} deleteLabel="拆掉这个项目" />
  </div></div>`;
}

// Adding an item in a project: the item needs a card to live in, so the card is picked next to the title
function AddToCard({ project, items = [] }) {
  const { doc, act } = useBoard();
  const cards = allCards(doc);
  const recent = items.reduce((best, i) => (!best || (i.updatedAt ?? "") > (best.updatedAt ?? "") ? i : best), null);
  const [title, setTitle] = useState("");
  const [picked, setPicked] = useState("");
  const group = cards.some((g) => g.id === picked) ? picked : (recent?.group ?? cards[0]?.id ?? "");
  const submit = async () => {
    const t = title.trim();
    if (!t || !group) return;
    if (await act.addItem({ group, title: t, project })) setTitle("");
  };
  if (!cards.length) return null;
  return html`<div class="addrow">
    <input class="input" value=${title} onInput=${(e) => setTitle(e.target.value)} onKeyDown=${onEnter(submit)} placeholder="要做的事" />
    <select class="input" value=${group} onChange=${(e) => setPicked(e.target.value)} title="放在哪张卡片">
      ${cards.map((g) => html`<option key=${g.id} value=${g.id}>${cardPath(doc, g)}</option>`)}
    </select>
    <button class="btn dark" onClick=${submit}>添加</button>
  </div>`;
}
