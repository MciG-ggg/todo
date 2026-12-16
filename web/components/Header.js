import { html, useState, useEffect } from "../vendor/preact-htm.js";
import { useBoard } from "./ctx.js";
import { ago, today } from "../lib/time.js";

// Header bar: stays visible after scrolling down, floating above the page (see header in styles.css)
export function Header() {
  const { doc, ui, setUi, reload, toast } = useBoard();
  const [floating, setFloating] = useState(() => scrollY > 20);
  // Keep the address bar in step with the view: #reading opens the list on a fresh load.
  const go = (view) => {
    setUi({ view });
    if (typeof location !== "undefined" && typeof history !== "undefined") {
      const hash = view === "reading" ? "#reading" : "";
      history.replaceState(null, "", `${location.pathname}${location.search}${hash}`);
    }
  };
  useEffect(() => {
    let raf = 0;
    const onScroll = () => { if (!raf) raf = requestAnimationFrame(() => { raf = 0; setFloating(scrollY > 20); }); };
    addEventListener("scroll", onScroll, { passive: true });
    return () => { removeEventListener("scroll", onScroll); cancelAnimationFrame(raf); };
  }, []);
  return html`<header class=${floating ? "not-top" : ""}><div class="container"><div class="bar">
    <div class="brand">${doc.theme?.title || "ToDo"}</div>
    ${doc.demo ? html`<span class="demo-tag" title="数据是编的，改了只在这个页面里，刷新回到原样">示例</span>` : null}
    ${doc.demo?.repo ? html`<a class="demo-tag" href=${doc.demo.repo} target="_blank" rel="noopener noreferrer">GitHub</a>` : null}
    <div class="grow"></div>
    <span class="hdr-meta">${today()} · ${ago(doc.updatedAt)}更新</span>
    <span class="seg viewseg">
      <button class=${ui.view === "board" ? "on" : ""} onClick=${() => go("board")}>看板</button>
      <button class=${ui.view === "projects" ? "on" : ""} onClick=${() => go("projects")}>项目</button>
      <button class=${ui.view === "reading" ? "on" : ""} onClick=${() => go("reading")}>阅读</button>
    </span>
    <button class=${`tbtn edit-btn ${ui.editMode ? "on" : ""}`}
      onClick=${() => setUi((u) => ({ editMode: !u.editMode, editing: null, adding: null }))}>${ui.editMode ? "完成编辑" : "编辑布局"}</button>
    <button class="tbtn" onClick=${() => setUi({ settings: true })}>设置</button>
    <button class="tbtn" title="刷新" onClick=${() => reload(true).then(() => toast("已刷新"))}>↻</button>
  </div></div></header>`;
}
