#!/usr/bin/env node
// 看板的命令行前端：一条命令读完整个看板，按网页同一套规则筛出条目；写操作走 client.mjs，成功后拿服务端返回的整份新文档。
// 规则不在这里重写：状态名、排序、截止日期和重复项都来自 lib.mjs 与 web/lib（网页用的是同一份）。

import { readFileSync } from "node:fs";
import { createClient } from "../client.mjs";
import * as L from "../lib.mjs";
import { dueInfo } from "../web/lib/due.js";
import { ago, dur, hoursSince } from "../web/lib/time.js";
import { cardName } from "../web/lib/model.js";
import { projectsOf } from "../web/lib/projects.js";

const DEFAULT_URL = "http://127.0.0.1:4404";
const DEFAULT_ACTOR = "assistant";
const BOARD_START_HINT = "launchctl kickstart -k gui/$(id -u)/local.todo.board";
const REGULAR_TIMEOUT_MS = 15_000;
const READ_TIMEOUT_MS = 60_000;

// A board request that tells the caller how to start the service when it is not running. A response error (with an
// HTTP status) is passed through as is; only a connection failure gets the launchd hint.
async function boardRequest(send) {
  try {
    return await send();
  } catch (e) {
    if (!e || typeof e.status === "number" || e.timeout) throw e;
    throw new Error(`${e.message}；看板服务没起的话先运行：${BOARD_START_HINT}`);
  }
}
const PRIORITY_LABEL = { high: "高", medium: "中", low: "低" };

const GLOBAL_OPTIONS = new Set(["json", "actor", "url", "password-file", "no-color", "help"]);
const BOOLEAN_OPTIONS = new Set(["json", "no-color", "all", "full", "seen", "help"]);
const VALUE_OPTIONS = new Set(["actor", "url", "password-file", "where", "group", "section", "status", "priority", "due", "note", "title", "date", "project", "file"]);

const HELP = `todo — 看板的命令行前端

用法：todo <命令> [选项]

命令：
  today                          我现在该做的：todo/doing、派给 agent 的、今天该打卡还没打的、逾期没打卡的
  mine --where <地方>            挂在这个地方的活儿（按 agent.where 精确匹配）
  stale                          超过 settings.staleHours 没看过的 agent 活儿
  list                           按卡片列条目（默认只看未完成）
  find <关键词>                  标题或备注里包含关键词的条目
  get <id或标题片段>             单条详情，备注全文
  groups                         卡片列表：id、标题、分区、未完成条目数
  sections                       分区列表
  projects                       项目列表：名字、未完成条目数
  add <标题> --group <卡片>      加条目
  set <id>                       改条目
  done <id>                      标记做完
  check <id> [--date YYYY-MM-DD] 打卡（过了那天就不能再补）
  comment <id> "文本"            给条目录评论
  move <id> up|down              在卡片内排序
  rm <id>                        删除
  read <url> [<url> ...]         把文章加进阅读清单（可多条）
  read -                         从标准输入逐行读链接（空行和 # 开头忽略）
  read --file <路径>             从文件逐行读链接（同样的忽略规则）
  read-close <url>               读完关掉（不再出现在未读清单）
  read-purge                     删除所有已读条目
  reads [--all]                  列出未读文章（--all 含已读）

list 的筛选：
  --group <id或标题片段>         --section <id或标题片段>
  --project <项目名>             只要这个项目的条目
  --status <状态>                --priority high|medium|low
  --due before:YYYY-MM-DD|overdue
  --all                          含已做完和不做的
  --full                         备注全文

add 的选项：--note --due --priority --status --where --project
set 的选项：--status --title --note --due --priority --group --seen --project

全局选项：
  --json                         只输出一个 JSON 对象
  --actor <名字>                 写操作署名（默认 ${DEFAULT_ACTOR}，或环境变量 TODO_ACTOR）
  --url <地址>                   默认 ${DEFAULT_URL} 或 TODO_URL
  --password-file <路径>         或 TODO_PASSWORD_FILE
  --no-color                     不输出颜色
  -h, --help                     这份说明

--json 的字段：
  顶层：ok command generatedAt rev server items sections warnings
        （read 批量另带 results / added / failed；reads 另带 readingList）
  item：id title status statusLabel group groupTitle section sectionTitle priority due dueRel
        note noteBrief repeatLabel scheduled doneToday streak streakUnit missed where agentActive stale order updatedAt
        waitingOn reason agent repeat comments
  失败：{ok:false, error}，退出码 1

状态：todo doing agent waiting done dropped
优先级：high medium low

例：
  todo today --json
  todo list --group 在飞
  todo get tmw3jptu737z
  todo add "看 PR" --group 工程 --due 2026-11-20 --priority high
  todo list --project nanovllm-omni
  todo done tmw3jptu737z --actor claude`;

// 输出的颜色只在终端里开；管道和 --no-color 都保持纯文本
let color = false;
const dim = (s) => (color ? `\x1b[2m${s}\x1b[0m` : s);
const bold = (s) => (color ? `\x1b[1m${s}\x1b[0m` : s);
const out = (s = "") => process.stdout.write(`${s}\n`);
const err = (s) => process.stderr.write(`${s}\n`);

const pad2 = (n) => String(n).padStart(2, "0");

/** 本地时间的 ISO 写法，和看板返回的时间同一时区：2026-11-09T20:55:00+08:00 */
function localIso(d = new Date()) {
  const off = -d.getTimezoneOffset(), sign = off >= 0 ? "+" : "-", abs = Math.abs(off);
  return `${d.getFullYear()}-${pad2(d.getMonth() + 1)}-${pad2(d.getDate())}T${pad2(d.getHours())}:${pad2(d.getMinutes())}:${pad2(d.getSeconds())}${sign}${pad2(Math.floor(abs / 60))}:${pad2(abs % 60)}`;
}

function parse(argv) {
  const opts = {}, pos = [], used = new Set();
  for (let i = 0; i < argv.length; i++) {
    const a = argv[i];
    if (a === "--") { pos.push(...argv.slice(i + 1)); break; }
    if (a === "-h") { opts.help = true; used.add("help"); continue; }
    if (a.startsWith("--")) {
      const eq = a.indexOf("="), key = eq === -1 ? a.slice(2) : a.slice(2, eq);
      if (!BOOLEAN_OPTIONS.has(key) && !VALUE_OPTIONS.has(key)) throw new Error(`未知选项：--${key}`);
      used.add(key);
      if (BOOLEAN_OPTIONS.has(key)) {
        if (eq !== -1) throw new Error(`--${key} 是一个开关，不带值`);
        opts[key] = true;
        continue;
      }
      if (eq !== -1) { opts[key] = a.slice(eq + 1); continue; }
      if (i + 1 >= argv.length || argv[i + 1].startsWith("--")) throw new Error(`--${key} 需要一个值`);
      opts[key] = argv[++i];
      continue;
    }
    if (a.startsWith("-") && a.length > 1) throw new Error(`未知选项：${a}`);
    pos.push(a);
  }
  return { opts, pos, used };
}

const staleHoursOf = (doc) => doc.settings?.staleHours ?? 3;

function viewOf(doc, it) {
  const g = doc.groups.find((x) => x.id === it.group);
  const s = g ? doc.sections.find((x) => x.id === g.section) : undefined;
  const rs = L.repeatState(it);
  const note = it.note ?? "";
  return {
    id: it.id,
    title: it.title,
    status: it.status,
    statusLabel: L.LABEL[it.status] ?? it.status,
    group: it.group,
    groupTitle: g ? cardName(doc, g) : it.group,
    project: it.project ?? "",
    section: g?.section ?? "",
    sectionTitle: s?.title ?? "",
    priority: it.priority ?? null,
    due: it.due ?? "",
    dueRel: dueInfo(it.due)?.rel ?? "",
    note,
    noteBrief: clip(firstLine(note), 60),
    repeatLabel: rs?.label ?? "",
    scheduled: rs?.scheduled ?? false,
    doneToday: rs?.done ?? false,
    streak: rs?.streak ?? 0,
    streakUnit: rs?.unit ?? "",
    missed: L.missedDays(it),
    where: (it.agent?.where ?? "").trim(),
    agentActive: L.agentActive(it),
    stale: it.status === "agent" && hoursSince(it.agent?.lastSeen) > staleHoursOf(doc),
    order: it.order ?? 0,
    updatedAt: it.updatedAt ?? "",
    waitingOn: it.waitingOn ?? "",
    reason: it.reason ?? "",
    agent: it.agent ? { where: (it.agent.where ?? "").trim(), note: it.agent.note ?? "", since: it.agent.since ?? "", lastSeen: it.agent.lastSeen ?? "" } : null,
    repeat: it.repeat ?? null,
    comments: it.comments ?? [],
  };
}

/** 网页的顺序：分区 → 卡片 → 卡片内按优先级再按 order */
function allViews(doc) {
  const views = [];
  for (const s of L.sectionsOf(doc)) for (const g of L.groupsOf(doc, s.id)) for (const it of L.sortedItems(doc, g.id)) views.push(viewOf(doc, it));
  return views;
}

function sectionTree(doc) {
  return L.sectionsOf(doc).map((s) => ({
    id: s.id,
    title: s.title,
    order: s.order ?? 0,
    groups: L.groupsOf(doc, s.id).map((g) => ({
      id: g.id,
      title: g.title,
      count: L.itemsOf(doc, g.id).filter((i) => L.OPEN.includes(i.status)).length,
    })),
  }));
}

const firstLine = (s) => String(s ?? "").split("\n").map((l) => l.trim()).find(Boolean) ?? "";
const clip = (s, n) => (s.length > n ? `${s.slice(0, n)}…` : s);

function dueText(v) {
  const d = dueInfo(v.due);
  return d ? `${d.date}（${d.rel}）` : v.due;
}

function lineOf(v, full = false) {
  const bits = [`${L.ICON[v.status] ?? ""} [${v.id}] ${v.title}`, v.groupTitle];
  if (v.project) bits.push(`项目 ${v.project}`);
  if (v.due) bits.push(`截止 ${dueText(v)}`);
  if (v.priority) bits.push(`优先 ${PRIORITY_LABEL[v.priority] ?? v.priority}`);
  let line = bits.filter(Boolean).join(" · ");
  if (full) {
    if (v.note) line += `\n${v.note.split("\n").map((l) => `    ${dim(l)}`).join("\n")}`;
  } else if (v.noteBrief) {
    line += `  ${dim(v.noteBrief)}`;
  }
  return line;
}

function printGrouped(views, full = false) {
  if (!views.length) { out("没有条目。"); return; }
  let section, group;
  for (const v of views) {
    if (v.section !== section) {
      out(bold(`## ${v.sectionTitle || "（没有分区）"}`));
      section = v.section;
      group = undefined;
    }
    if (v.group !== group) {
      if (v.groupTitle !== v.sectionTitle) out(bold(`### ${v.groupTitle}`));
      group = v.group;
    }
    out(lineOf(v, full));
  }
}

function printBlock(title, views, suffix = () => "") {
  out(bold(`## ${title}（${views.length}）`));
  if (!views.length) { out("（没有）"); return; }
  for (const v of views) out(lineOf(v) + suffix(v));
}

function printDetail(v) {
  out(`${L.ICON[v.status] ?? ""} [${v.id}] ${v.title}`);
  out(`状态：${v.statusLabel}（${v.status}）`);
  out(`卡片：${v.sectionTitle}${v.groupTitle !== v.sectionTitle ? ` · ${v.groupTitle}` : ""}（${v.group}）`);
  if (v.project) out(`项目：${v.project}`);
  if (v.due) out(`截止：${v.due}${v.dueRel ? `（${v.dueRel}）` : ""}`);
  if (v.priority) out(`优先级：${PRIORITY_LABEL[v.priority] ?? v.priority}（${v.priority}）`);
  if (v.repeatLabel) {
    const today = !v.scheduled ? "今天不用做" : v.doneToday ? "今天做完了" : "今天还没做";
    out(`重复：${v.repeatLabel}（${today}${v.streak ? `；连续 ${v.streak} ${v.streakUnit}` : ""}）`);
  }
  if (v.missed.length) {
    const days = v.missed.slice(0, 5).join("、");
    out(`近 30 天逾期：${v.missed.length} 次（${days}${v.missed.length > 5 ? "…" : ""}），过期了补不回来`);
  }
  if (v.where) {
    const since = v.agent?.since ? `，挂了 ${dur(v.agent.since)}` : "";
    const seen = v.agent?.lastSeen ? `，上次看 ${ago(v.agent.lastSeen)}` : "";
    out(`挂在：${v.where}${since}${seen}`);
  }
  if (v.waitingOn) out(`在等：${v.waitingOn}`);
  if (v.reason) out(`原因：${v.reason}`);
  if (v.agent?.note) out(`Agent 备注：${v.agent.note}`);
  out("备注：");
  out(v.note || "（没有）");
  if (v.comments.length) {
    out(`评论（${v.comments.length}）：`);
    for (const c of v.comments) out(`  ${c.actor} · ${ago(c.ts)}：${c.text}`);
  }
}

function agentSuffix(v) {
  const where = v.where || "没写";
  const seen = v.agent?.lastSeen ? `上次看 ${ago(v.agent.lastSeen)}` : "还没看过";
  return dim(`  ${where} · ${seen}${v.stale ? " · 该看了" : ""}`);
}

function checkSuffix(v) {
  return dim(`  ${v.repeatLabel} · 今天还没做${v.streak ? ` · 连续 ${v.streak} ${v.streakUnit}` : ""}`);
}

function missedSuffix(v) {
  const days = v.missed.slice(0, 5).join("、");
  return dim(`  ${v.repeatLabel} · 近 30 天逾期 ${v.missed.length} 次（${days}${v.missed.length > 5 ? "…" : ""}）· 补不回来了`);
}

function dueFilter(spec) {
  if (spec === "overdue") return (v) => !!dueInfo(v.due)?.over;
  const m = /^before:(\d{4}-\d{2}-\d{2})$/.exec(spec);
  if (!m) throw new Error(`--due 要么 before:YYYY-MM-DD 要么 overdue：${spec}`);
  return (v) => {
    const d = dueInfo(v.due);
    return !!d && d.key < m[1];
  };
}

function needStatus(s) {
  if (s !== undefined && !L.ORDER.includes(s)) throw new Error(`未知状态：${s}（可选：${L.ORDER.join("、")}）`);
}

function needPriority(s) {
  if (s !== undefined && s !== "" && !L.PRIORITIES.includes(s)) throw new Error(`未知优先级：${s}（可选：${L.PRIORITIES.join("、")}）`);
}

function findOrFail(doc, ref) {
  const it = L.findItem(doc, ref);
  if (!it) throw new Error(`找不到条目：${ref}`);
  return it;
}

async function refetch(client, id) {
  const doc = await client.getDoc();
  const it = doc.items.find((i) => i.id === id);
  if (!it) throw new Error(`改完后找不到条目：${id}`);
  return { doc, it };
}

function linkLines(text) {
  return String(text).split(/\r?\n/).map((line) => line.trim()).filter((line) => line && !line.startsWith("#"));
}

async function readStdinText() {
  let text = "";
  process.stdin.setEncoding("utf8");
  for await (const chunk of process.stdin) text += chunk;
  return text;
}

async function sendReading(client, url, title) {
  const link = String(url ?? "").trim();
  if (!/^https?:\/\//i.test(link)) throw new Error(`read 需要一个 http(s) 链接：${link}`);
  const body = title ? { url: link, title } : { url: link };
  const timeoutMs = Number(process.env.TODO_CLI_TIMEOUT_MS) || READ_TIMEOUT_MS;
  return L.normalize(await boardRequest(async () => {
    try {
      return await client.request("POST", "/api/reading", body, { timeoutMs });
    } catch (e) {
      if (!e?.timeout) throw e;
      throw Object.assign(
        new Error(`${e.message}；可能还在抓取文章，请稍后刷新阅读清单`),
        { timeout: true, code: "TIMEOUT" }
      );
    }
  }));
}

const COMMANDS = {
  today: {
    options: [],
    run: async ({ client }) => {
      const doc = await client.getDoc();
      const views = allViews(doc);
      const doing = views.filter((v) => v.status === "todo" || v.status === "doing");
      const agents = views.filter((v) => v.status === "agent" && v.agentActive);
      const checks = views.filter((v) => v.scheduled && !v.doneToday && L.OPEN.includes(v.status));
      const missed = views.filter((v) => v.missed.length && L.OPEN.includes(v.status));
      const shown = new Set([...doing, ...agents, ...checks, ...missed].map((v) => v.id));
      const items = views.filter((v) => shown.has(v.id));
      return {
        doc, items,
        human: () => {
          printBlock("我现在该做的", doing);
          printBlock("派给 agent 的", agents, agentSuffix);
          printBlock("该打卡还没打", checks, checkSuffix);
          printBlock("逾期没打卡", missed, missedSuffix);
        },
      };
    },
  },

  mine: {
    options: ["where"],
    run: async ({ client, opts }) => {
      const where = opts.where?.trim();
      if (!where) throw new Error("mine 需要 --where <地方>");
      const doc = await client.getDoc();
      const items = allViews(doc).filter((v) => L.OPEN.includes(v.status) && v.where.toLowerCase() === where.toLowerCase());
      return { doc, items, human: () => printGrouped(items) };
    },
  },

  stale: {
    options: [],
    run: async ({ client }) => {
      const doc = await client.getDoc();
      const items = allViews(doc).filter((v) => v.stale);
      return {
        doc, items,
        human: () => {
          if (!items.length) { out("没有超过时限没看的 agent 活儿。"); return; }
          for (const v of items) out(lineOf(v) + agentSuffix(v));
        },
      };
    },
  },

  list: {
    options: ["group", "section", "status", "priority", "due", "project", "all", "full"],
    run: async ({ client, opts }) => {
      const doc = await client.getDoc();
      const due = opts.due === undefined ? null : dueFilter(opts.due);
      let group = null;
      if (opts.group !== undefined) {
        group = L.findGroup(doc, opts.group);
        if (!group) throw new Error(`没有这个分组：${opts.group}`);
      }
      let section = null;
      if (opts.section !== undefined) {
        section = doc.sections.find((s) => s.id === opts.section) ?? doc.sections.find((s) => s.title.includes(opts.section));
        if (!section) throw new Error(`没有这个分区：${opts.section}`);
      }
      needStatus(opts.status);
      needPriority(opts.priority);
      const project = opts.project?.trim().toLowerCase();
      const items = allViews(doc).filter((v) => (opts.all || L.OPEN.includes(v.status))
        && (!group || v.group === group.id)
        && (!section || v.section === section.id)
        && (!project || v.project.toLowerCase().includes(project))
        && (opts.status === undefined || v.status === opts.status)
        && (opts.priority === undefined || v.priority === opts.priority)
        && (!due || due(v)));
      return { doc, items, human: () => printGrouped(items, !!opts.full) };
    },
  },

  find: {
    options: [],
    run: async ({ client, pos }) => {
      if (!pos.length) throw new Error("find 需要关键词：todo find 关键词");
      const q = pos.join(" ").toLowerCase();
      const doc = await client.getDoc();
      const items = allViews(doc).filter((v) => v.title.toLowerCase().includes(q) || v.note.toLowerCase().includes(q));
      return { doc, items, human: () => printGrouped(items) };
    },
  },

  get: {
    options: [],
    run: async ({ client, pos }) => {
      if (pos.length !== 1) throw new Error("get 需要一条：id 或标题片段");
      const doc = await client.getDoc();
      const v = viewOf(doc, findOrFail(doc, pos[0]));
      return { doc, items: [v], human: () => printDetail(v) };
    },
  },

  groups: {
    options: [],
    run: async ({ client }) => {
      const doc = await client.getDoc();
      return {
        doc, items: [],
        human: () => {
          if (!doc.sections.length) { out("没有分区。"); return; }
          for (const s of L.sectionsOf(doc)) {
            out(bold(`## ${s.title}`));
            const groups = L.groupsOf(doc, s.id);
            if (!groups.length) { out("（没有卡片）"); continue; }
            for (const g of groups) {
              const n = L.itemsOf(doc, g.id).filter((i) => L.OPEN.includes(i.status)).length;
              out(`[${g.id}] ${g.title} · ${s.title} · ${n} 条未完成`);
            }
          }
        },
      };
    },
  },

  sections: {
    options: [],
    run: async ({ client }) => {
      const doc = await client.getDoc();
      return {
        doc, items: [],
        human: () => {
          if (!doc.sections.length) { out("没有分区。"); return; }
          for (const s of L.sectionsOf(doc)) {
            const groups = L.groupsOf(doc, s.id), ids = new Set(groups.map((g) => g.id));
            const n = doc.items.filter((i) => ids.has(i.group) && L.OPEN.includes(i.status)).length;
            out(`[${s.id}] ${s.title} · ${groups.length} 张卡片 · ${n} 条未完成`);
          }
        },
      };
    },
  },

  projects: {
    options: [],
    run: async ({ client }) => {
      const doc = await client.getDoc();
      const list = projectsOf(doc);
      return {
        doc, items: [],
        projects: list.map((p) => ({
          name: p.name,
          open: p.open,
          total: p.items.length,
          updatedAt: p.updatedAt,
          items: p.items.map((i) => ({ id: i.id, title: i.title, status: i.status, group: i.group })),
        })),
        human: () => {
          if (!list.length) { out("还没有项目（用 todo set <id> --project <名字> 给条目挂上项目）。"); return; }
          for (const p of list) {
            out(bold(`## ${p.name}`) + dim(`（${p.open} 条未完成 / 共 ${p.items.length} 条）`));
            for (const i of p.items) {
              const g = doc.groups.find((x) => x.id === i.group);
              out(`  ${L.ICON[i.status] ?? ""} [${i.id}] ${i.title} · ${g ? cardName(doc, g) : i.group}`);
            }
          }
        },
      };
    },
  },

  add: {
    options: ["group", "note", "due", "priority", "status", "where", "project"],
    run: async ({ client, opts, pos }) => {
      const title = pos.join(" ").trim();
      if (!title) throw new Error(`add 需要标题：todo add "标题" --group <卡片>`);
      if (!opts.group) throw new Error("add 需要 --group <卡片 id 或标题片段>");
      needStatus(opts.status);
      needPriority(opts.priority);
      const doc0 = await client.getDoc();
      const g = L.findGroup(doc0, opts.group);
      if (!g) throw new Error(`没有这个分组：${opts.group}`);
      const before = new Set(doc0.items.map((i) => i.id));
      const doc = L.normalize(await client.request("POST", "/api/items", {
        group: g.id,
        title,
        note: opts.note,
        status: opts.status,
        due: opts.due,
        priority: opts.priority,
        project: opts.project,
        agent: opts.where !== undefined ? { where: opts.where } : undefined,
      }));
      const it = doc.items.find((i) => !before.has(i.id));
      if (!it) throw new Error("服务端没有返回新条目");
      const v = viewOf(doc, it);
      return { doc, items: [v], human: () => out(`已添加：[${v.id}] ${v.title}（${v.groupTitle}）`) };
    },
  },

  set: {
    options: ["status", "title", "note", "due", "priority", "group", "seen", "project"],
    run: async ({ client, opts, pos }) => {
      if (pos.length !== 1) throw new Error("set 需要一条：id 或标题片段");
      const changed = ["status", "title", "note", "due", "priority", "group", "seen", "project"].filter((k) => opts[k] !== undefined);
      if (!changed.length) throw new Error("set 至少要给一项：--status --title --note --due --priority --group --seen --project");
      needStatus(opts.status);
      needPriority(opts.priority);
      const doc0 = await client.getDoc();
      const it = findOrFail(doc0, pos[0]);
      await client.set({
        item: it.id,
        status: opts.status,
        title: opts.title,
        note: opts.note,
        due: opts.due,
        priority: opts.priority,
        group: opts.group,
        seen: opts.seen,
        project: opts.project,
      });
      const { doc, it: after } = await refetch(client, it.id);
      const v = viewOf(doc, after);
      return { doc, items: [v], human: () => out(`已更新：[${v.id}] ${v.title} → ${v.statusLabel}`) };
    },
  },

  done: {
    options: [],
    run: async ({ client, pos }) => {
      if (pos.length !== 1) throw new Error("done 需要一条：id 或标题片段");
      const doc0 = await client.getDoc();
      const it = findOrFail(doc0, pos[0]);
      await client.set({ item: it.id, status: "done" });
      const { doc, it: after } = await refetch(client, it.id);
      const v = viewOf(doc, after);
      return {
        doc, items: [v],
        human: () => out(v.repeatLabel && v.doneToday ? `已打卡：[${v.id}] ${v.title}（${v.repeatLabel}）` : `已完成：[${v.id}] ${v.title}`),
      };
    },
  },

  check: {
    options: ["date"],
    run: async ({ client, opts, pos }) => {
      if (pos.length !== 1) throw new Error("check 需要一条：id 或标题片段");
      if (opts.date !== undefined && !/^\d{4}-\d{2}-\d{2}$/.test(opts.date)) throw new Error(`日期要写成 2026-11-20：${opts.date}`);
      const doc0 = await client.getDoc();
      const it = findOrFail(doc0, pos[0]);
      const before = new Set(it.doneDates ?? []);
      await client.set({ item: it.id, check: opts.date ?? "today" });
      const { doc, it: after } = await refetch(client, it.id);
      const added = (after.doneDates ?? []).filter((d) => !before.has(d));
      const date = opts.date ?? added[added.length - 1] ?? L.repeatState(after)?.key ?? L.ymd(new Date());
      const v = viewOf(doc, after);
      return { doc, items: [v], human: () => out(`已打卡：[${v.id}] ${v.title}（${date}）`) };
    },
  },

  comment: {
    options: [],
    run: async ({ client, pos }) => {
      if (pos.length < 2) throw new Error(`comment 需要：<id或标题片段> "文本"`);
      const doc0 = await client.getDoc();
      const it = findOrFail(doc0, pos[0]);
      await client.comment({ item: it.id, text: pos.slice(1).join(" ") });
      const { doc, it: after } = await refetch(client, it.id);
      const v = viewOf(doc, after);
      return { doc, items: [v], human: () => out(`已评论：[${v.id}] ${v.title}`) };
    },
  },

  move: {
    options: [],
    run: async ({ client, pos }) => {
      if (pos.length !== 2) throw new Error("move 需要：<id或标题片段> up|down");
      const [ref, dir] = pos;
      if (dir !== "up" && dir !== "down") throw new Error(`方向要么 up 要么 down：${dir}`);
      const doc0 = await client.getDoc();
      const it = findOrFail(doc0, ref);
      const doc = L.normalize(await client.request("POST", `/api/items/${encodeURIComponent(it.id)}/move`, { dir, within: "open" }));
      const after = doc.items.find((i) => i.id === it.id);
      if (!after) throw new Error(`移动后找不到条目：${it.id}`);
      const moved = after.order !== it.order;
      const v = viewOf(doc, after);
      return {
        doc, items: [v],
        human: () => out(moved ? `已移动：[${v.id}] ${v.title} ${dir === "up" ? "上移" : "下移"}` : `没有移动：[${v.id}] ${v.title} 已经在${dir === "up" ? "最前" : "最后"}面`),
      };
    },
  },

  rm: {
    options: [],
    run: async ({ client, pos }) => {
      if (pos.length !== 1) throw new Error("rm 需要一条：id 或标题片段");
      const doc0 = await client.getDoc();
      const it = findOrFail(doc0, pos[0]);
      const doc = L.normalize(await client.request("DELETE", `/api/items/${encodeURIComponent(it.id)}`));
      return { doc, items: [], human: () => out(`已删除：[${it.id}] ${it.title}`) };
    },
  },

  read: {
    options: ["title", "cover", "file"],
    run: async ({ client, opts, pos }) => {
      let links;
      if (opts.file !== undefined) {
        if (pos.length) throw new Error("read --file 不能同时给链接");
        let text;
        try {
          text = readFileSync(opts.file, "utf8");
        } catch (e) {
          throw new Error(`读不了文件 ${opts.file}：${e.message}`);
        }
        links = linkLines(text);
      } else if (pos.length === 1 && pos[0] === "-") {
        links = linkLines(await readStdinText());
      } else {
        if (pos.includes("-")) throw new Error("read 的 - 只能单独使用");
        links = pos.map((s) => s.trim()).filter(Boolean);
      }
      if (!links.length) throw new Error("read 没有找到链接");
      if (opts.title && links.length > 1) {
        throw new Error("read 的 --title 只能配一个链接；批量请让每篇文章自己取标题");
      }

      const results = [];
      let doc = null;
      for (const url of links) {
        try {
          const next = await sendReading(client, url, opts.title);
          doc = next;
          const saved = next.extras?.readingList?.find((e) => e.url === url) ?? next.extras?.readingList?.[0];
          results.push({ ok: true, url, title: saved?.title ?? url, cover: Boolean(saved?.cover) });
        } catch (e) {
          results.push({ ok: false, url, error: messageOf(e) });
        }
      }

      const added = results.filter((r) => r.ok).length;
      const failed = results.length - added;
      if (results.length === 1 && failed) throw new Error(results[0].error);
      const summary = `加了 ${added} 条，失败 ${failed} 条`;
      return {
        doc, items: [], results, added, failed,
        exitCode: failed ? 1 : 0,
        error: failed ? summary : undefined,
        human: () => {
          if (results.length === 1 && results[0].ok) {
            const r = results[0];
            out(`已加入阅读清单：${r.title}${r.cover ? "（有封面）" : "（无封面）"}`);
            return;
          }
          for (const r of results) {
            if (r.ok) out(`加了：${r.title}${r.cover ? "（有封面）" : "（无封面）"}\n  ${r.url}`);
            else out(`失败：${r.url}\n  ${r.error}`);
          }
          out(summary);
        },
      };
    },
  },

  "read-close": {
    options: [],
    run: async ({ client, pos }) => {
      const url = pos.join(" ").trim();
      if (!url) throw new Error("read-close 需要一个链接：todo read-close <url>");
      if (!/^https?:\/\//i.test(url)) throw new Error(`read-close 需要一个 http(s) 链接：${url}`);
      const doc = L.normalize(await boardRequest(() => client.request("POST", "/api/reading/done", { url })));
      const entry = doc.extras?.readingList?.find((e) => e.url === url) ?? doc.extras?.readingList?.find((e) => e.readAt);
      return {
        doc, items: [],
        human: () => out(`已读完：${entry?.title ?? url}`),
      };
    },
  },

  "read-purge": {
    options: [],
    run: async ({ client }) => {
      let doc = L.normalize(await boardRequest(() => client.getDoc()));
      const read = (doc.extras?.readingList ?? []).filter((e) => e.readAt);
      for (const entry of read) {
        if (!doc.extras?.readingList?.some((e) => e.url === entry.url)) continue;
        doc = L.normalize(await boardRequest(() => client.request("POST", "/api/reading/remove", { url: entry.url })));
      }
      return {
        doc, items: [],
        human: () => out(read.length ? `已删除 ${read.length} 条已读文章。` : "没有已读条目。"),
      };
    },
  },

  reads: {
    options: ["all"],
    run: async ({ client, opts }) => {
      const doc = await boardRequest(() => client.getDoc());
      const all = Array.isArray(doc.extras?.readingList) ? doc.extras.readingList : [];
      const list = opts.all ? all : all.filter((e) => !e.readAt);
      return {
        doc, items: [], readingList: list,
        human: () => {
          if (!list.length) { out(all.length ? "没有未读文章。" : "阅读清单是空的。"); return; }
          for (const e of list) {
            const read = e.readAt ? `（已读 ${String(e.readAt).slice(0, 10)}）` : "";
            out(`${e.title}${read}\n  ${e.url}${e.source ? `\n  ${e.source}` : ""}`);
          }
        },
      };
    },
  },
};

function fail(message, command, json) {
  process.exitCode = 1;
  if (json) out(JSON.stringify({ ok: false, command: command ?? null, generatedAt: localIso(), error: message }));
  else err(`todo: ${message}`);
}

function messageOf(e) {
  return typeof e.status === "number" ? `看板返回 ${e.status}：${e.message}` : e.message;
}

async function main() {
  const argv = process.argv.slice(2);
  let parsed;
  try {
    parsed = parse(argv);
  } catch (e) {
    return fail(e.message, null, argv.includes("--json"));
  }
  const { opts, pos, used } = parsed;
  if (opts.help) { out(HELP); return; }
  if (!pos.length) {
    if (opts.json) return fail("需要命令：todo --help", null, true);
    out(HELP);
    return;
  }

  const command = pos[0], def = COMMANDS[command];
  if (!def) return fail(`未知命令：${command}`, command, !!opts.json);
  const allowed = new Set([...GLOBAL_OPTIONS, ...def.options]);
  for (const key of used) if (!allowed.has(key)) return fail(`${command} 不认识 --${key}`, command, !!opts.json);

  color = !opts["no-color"] && !process.env.NO_COLOR && !!process.stdout.isTTY;
  const client = createClient({
    url: opts.url ?? process.env.TODO_URL ?? DEFAULT_URL,
    passwordFile: opts["password-file"] ?? process.env.TODO_PASSWORD_FILE,
    actor: opts.actor ?? process.env.TODO_ACTOR ?? DEFAULT_ACTOR,
    timeoutMs: Number(process.env.TODO_CLI_TIMEOUT_MS) || REGULAR_TIMEOUT_MS,
  });

  try {
    const result = await def.run({ client, opts, pos: pos.slice(1) });
    if (opts.json) {
      const ok = result.ok !== false && !result.exitCode;
      out(JSON.stringify({
        ok,
        command,
        generatedAt: localIso(),
        ...(result.error ? { error: result.error } : {}),
        rev: result.doc?.rev ?? null,
        server: client.url,
        items: result.items ?? [],
        sections: result.doc ? sectionTree(result.doc) : [],
        warnings: result.warnings ?? [],
        ...(result.results ? { results: result.results, added: result.added, failed: result.failed } : {}),
        ...(result.projects ? { projects: result.projects } : {}),
        ...(result.readingList ? { readingList: result.readingList } : {}),
      }));
    } else {
      result.human();
    }
    if (result.exitCode) process.exitCode = result.exitCode;
  } catch (e) {
    fail(messageOf(e), command, !!opts.json);
  }
}

main();
