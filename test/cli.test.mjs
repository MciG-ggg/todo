// CLI 的测试：node --test test/*.test.mjs
// 和 server.test.mjs 一样起一个临时服务，再用 child_process 跑 cli/todo.mjs，检查 --json 契约和人读输出。
import { test, before, after } from "node:test";
import assert from "node:assert/strict";
import { spawn } from "node:child_process";
import { dirname, join } from "node:path";
import { fileURLToPath } from "node:url";
import { startServer } from "./helpers.mjs";

const CLI = join(dirname(fileURLToPath(import.meta.url)), "..", "cli", "todo.mjs");
let srv;

function run(args) {
  return new Promise((resolve) => {
    const p = spawn(process.execPath, [CLI, ...args, "--url", srv.base], { stdio: ["ignore", "pipe", "pipe"] });
    let out = "", err = "";
    p.stdout.on("data", (s) => (out += s));
    p.stderr.on("data", (s) => (err += s));
    p.on("close", (code) => resolve({ code, out, err }));
  });
}

const asJson = (r) => {
  assert.equal(r.code, 0, r.err);
  return JSON.parse(r.out);
};

before(async () => {
  srv = await startServer({ data: {
    sections: [{ id: "s1", title: "工作", order: 10 }],
    groups: [{ id: "g1", section: "s1", title: "工程", order: 10 }, { id: "g2", section: "s1", title: "今天", order: 20 }],
    items: [
      { id: "a", group: "g1", title: "写测试", status: "todo", priority: "high", due: "2099-12-31", note: "第一行备注\n第二行细节", order: 10 },
      { id: "b", group: "g1", title: "复习计算智能", status: "agent", order: 20, agent: { where: "air-1", since: "2026-11-09T01:00:00.000Z", lastSeen: "2026-11-09T02:00:00.000Z" } },
      { id: "c", group: "g2", title: "打卡任务", status: "todo", order: 10, repeat: { days: [0, 1, 2, 3, 4, 5, 6], time: "" } },
      { id: "d", group: "g2", title: "已完成", status: "done", order: 20, doneAt: "2026-11-08T04:00:00.000Z" },
    ],
  } });
});
after(() => srv?.stop());

test("today --json: 合法 JSON，条目、中文状态名和排序都对", async () => {
  const j = asJson(await run(["today", "--json"]));
  assert.equal(j.ok, true);
  assert.equal(j.command, "today");
  assert.equal(j.server, srv.base);
  const ids = j.items.map((i) => i.id);
  assert.deepEqual(ids, ["a", "b", "c"], "按分区 → 卡片 → 优先级/order 排");
  assert.equal(j.items[0].statusLabel, "还没做");
  assert.equal(j.items[1].statusLabel, "Agent 在做");
  assert.equal(j.items[2].scheduled, true);
  assert.equal(j.items[2].doneToday, false);
});

test("--json 时 stdout 只有一个 JSON 对象", async () => {
  const r = await run(["list", "--json"]);
  assert.equal(r.code, 0, r.err);
  assert.equal(r.out.trim().split("\n").length, 1);
  assert.equal(JSON.parse(r.out).ok, true);
});

test("get：拿到备注全文", async () => {
  const j = asJson(await run(["get", "a", "--json"]));
  assert.equal(j.items.length, 1);
  assert.equal(j.items[0].note, "第一行备注\n第二行细节");
  assert.equal(j.items[0].noteBrief, "第一行备注");
});

test("add：板上真的多了一条", async () => {
  const before = asJson(await run(["list", "--json", "--all"])).items.length;
  const j = asJson(await run(["add", "新增任务", "--group", "工程", "--json"]));
  assert.equal(j.items.length, 1);
  assert.equal(j.items[0].title, "新增任务");
  const after = asJson(await run(["list", "--json", "--all"])).items.length;
  assert.equal(after, before + 1);
});

test("comment：加评论，--json 里对应条目的 comments 多一条", async () => {
  const before = asJson(await run(["get", "a", "--json"])).items[0].comments.length;
  const j = asJson(await run(["comment", "a", "已跑通 B1/B2，吞吐 0.0681 task/s", "--actor", "claude", "--json"]));
  assert.equal(j.items.length, 1);
  assert.equal(j.items[0].comments.length, before + 1);
  const c = j.items[0].comments.at(-1);
  assert.match(c.ts, /^\d{4}-\d{2}-\d{2}T/);
  assert.equal(c.actor, "claude");
  assert.equal(c.text, "已跑通 B1/B2，吞吐 0.0681 task/s");

  const h = await run(["comment", "a", "再记一笔", "--no-color"]);
  assert.equal(h.code, 0, h.err);
  assert.match(h.out, /^已评论：\[a\] 写测试/);
});

test("get --json：拿得到评论列表", async () => {
  const j = asJson(await run(["get", "a", "--json"]));
  const comments = j.items[0].comments;
  assert.ok(comments.length >= 2);
  assert.ok(comments.some((c) => c.text === "已跑通 B1/B2，吞吐 0.0681 task/s"));
  assert.ok(comments.every((c) => c.ts && c.actor && c.text));
});

test("找不到的条目：退出码 1，stderr 有中文说明，--json 时 stdout 仍是错误 JSON", async () => {
  const r = await run(["get", "没有这一条"]);
  assert.equal(r.code, 1);
  assert.equal(r.out, "");
  assert.match(r.err, /找不到条目/);

  const jr = await run(["get", "没有这一条", "--json"]);
  assert.equal(jr.code, 1);
  assert.equal(JSON.parse(jr.out).ok, false);
});

test("人读输出包含标题和卡片名，并且没有 ANSI 颜色码", async () => {
  const r = await run(["list", "--group", "工程", "--no-color"]);
  assert.equal(r.code, 0, r.err);
  assert.match(r.out, /写测试/);
  assert.match(r.out, /工程/);
  assert.doesNotMatch(r.out, /\x1b\[/);
});

test("project：set 给条目挂上项目，list --project 只留下这个项目，projects 列出项目", async () => {
  const j = asJson(await run(["set", "a", "--project", "看板", "--json"]));
  assert.equal(j.items[0].project, "看板");
  asJson(await run(["set", "b", "--project", "看板", "--json"]));
  const list = asJson(await run(["list", "--project", "看板", "--json"]));
  assert.deepEqual(list.items.map((i) => i.id).sort(), ["a", "b"]);
  const all = asJson(await run(["list", "--json"]));
  assert.ok(all.items.some((i) => i.project === "看板"), "the item says which project it is in");
  const p = asJson(await run(["projects", "--json"]));
  assert.equal(p.projects.length, 1);
  assert.equal(p.projects[0].name, "看板");
  assert.equal(p.projects[0].open, 2);
  assert.deepEqual(p.projects[0].items.map((i) => i.id).sort(), ["a", "b"]);
  const h = await run(["projects", "--no-color"]);
  assert.equal(h.code, 0, h.err);
  assert.match(h.out, /看板/);
});
