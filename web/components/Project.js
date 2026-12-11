import { html } from "../vendor/preact-htm.js";
import { useBoard } from "./ctx.js";
import { projectOptions } from "../lib/projects.js";

// Picking a project for an item: the projects that are already in use, one click picks one (value is the current text of
// the input, used for filtering)
export function ProjectChips({ value = "", onPick }) {
  const { doc } = useBoard();
  const opts = projectOptions(doc, value);
  if (!opts.length) return null;
  return html`<div class="places">${opts.map((name) => html`<button key=${name} class=${`place ${name === value.trim() ? "on" : ""}`} onClick=${() => onPick(name)}>${name}</button>`)}</div>`;
}
