// CLI 的测试：node --test test/*.test.mjs
// 和 server.test.mjs 一样起一个临时服务，再用 child_process 跑 cli/todo.mjs，检查 --json 契约和人读输出。
import { test, before, after } from "node:test";
import assert from "node:assert/strict";
import { spawn } from "node:child_process";
import { createServer } from "node:http";
import { mkdtempSync, rmSync, writeFileSync } from "node:fs";
import { readFile } from "node:fs/promises";
import { tmpdir } from "node:os";
import { dirname, join } from "node:path";
import { fileURLToPath } from "node:url";
import { freePort, startServer } from "./helpers.mjs";
import { startReadingFixture } from "./reading-fixture.mjs";

const CLI = join(dirname(fileURLToPath(import.meta.url)), "..", "cli", "todo.mjs");
let srv;

function run(args, { url = srv.base, env = {}, input } = {}) {
  return new Promise((resolve) => {
    const p = spawn(process.execPath, [CLI, ...args, "--url", url], {
      stdio: [input === undefined ? "ignore" : "pipe", "pipe", "pipe"],
      env: { ...process.env, ...env },
    });
    let out = "", err = "";
    p.stdout.on("data", (s) => (out += s));
    p.stderr.on("data", (s) => (err += s));
    if (input !== undefined) p.stdin.end(input);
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

test("read：走服务端 POST /api/reading；reads 从 GET /api/todo 看到同一条", async () => {
  const fixture = await startReadingFixture();
  try {
    const url = fixture.post("cli");
    const j = asJson(await run(["read", url, "--json"]));
    assert.equal(j.ok, true);
    assert.equal(j.command, "read");

    const todo = await (await fetch(`${srv.base}/api/todo`)).json();
    const entry = todo.extras.readingList.find((e) => e.url === url);
    assert.ok(entry, "the link is in extras.readingList");
    assert.equal(entry.title, "CLI 加的文章");
    assert.equal(entry.source, "测试站");
    assert.match(entry.cover, /^\/covers\/[0-9a-f]{20}\.png$/);
    assert.equal(entry.cover.startsWith("/covers/"), true);

    const h = await run(["read", url, "--no-color"]);
    assert.equal(h.code, 0, h.err);
    assert.match(h.out, /已加入阅读清单：CLI 加的文章（有封面）/);

    const reads = await run(["reads", "--no-color"]);
    assert.equal(reads.code, 0, reads.err);
    assert.match(reads.out, /CLI 加的文章/);
    assert.match(reads.out, /测试站/);
    assert.match(reads.out, new RegExp(url.replace(/[.*+?^${}()|[\]\\]/g, "\\$&")));
  } finally {
    await fixture.close();
  }
});

test("read 多链接：逐条添加，失败不阻断，报告每条结果", async () => {
  const fixture = await startReadingFixture();
  try {
    const first = fixture.post("a");
    const bad = fixture.post("untitled");
    const last = fixture.post("b");

    const r = await run(["read", first, bad, last, "--json"]);
    assert.equal(r.code, 1, "partial failure exits non-zero");
    const j = JSON.parse(r.out);
    assert.equal(j.ok, false);
    assert.equal(j.error, "加了 2 条，失败 1 条");
    assert.equal(j.added, 2);
    assert.equal(j.failed, 1);
    assert.deepEqual(j.results.map((x) => x.ok), [true, false, true]);
    assert.equal(j.results[0].title, "第一篇");
    assert.equal(j.results[1].url, bad);
    assert.match(j.results[1].error, /找不到标题/);
    assert.equal(j.results[2].title, "第二篇");

    const todo = await (await fetch(`${srv.base}/api/todo`)).json();
    assert.ok(todo.extras.readingList.some((e) => e.url === first));
    assert.ok(todo.extras.readingList.some((e) => e.url === last));

    const h = await run(["read", first, bad, last, "--no-color"]);
    assert.equal(h.code, 1);
    assert.match(h.out, /加了：第一篇/);
    assert.match(h.out, /失败：/);
    assert.match(h.out, /找不到标题/);
    assert.match(h.out, /加了 2 条，失败 1 条/);
  } finally {
    await fixture.close();
  }
});

test("read - / --file：逐行读链接，忽略空行和 # 注释", async () => {
  const fixture = await startReadingFixture();
  const dir = mkdtempSync(join(tmpdir(), "todo-read-links-"));
  try {
    const a = fixture.post("a");
    const b = fixture.post("b");
    const stdinRun = await run(["read", "-", "--json"], { input: `# 注释\n\n${a}\n  ${b}  \n` });
    assert.equal(stdinRun.code, 0, stdinRun.err);
    const sj = JSON.parse(stdinRun.out);
    assert.equal(sj.ok, true);
    assert.equal(sj.added, 2);
    assert.equal(sj.failed, 0);
    assert.deepEqual(sj.results.map((x) => x.title), ["第一篇", "第二篇"]);

    const c = fixture.post("cli");
    const d = fixture.post("rel");
    const file = join(dir, "links.txt");
    writeFileSync(file, `# 文件里的注释\n\n${c}\n${d}\n`);
    const fileRun = await run(["read", "--file", file, "--json"]);
    assert.equal(fileRun.code, 0, fileRun.err);
    const fj = JSON.parse(fileRun.out);
    assert.equal(fj.ok, true);
    assert.equal(fj.added, 2);
    assert.equal(fj.failed, 0);
    assert.deepEqual(fj.results.map((x) => x.title), ["CLI 加的文章", "相对封面"]);
  } finally {
    rmSync(dir, { recursive: true, force: true });
    await fixture.close();
  }
});

test("read-close / reads 默认未读 / --all 标已读 / read-purge 删除已读", async () => {
  const fixture = await startReadingFixture();
  try {
    const readUrl = fixture.post("b");
    const keepUrl = fixture.post("a");
    asJson(await run(["read", readUrl, "--json"]));
    asJson(await run(["read", keepUrl, "--json"]));

    const close = await run(["read-close", readUrl, "--no-color"]);
    assert.equal(close.code, 0, close.err);
    assert.match(close.out, /已读完：第二篇/);

    const unread = asJson(await run(["reads", "--json"]));
    assert.equal(unread.command, "reads");
    assert.equal(unread.readingList.some((e) => e.url === readUrl), false, "closed entries are not in the default list");
    assert.equal(unread.readingList.some((e) => e.url === keepUrl), true);

    const unreadText = await run(["reads", "--no-color"]);
    assert.equal(unreadText.code, 0, unreadText.err);
    assert.equal(unreadText.out.includes(`\n  ${readUrl}\n`), false, "human output hides read entries by default");
    assert.match(unreadText.out, /第一篇/);

    const all = asJson(await run(["reads", "--all", "--json"]));
    const readEntry = all.readingList.find((e) => e.url === readUrl);
    assert.ok(readEntry?.readAt, "--all includes the read entry with readAt");
    const allText = await run(["reads", "--all", "--no-color"]);
    assert.equal(allText.code, 0, allText.err);
    assert.match(allText.out, /第二篇（已读 \d{4}-\d{2}-\d{2}）/);

    const purge = await run(["read-purge", "--no-color"]);
    assert.equal(purge.code, 0, purge.err);
    assert.match(purge.out, /已删除 1 条已读文章/);
    const todo = await (await fetch(`${srv.base}/api/todo`)).json();
    assert.equal(todo.extras.readingList.some((e) => e.url === readUrl), false, "read-purge deletes only read entries");
    assert.equal(todo.extras.readingList.some((e) => e.url === keepUrl), true, "unread entries remain");

    const again = await run(["read-purge", "--no-color"]);
    assert.equal(again.code, 0, again.err);
    assert.match(again.out, /没有已读条目/);
  } finally {
    await fixture.close();
  }
});

test("read：非 http(s) 链接在 CLI 就被拒；抓不到标题时服务端报错", async () => {
  const ftp = await run(["read", "ftp://example.com/a"]);
  assert.equal(ftp.code, 1);
  assert.match(ftp.err, /http\(s\)/);

  const fixture = await startReadingFixture();
  try {
    const r = await run(["read", fixture.post("untitled")]);
    assert.equal(r.code, 1);
    assert.match(r.err, /找不到标题/);
  } finally {
    await fixture.close();
  }
});

test("看板服务没起：read/reads 报明确错误并提示 launchctl kickstart", async () => {
  const dead = `http://127.0.0.1:${await freePort()}`;
  for (const args of [["read", "http://127.0.0.1:9/x"], ["reads"]]) {
    const r = await new Promise((resolve) => {
      const p = spawn(process.execPath, [CLI, ...args, "--url", dead], { stdio: ["ignore", "pipe", "pipe"] });
      let out = "", err = "";
      p.stdout.on("data", (s) => (out += s));
      p.stderr.on("data", (s) => (err += s));
      p.on("close", (code) => resolve({ code, out, err }));
    });
    assert.equal(r.code, 1, `${args[0]} must fail when the board is down`);
    assert.match(r.err, /launchctl kickstart -k gui\/\$\(id -u\)\/local\.todo\.board/);
  }
});

test("看板响应超时：普通命令用中性文案，read 才说明可能还在抓取文章，都不提示 launchctl kickstart", async () => {
  const slow = createServer((_req, _res) => {});
  await new Promise((resolve) => slow.listen(0, "127.0.0.1", resolve));
  const url = `http://127.0.0.1:${slow.address().port}`;
  try {
    for (const args of [["list"], ["reads"], ["read", "https://example.com/a"]]) {
      const r = await run(args, { url, env: { TODO_CLI_TIMEOUT_MS: "150" } });
      assert.equal(r.code, 1, `${args[0]} must fail on timeout`);
      assert.match(r.err, /看板响应超时/);
      if (args[0] === "read") assert.match(r.err, /可能还在抓取文章/);
      else assert.doesNotMatch(r.err, /抓取文章/);
      assert.doesNotMatch(r.err, /launchctl kickstart/);
      assert.doesNotMatch(r.err, /看板服务没起/);
    }
  } finally {
    slow.closeAllConnections?.();
    await new Promise((resolve) => slow.close(resolve));
  }
});

test("CLI 不再自己抓取：没有 core/reading 或 core/covers 的引用", async () => {
  const source = await readFile(CLI, "utf8");
  assert.doesNotMatch(source, /core\/reading\.mjs|core\/covers\.mjs/);
  assert.doesNotMatch(source, /\b(fetchPage|fetchImage|saveCover|titleOf|coverOf|sourceOf)\b/);
});
