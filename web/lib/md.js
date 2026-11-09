// Inline Markdown: [text](link), bare links, **bold**, `code`. Escapes first, then substitutes; only http(s) and mailto links
// are let through.
export const esc = (s) => String(s ?? "").replace(/[&<>"']/g, (c) => ({ "&": "&amp;", "<": "&lt;", ">": "&gt;", '"': "&quot;", "'": "&#39;" }[c]));
const LINK = (u, t) => `<a href="${u}" target="_blank" rel="noopener noreferrer">${t}</a>`;
export function md(s) {
  if (!s) return "";
  let h = esc(s);
  const codes = [];
  h = h.replace(/`([^`\n]+)`/g, (_, c) => { codes.push(c); return `\u0000${codes.length - 1}\u0000`; });
  h = h.replace(/\[([^\]\n]+)\]\(([^)\s]+)\)/g, (m, t, u) => (/^(https?:\/\/|mailto:)/i.test(u) ? LINK(u, t) : m));
  h = h.replace(/(^|[\s(（:：])(https?:\/\/[^\s<>"'）)\]，。；！？、]+)/g, (_, pre, u) => {
    const tail = u.match(/[.,;:!?]+$/)?.[0] ?? "";
    const url = tail ? u.slice(0, -tail.length) : u;
    return `${pre}${LINK(url, url.replace(/^https?:\/\//, ""))}${tail}`;
  });
  h = h.replace(/\*\*([^*\n]+)\*\*/g, "<strong>$1</strong>");
  h = h.replace(/\u0000(\d+)\u0000/g, (_, i) => `<code>${codes[+i]}</code>`);
  return h;
}
// 块级 Markdown，给「详细说明」抽屉用：先按块切开，每块再交给上面的 md() 做行内处理，所以输出可以安全地放进
// dangerouslySetInnerHTML。支持围栏代码块、ATX 标题（级别 +1，避免和页面标题打架）、表格、列表、引用、分隔线和段落。
const FENCE = /^\s*```/;
const HEADING = /^(#{1,6})\s+(.*)$/;
const RULE = /^\s*(?:-{3,}|\*{3,}|_{3,})\s*$/;
const QUOTE = /^\s*>/;
const UL = /^\s*[-*+]\s+/;
const OL = /^\s*\d+\.\s+/;
const TABLE_ROW = /^\s*\|/;
// 表格第二行：每个单元格都是 ---，两侧可带 :
const isSep = (line) => {
  const cs = line.trim().replace(/^\||\|$/g, "").split("|").map((c) => c.trim());
  return cs.length > 0 && cs.every((c) => /^:?-+:?$/.test(c));
};
const tableAt = (lines, k) => TABLE_ROW.test(lines[k]) && k + 1 < lines.length && isSep(lines[k + 1]);
// 一行表格拆成单元格；每个单元格单独做行内渲染
const cells = (line) => line.trim().replace(/^\||\|$/g, "").split("|").map((c) => md(c.trim()));
// 段落遇到这些行就收尾，交给外层按块处理
const startsBlock = (lines, k) => FENCE.test(lines[k]) || HEADING.test(lines[k]) || RULE.test(lines[k]) || QUOTE.test(lines[k]) ||
  UL.test(lines[k]) || OL.test(lines[k]) || tableAt(lines, k);
export function mdBlock(s) {
  if (!s) return "";
  const lines = String(s).replace(/\r\n?/g, "\n").split("\n"), out = [];
  for (let k = 0; k < lines.length;) {
    const line = lines[k];
    if (!line.trim()) { k++; continue; }
    const h = line.match(HEADING);
    if (FENCE.test(line)) {
      // 代码块里的内容只转义，不做行内替换
      const code = [];
      for (k++; k < lines.length && !FENCE.test(lines[k]); k++) code.push(lines[k]);
      k++;
      out.push(`<pre><code>${esc(code.join("\n"))}</code></pre>`);
    } else if (h) {
      const lv = Math.min(h[1].length + 1, 6);
      out.push(`<h${lv}>${md(h[2].trim())}</h${lv}>`);
      k++;
    } else if (RULE.test(line)) {
      out.push("<hr>");
      k++;
    } else if (QUOTE.test(line)) {
      const q = [];
      while (k < lines.length && QUOTE.test(lines[k])) q.push(lines[k++].replace(/^\s*>\s?/, ""));
      out.push(`<blockquote>${md(q.join("\n"))}</blockquote>`);
    } else if (tableAt(lines, k)) {
      const head = cells(lines[k]);
      k += 2;
      const body = [];
      while (k < lines.length && TABLE_ROW.test(lines[k])) body.push(cells(lines[k++]));
      out.push(`<table><thead><tr>${head.map((c) => `<th>${c}</th>`).join("")}</tr></thead><tbody>${
        body.map((r) => `<tr>${r.map((c) => `<td>${c}</td>`).join("")}</tr>`).join("")}</tbody></table>`);
    } else if (UL.test(line) || OL.test(line)) {
      const ordered = OL.test(line), re = ordered ? OL : UL, tag = ordered ? "ol" : "ul", its = [];
      while (k < lines.length && re.test(lines[k])) its.push(`<li>${md(lines[k++].replace(re, ""))}</li>`);
      out.push(`<${tag}>${its.join("")}</${tag}>`);
    } else {
      const p = [];
      while (k < lines.length && lines[k].trim() && !startsBlock(lines, k)) p.push(lines[k++]);
      out.push(`<p>${md(p.join("\n"))}</p>`);
    }
  }
  return out.join("\n");
}
// Strips the Markdown markup and keeps only the text (for title attributes and the calendar chips)
export const stripMd = (s) => String(s ?? "").replace(/\[([^\]]+)\]\([^)]+\)/g, "$1").replace(/\*\*([^*]+)\*\*/g, "$1").replace(/`([^`]+)`/g, "$1");
