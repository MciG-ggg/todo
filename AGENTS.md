# 给 agent 的说明

这个看板给一个人和多个 agent 共用。网页、CLI 和所有脚本读写的都是同一份数据。

## 板在哪

| | |
|---|---|
| 地址 | `http://127.0.0.1:4404` |
| 数据 | `~/.local/share/todo/todo.db`（SQLite） |
| 源码 | 本仓库 |

不要直接改 `todo.db`，也不要用 `sqlite3` 写它。直接改库会绕过 `rev`、`updatedAt`、归一化和变更日志，网页和 CLI 看到的状态会不一致。要写就用 API 或 CLI。

## CLI 速查

```sh
todo today --json              # 我现在该做的 + 派给 agent 的 + 今天该打卡还没打的 + 逾期没打卡的
todo list --group 在飞         # 按卡片列条目
todo get tmw3jptu737z          # 单条详情，备注全文
todo comment tmw3jptu737z "已跑通 B1/B2，吞吐 0.0681 task/s"  # 给条目录评论
todo mine --where air-1        # 挂在 air-1 的活儿
todo add "看 PR" --group 工程  # 加条目
todo done tmw3jptu737z         # 标记做完
todo list --project nanovllm  # 只列某个项目的条目
todo projects                  # 有哪些项目，各有几条
```

安装：`ln -s "$PWD/cli/todo.mjs" ~/.local/bin/todo`，或在本仓库跑 `npm link`。看板要密码时设 `TODO_PASSWORD_FILE`，或给每条命令加 `--password-file`。完整命令、筛选和 `--json` 字段见 `todo --help`。

## 数据形状

`GET /api/todo` 返回整份文档：

```json
{ "version": 2, "rev": 42, "updatedAt": "…", "sections": [], "groups": [], "items": [], "places": [], "theme": {}, "settings": {}, "extras": {} }
```

- **section（分区）**：`{id, title, order}`，看板的一级分组。
- **group（卡片）**：`{id, section, title, order}`，属于一个 section。条目只挂在 group 上，不直接挂 section。
- **item（条目）**：
  - `status`：`todo`（还没做）、`doing`（我在做）、`agent`（Agent 在做）、`waiting`（等别人）、`done`（做完了）、`dropped`（不做了）
  - `priority`：`high`、`medium`、`low`；没有优先级就没有这个字段
  - `group`：所属卡片的 id
  - `project`：项目名（字符串），没有就没有这个字段。项目只是挂在条目上的一个名字，**条目不会因此换卡片**；网页上顶栏切到「项目」就能看到每个项目的全部条目
  - `due`：截止日期，通常 `YYYY-MM-DD`，也可以带时间或写成 `10-21`
  - `repeat`：打卡规则 `{days: [1,2,3,4,5], time: "09:00"}`；`days` 用 JS 星期（0 = 周日，1 = 周一）
  - **过期没打卡**：该打卡的日子过了还没打卡，网页上是个红叉，而且**不能再补**（服务端直接拒，`todo check --date` 会报
    「过期了，不能补打卡」）。routine 从第一次打卡或建条目那天开始算，更早的日子不算欠账
  - `doneDates`：已打卡的日期，例如 `["2026-11-09"]`
  - `agent`：`{where, note, since, lastSeen}`；`where` 是机器或 agent 的名字，`since` 是挂上去的时间，`lastSeen` 是上次查看的时间
  - `waitingOn`：在等谁；`reason`：不做了的原因；`note`：备注，可以多行
  - `comments`：评论列表，从旧到新，每条 `{ts, actor, text}`；`actor` 是写操作署名，`ts` 是评论时间。写完活儿留一句进展，人或下一个 agent 打开网页/CLI 就能看到
  - `order`：同一张卡片内的排序值，小的在前
- 卡片内的显示顺序：先按优先级（high → medium → low → 无），再按 `order`。CLI 和网页用的是同一个函数。

## 三个坑

1. **写操作返回整份文档。** 每个 `POST`/`PATCH`/`DELETE` 成功后的响应都是 normalize 过的完整文档，包括 `rev` 和所有 section/group/item。把它当成最新状态直接用，别拿旧文档和响应做 merge。
2. **没有推送。** 网页每 15 秒轮询一次；CLI 每次命令现拉一次。两条命令之间看板可能已经变了，写完要重新读。
3. **没有乐观锁。** 写接口不检查 `rev`，后写覆盖前写。两个 agent 同时改同一条时，后一个的字段会盖掉前一个。改之前先 `todo get <id>`，改的时候只传要改的字段。

## --json

`--json` 时 stdout 只有一个 JSON 对象，其它输出都走 stderr；失败时也是 JSON：`{"ok": false, "error": "…"}`，退出码 1。

顶层字段：`ok`、`command`、`generatedAt`、`rev`、`server`、`items`、`sections`、`warnings`。`items` 的字段见 `todo --help` 的 `--json` 一节。`sections` 是分区和卡片的树，卡片上的 `count` 是未完成条目数。`todo projects --json` 另有 `projects`：每个项目 `{name, open, total, updatedAt, items}`。

改项目名用 `todo set <id> --project <名字>`；整块改用接口 `PATCH /api/projects {"from": "旧名", "to": "新名"}`（每个条目一起改），`DELETE /api/projects {"name": "名字"}` 把项目从条目上摘掉（条目本身留着）。

## actor

写操作会记下是谁改的，来源是 `X-Actor` 头（CLI 用 `--actor`）。服务端只接受这些名字：

| actor | 含义 |
|---|---|
| `pi` | pi |
| `canvas-sync` | Canvas 同步 |
| `assistant` | 通用 assistant（CLI 的默认值） |
| `alma` | Alma |
| `codex` | Codex |
| `claude` | Claude |
| `dsh` | dsh |
| `herdr` | herdr |

其它值一律记成 `board`（网页）。写操作时用 `--actor <你的名字>` 署名；名字不在表里会被记成 `board`，以后查变更来源时就找不到人。
