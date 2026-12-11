// Behaviour tests for the data layer (lib.mjs; the code lives in core/): node --test test/*.test.mjs
// Uses only a temporary directory, never real data (TODO_DIR is set before lib.mjs is imported).
import { test } from "node:test";
import assert from "node:assert/strict";
import { mkdtempSync } from "node:fs";
import { tmpdir } from "node:os";
import { join } from "node:path";

const DIR = mkdtempSync(join(tmpdir(), "axi-todo-test-"));
process.env.TODO_DIR = DIR;
const L = await import("../lib.mjs");

const at = (s) => new Date(s); // local time, e.g. "2026-10-23T11:00"
const weekdays = (time = "") => ({ days: [1, 2, 3, 4, 5], time });
const daily = (time = "") => ({ days: [0, 1, 2, 3, 4, 5, 6], time });
const docWith = (items = [], extra = {}) => L.normalize({ sections: [{ id: "s", title: "S" }], groups: [{ id: "g", section: "s", title: "G" }], items, ...extra });

test("normalizeRepeat accepts several notations", () => {
  assert.deepEqual(L.normalizeRepeat("weekdays").days, [1, 2, 3, 4, 5]);
  assert.equal(L.normalizeRepeat("daily").days.length, 7);
  assert.deepEqual([...L.normalizeRepeat("1,3,5").days].sort(), [1, 3, 5]);
  assert.deepEqual([...L.normalizeRepeat("一三五").days].sort(), [1, 3, 5]);
  assert.equal(L.normalizeRepeat("none"), null);
  assert.throws(() => L.normalizeRepeat("sometimes"));
});

test("recurring item: with no time set it refreshes at midnight", () => {
  const it = { repeat: daily(), doneDates: ["2026-10-22"] };
  const st = L.repeatState(it, at("2026-10-23T01:00"));
  assert.equal(st.key, "2026-10-23");
  assert.equal(st.done, false);
  assert.equal(st.streak, 1, "due today but not done yet: the streak is not broken");
});

test("recurring item: with 12:00 set it refreshes at noon; before that it still counts as the previous day", () => {
  const it = { repeat: weekdays("12:00"), doneDates: ["2026-10-22"] }; // 2026-10-22 is a Thursday
  assert.deepEqual(pick(L.repeatState(it, at("2026-10-23T11:59"))), { key: "2026-10-22", scheduled: true, done: true });
  assert.deepEqual(pick(L.repeatState(it, at("2026-10-23T12:00"))), { key: "2026-10-23", scheduled: true, done: false });
  // after noon on Saturday it is the weekend: not scheduled
  assert.deepEqual(pick(L.repeatState(it, at("2026-10-24T12:30"))), { key: "2026-10-24", scheduled: false, done: false });
  // Monday morning still counts as Sunday (not scheduled); Monday starts at noon
  assert.equal(L.repeatState(it, at("2026-10-26T11:00")).scheduled, false);
  assert.equal(L.repeatState(it, at("2026-10-26T12:01")).key, "2026-10-26");
});
const pick = ({ key, scheduled, done }) => ({ key, scheduled, done });

test("a day that has passed without a check-in is a miss, and it stays a miss", () => {
  const it = { repeat: daily(), doneDates: ["2026-10-21"], createdAt: "2026-10-01T00:00:00.000Z" };
  const now = at("2026-10-23T11:00");
  assert.equal(L.dayState(it, new Date(2026, 9, 21), now), "done");
  assert.equal(L.dayState(it, new Date(2026, 9, 22), now), "missed");
  assert.equal(L.dayState(it, new Date(2026, 9, 23), now), "today");
  assert.equal(L.dayState(it, new Date(2026, 9, 24), now), "future");
  assert.deepEqual(L.missedDays(it, now), ["2026-10-22"]);
  assert.equal(L.isExpired(it, "2026-10-22", now), true);
  assert.equal(L.isExpired(it, "2026-10-21", now), false, "already checked in");
});

test("days before the routine started are not misses", () => {
  const it = { repeat: daily(), doneDates: ["2026-10-21"], createdAt: "2026-10-01T00:00:00.000Z" };
  const now = at("2026-10-23T11:00");
  assert.equal(L.startedOn(it), "2026-10-21", "the routine counts from the first check-in");
  assert.equal(L.dayState(it, new Date(2026, 9, 15), now), "before");
  assert.deepEqual(L.missedDays(it, now), ["2026-10-22"]);
  const fresh = { repeat: daily(), doneDates: [], createdAt: "2026-10-23T08:00:00.000Z" };
  assert.equal(L.startedOn(fresh), "2026-10-23");
  assert.deepEqual(L.missedDays(fresh, now), []);
});

test("checking in on a day that has passed is refused; a check-in can be taken back", () => {
  const item = { repeat: daily(), doneDates: [] };
  assert.throws(() => L.checkDate(item, "2026-10-01"), /过期了/);
  assert.deepEqual(item.doneDates, [], "nothing was written");
  assert.equal(L.checkDate(item, L.ymd(new Date())), true, "today is fine");
  const done = { repeat: daily(), doneDates: ["2026-10-01"] };
  assert.equal(L.checkDate(done, "2026-10-01", false), true, "taking a check-in back is allowed");
});

test("the streak skips days that are not scheduled", () => {
  const it = { repeat: weekdays(), doneDates: ["2026-10-16", "2026-10-19", "2026-10-20"] }; // Friday, Monday, Tuesday
  assert.equal(L.repeatState(it, at("2026-10-20T20:00")).streak, 3);
});

test("agentActive: a recurring item that is done today or not scheduled today does not count as running", () => {
  const base = { status: "agent", agent: { where: "w" } };
  assert.equal(L.agentActive(base), true);
  assert.equal(L.agentActive({ ...base, repeat: daily(), doneDates: [L.ymd(new Date())] }), false);
  assert.equal(L.agentActive({ ...base, status: "todo" }), false);
  const rest = [0, 1, 2, 3, 4, 5, 6].filter((d) => d !== new Date().getDay());
  assert.equal(L.agentActive({ ...base, repeat: { days: rest, time: "" } }), false);
});

test("applyPatch: setting a recurring item to done only records today's check-in", () => {
  const it = { id: "a", title: "PR", status: "agent", agent: { where: "w" }, repeat: daily(), doneDates: [] };
  const ch = L.applyPatch(it, { status: "done" });
  assert.equal(it.status, "agent");
  assert.deepEqual(it.doneDates, [L.ymd(new Date())]);
  assert.deepEqual(ch.check, [L.ymd(new Date()), true]);
});

test("applyPatch: an empty due date, reason or waiting-on removes the field", () => {
  const it = { id: "a", title: "t", status: "dropped", reason: "x", due: "10-25" };
  L.applyPatch(it, { reason: "", due: "" });
  assert.equal("reason" in it, false);
  assert.equal("due" in it, false);
});

test("priority: set, change and clear it; a value that is not high / medium / low is refused", () => {
  assert.deepEqual(L.PRIORITIES, ["high", "medium", "low"]);
  const doc = docWith([{ id: "a", group: "g", title: "t", status: "todo" }]);
  const it = doc.items[0];
  assert.deepEqual(L.applyPatch(it, { priority: "high" }), { priority: [null, "high"] });
  assert.deepEqual(L.applyPatch(it, { priority: "low" }), { priority: ["high", "low"] });
  assert.deepEqual(L.applyPatch(it, { priority: "" }), { priority: ["low", null] });
  assert.equal("priority" in it, false, "an empty string removes the field");
  L.applyPatch(it, { priority: "medium" });
  assert.deepEqual(L.applyPatch(it, { priority: null }), { priority: ["medium", null] });
  assert.equal("priority" in it, false, "null removes the field too");
  assert.throws(() => L.applyPatch(it, { priority: "urgent" }), /未知优先级/);
  assert.equal("priority" in it, false, "a refused value changes nothing");
  const log = L.addItem(doc, { group: "g", title: "new", priority: "medium" });
  assert.equal(doc.items.find((i) => i.id === log.id).priority, "medium");
});

test("project: set, change and clear it; an empty name removes it", () => {
  const doc = docWith([{ id: "a", group: "g", title: "t", status: "todo" }]);
  const it = doc.items[0];
  assert.deepEqual(L.applyPatch(it, { project: "看板" }), { project: [null, "看板"] });
  assert.deepEqual(L.applyPatch(it, { project: "看板本体" }), { project: ["看板", "看板本体"] });
  assert.deepEqual(L.applyPatch(it, { project: "" }), { project: ["看板本体", null] });
  assert.equal("project" in it, false, "an empty string removes the field");
  L.applyPatch(it, { project: "  看板  " });
  assert.equal(it.project, "看板", "the name is trimmed");
  const log = L.addItem(doc, { group: "g", title: "new", project: "另一个" });
  assert.equal(doc.items.find((i) => i.id === log.id).project, "另一个");
});

test("projects: renaming changes the name on every item, taking one away leaves the items", () => {
  const doc = docWith([
    { id: "a", group: "g", title: "t", status: "todo", project: "p" },
    { id: "b", group: "g", title: "u", status: "todo", project: "p" },
    { id: "c", group: "g", title: "v", status: "todo", project: "q" },
  ]);
  const log = L.renameProject(doc, "p", "P2");
  assert.equal(log.items, 2);
  assert.deepEqual(doc.items.map((i) => i.project), ["P2", "P2", "q"]);
  assert.equal(L.renameProject(doc, "p", "P2"), null, "renaming a project that is not there changes nothing");
  assert.equal(L.clearProject(doc, "P2").items, 2);
  assert.deepEqual(doc.items.map((i) => i.project ?? null), [null, null, "q"]);
});

test("sortedItems: higher priority first within a card, ties in order; itemsOf keeps its plain order", () => {
  const doc = docWith([
    { id: "n", group: "g", title: "none", status: "todo", order: 5 },
    { id: "l", group: "g", title: "low", status: "todo", order: 10, priority: "low" },
    { id: "m", group: "g", title: "medium", status: "todo", order: 20, priority: "medium" },
    { id: "h2", group: "g", title: "high, later", status: "todo", order: 30, priority: "high" },
    { id: "h1", group: "g", title: "high, first", status: "todo", order: 40, priority: "high" },
  ]);
  assert.deepEqual(L.sortedItems(doc, "g").map((i) => i.id), ["h2", "h1", "m", "l", "n"]);
  assert.deepEqual(L.itemsOf(doc, "g").map((i) => i.id), ["n", "l", "m", "h2", "h1"], "itemsOf is still order only: new items and moves work out their order from it");
});

test("applyPatch: handing off to an agent or changing where it runs counts as using a place; editing the title does not", () => {
  const doc = docWith([{ id: "a", group: "g", title: "t", status: "todo" }]);
  const it = doc.items[0];
  L.applyPatch(it, { status: "agent", agent: { where: "lab" } }, doc);
  assert.equal(doc.places.find((p) => p.name === "lab").uses, 1);
  L.applyPatch(it, { title: "t2", agent: { where: "lab", note: "" } }, doc);
  assert.equal(doc.places.find((p) => p.name === "lab").uses, 1, "same place: not counted");
  L.applyPatch(it, { agent: { where: "home" } }, doc);
  assert.equal(doc.places.find((p) => p.name === "home").uses, 1);
});

test("places: sorted by most recent use; renaming merges places and updates the old name in items", () => {
  const doc = docWith([
    { id: "a", group: "g", title: "a", status: "agent", agent: { where: "A", since: "2026-10-20T00:00:00Z" } },
    { id: "b", group: "g", title: "b", status: "agent", agent: { where: "B", since: "2026-10-21T00:00:00Z" } },
  ]);
  doc.places = [{ name: "A", lastUsed: "2026-10-20T00:00:00Z", uses: 1 }, { name: "B", lastUsed: "2026-10-21T00:00:00Z", uses: 1 }];
  assert.deepEqual(L.placesByRecency(doc).map((p) => p.name), ["B", "A"]);
  assert.ok(L.renamePlace(doc, "A", "B"));
  assert.deepEqual(doc.places.map((p) => [p.name, p.uses]), [["B", 2]]);
  assert.equal(doc.items[0].agent.where, "B");
  assert.equal(L.renamePlace(doc, "B", "B"), null);
});

test("normalize: a new section's built-in card shows its title once it has been renamed", () => {
  const doc = L.normalize({
    sections: [{ id: "s", title: "S" }, { id: "s2", title: "S2" }],
    groups: [{ id: "g", section: "s", title: "改过名的卡", plain: true }, { id: "g2", section: "s2", title: "S2", plain: true }],
    items: [],
  });
  assert.equal(doc.groups[0].plain, undefined);
  assert.equal(doc.groups[1].plain, true);
  assert.deepEqual(doc.places, []);
});

test("summary: the agent count includes only items running today, and the places are listed", () => {
  const doc = docWith([
    { id: "a", group: "g", title: "长任务", status: "agent", agent: { where: "lab", since: "2026-10-20T00:00:00Z", lastSeen: "2026-10-20T00:00:00Z" } },
    { id: "r", group: "g", title: "例行", status: "agent", agent: { where: "home" }, repeat: daily(), doneDates: [L.ymd(new Date())] },
  ]);
  doc.places = [{ name: "lab", lastUsed: "2026-10-20T00:00:00Z", uses: 3 }, { name: "home", lastUsed: null, uses: 1 }];
  const s = L.summary(doc);
  assert.match(s, /Agent 在做（1；另有 1 件/);
  assert.match(s, /常挂的地方.*：(lab|home)/);
});

test("mutate: writes to the database, bumps rev, logs, the Markdown copy shows the change; writes nothing when nothing changed", () => {
  L.replaceAll(L.emptyDoc());
  const d1 = L.mutate((d) => {
    d.sections.push({ id: "s", title: "S" });
    d.groups.push({ id: "g", section: "s", title: "S" });
    d.items.push({ id: "x", group: "g", title: "写进去", status: "todo" });
    return { op: "add", id: "x" };
  }, "test");
  assert.equal(d1.rev, 1);
  assert.equal(L.load().items[0].title, "写进去");
  assert.match(L.toMarkdown(L.load()), /写进去/);
  assert.deepEqual(L.readLog(), [{ ts: d1.updatedAt, actor: "test", op: "add", id: "x" }]);
  const d2 = L.mutate((d) => { d.items[0].title = "没写进去"; return null; }, "test");
  assert.equal(d2.rev, 1, "rev stays the same when nothing changed");
  assert.equal(L.load().items[0].title, "写进去", "nothing written when nothing changed");
  assert.equal(L.readLog().length, 1, "nothing logged when nothing changed");
});

test("due date: the date must exist; a month-day date gets the year filled in", async () => {
  const D = await import("../web/lib/due.js");
  assert.equal(D.parseDue("2026-02-31"), null);
  assert.equal(D.parseDue("2026-10-21 25:00"), null);
  assert.equal(D.parseDue("2026-10-21 23:59 AoE").aoe, true);
  assert.equal(L.fixDueYear("1-5", at("2026-12-20T10:00")), "2027-01-05", "1-5 written in December means next year");
  assert.equal(L.fixDueYear("10-25 18:00", at("2026-10-28T10:00")), "2026-10-25 18:00", "a few days ago is still this year");
  assert.equal(L.fixDueYear("待确认"), "待确认");
});

test('closed items: cards keep the last few days (by local date) and fold older ones away; dropped items appear only under "全部"', async () => {
  const D = await import("../web/lib/done.js");
  const now = at("2026-11-02T10:00");
  const iso = (s) => at(s).toISOString();
  const items = [
    { id: "o", status: "todo" },
    { id: "d0", status: "done", doneAt: iso("2026-11-02T08:00") },
    { id: "d2", status: "done", doneAt: iso("2026-10-31T00:30") }, // two days ago: within 3 days
    { id: "d3", status: "done", doneAt: iso("2026-10-30T23:00") }, // three days ago: not counted
    { id: "x", status: "dropped", updatedAt: iso("2026-11-02T09:00") },
  ];
  const s = D.splitClosed(items, { recentDays: 3 }, now);
  assert.deepEqual(s.recent.map((i) => i.id), ["d0", "d2"]);
  assert.deepEqual(s.older.map((i) => i.id), ["d3"]);
  assert.deepEqual(s.all.map((i) => i.id), ["x", "d0", "d2", "d3"], 'newest first; dropped items are under "全部" too');
  const v = (theme, opts = {}) => D.visibleClosed(items, theme, { now, ...opts }).map((i) => i.id);
  assert.deepEqual(v({ closedMode: "recent", recentDays: 1 }), ["d0"], "1 day means only today");
  assert.deepEqual(v({ closedMode: "recent", recentDays: 3 }, { expanded: true }), ["d0", "d2", "d3"], "once expanded, older done items are shown too, dropped ones are not");
  assert.deepEqual(v({ closedMode: "none" }), []);
  assert.equal(v({ closedMode: "all" }).length, 4);
  assert.equal(D.calendarShowsClosed({ status: "done" }, { closedMode: "recent" }), true);
  assert.equal(D.calendarShowsClosed({ status: "dropped" }, { closedMode: "recent" }), false);
  assert.deepEqual(Object.keys(D.doneByDay(items)).sort(), ["2026-10-30", "2026-10-31", "2026-11-02"], "grouped by day; dropped items are not counted");
});
