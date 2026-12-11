// Projects: the name on an item (item.project). A project is not a thing of its own: the names come from the items, and
// renaming or removing a project changes the field on every item that has it (the same way as places, see places.js).
// The projects in the order they are shown: the ones with the most unfinished work first, then the ones that changed most
// recently, then by name.
import { OPEN } from "./model.js";
import { closedAt } from "./done.js";

const PRIORITY_RANK = { high: 0, medium: 1, low: 2 };
const projectName = (i) => (i.project ?? "").trim();
const stamp = (i) => Date.parse(i.updatedAt ?? "") || 0;
/** When the deadline is; an item without one goes last */
const dueTime = (i) => { const t = Date.parse(i.due ?? ""); return Number.isFinite(t) ? t : Infinity; };

/** The items of a project, the way the project view shows them: unfinished first (priority, then the nearest deadline, then
 *  the most recent change), the finished ones after, newest first */
export const projectItems = (items) => {
  const open = items.filter((i) => OPEN.includes(i.status)).sort((a, b) =>
    (PRIORITY_RANK[a.priority] ?? 3) - (PRIORITY_RANK[b.priority] ?? 3) || dueTime(a) - dueTime(b) || stamp(b) - stamp(a));
  const closed = items.filter((i) => !OPEN.includes(i.status)).sort((a, b) => closedAt(b) - closedAt(a));
  return [...open, ...closed];
};

/** Every project in the document: { name, items, open, updatedAt } */
export function projectsOf(doc) {
  const map = new Map();
  for (const i of doc.items) {
    const name = projectName(i);
    if (!name) continue;
    if (!map.has(name)) map.set(name, []);
    map.get(name).push(i);
  }
  return [...map.entries()].map(([name, items]) => ({
    name,
    items: projectItems(items),
    open: items.filter((i) => OPEN.includes(i.status)).length,
    updatedAt: new Date(items.reduce((t, i) => Math.max(t, stamp(i)), 0)).toISOString(),
  })).sort((a, b) => b.open - a.open || b.updatedAt.localeCompare(a.updatedAt) || a.name.localeCompare(b.name));
}

/** The items that have no project */
export const unassigned = (doc) => projectItems(doc.items.filter((i) => !projectName(i)));

/** The few project names offered when picking one: if something is typed in (and it is not exactly a project's name), they
 *  are filtered by substring */
export function projectOptions(doc, typed = "", n = 6) {
  const all = projectsOf(doc).map((p) => p.name), q = typed.trim();
  if (!q || all.includes(q)) return all.slice(0, n);
  return all.filter((x) => x.toLowerCase().includes(q.toLowerCase())).slice(0, n);
}
