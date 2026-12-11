// Projects: the name on an item (item.project). A project is not a thing of its own: the names come from the items, so
// renaming a project or removing it changes the field on every item that has it (the same way as places, see places.mjs).
import { invalid } from "./errors.mjs";
import { nowIso } from "./doc.mjs";

const projectName = (i) => (i.project ?? "").trim();

/** Renames a project: every item under the old name changes with it */
export function renameProject(doc, from, to) {
  from = String(from ?? "").trim(); to = String(to ?? "").trim();
  if (!from || !to) throw invalid("要有名字");
  if (from === to) return null;
  let n = 0;
  for (const i of doc.items) if (projectName(i) === from) { i.project = to; i.updatedAt = nowIso(); n++; }
  return n ? { op: "rename-project", from, to, items: n } : null;
}

/** Removes a project: the items stay, they just have no project any more */
export function clearProject(doc, name) {
  name = String(name ?? "").trim();
  if (!name) return null;
  let n = 0;
  for (const i of doc.items) if (projectName(i) === name) { delete i.project; i.updatedAt = nowIso(); n++; }
  return n ? { op: "clear-project", name, items: n } : null;
}
