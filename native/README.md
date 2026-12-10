# TodoDesk

看板的 macOS 原生只读客户端：菜单栏图标 + 桌面贴片，不打开网页也能看。

## 它做什么

- 菜单栏显示 `checklist` 图标和未完成条目数。点开是 popover：今天 / 全部两个视图，按分区和卡片排列，支持展开看备注、截止日期、Agent、打卡状态。
- 每行开头的圆圈可以直接完成：普通条目变成 `done`，重复条目记今天的打卡。点击标题区域仍然只展开详情。
- 桌面贴片常驻桌面，每 30 秒刷新；按住顶部标题区拖动，拖右下角改大小，位置和尺寸都记住；顶部可以刷新或收起，从菜单栏的「贴片」按钮重新打开。
- 贴片有两种层级：**桌面层**（默认，在所有应用窗口之下，前台是全屏应用时自动隐藏）和**悬浮层**（在应用窗口之上）。贴片右下角和菜单栏 popover 的「⋯」里都能切换。
- 完成操作和网页走同一个 API，写入署名是 `board`。改标题、备注、状态、评论仍然走网页或 `todo` CLI。
- 不依赖浏览器、不跳转网页；「打开看板」只是可选入口。

## 构建与安装

需要 macOS 14+ 和 Xcode Command Line Tools（`swift`）。

```sh
cd ~/Projects/todo/native
./scripts/install.sh
```

`install.sh` 会构建 `dist/TodoDesk.app`，复制到 `~/Applications/TodoDesk.app` 并启动。之后从启动台或 `open ~/Applications/TodoDesk.app` 打开。

只想构建、不安装：

```sh
./scripts/build.sh
open dist/TodoDesk.app
```

## 配置

| 环境变量 / 文件 | 作用 |
|---|---|
| `TODO_URL` | 看板地址，默认 `http://127.0.0.1:4404` |
| `TODO_PASSWORD` | 看板密码（可选） |
| `TODO_PASSWORD_FILE` | 密码文件路径（可选） |
| `~/.config/todo/password` | 没有上面两个变量时读取这里 |

从 Finder 启动时没有 shell 环境变量。如果看板启用了密码，把密码写进 `~/.config/todo/password`。

## 注意

- 应用是 ad-hoc 签名，只在本机使用；不经过 App Store，也不做公证。
- 桌面贴片是原生 `NSPanel`，不是 WidgetKit 画廊里的系统小组件；好处是刷新快、能展开详情、能筛选、能直接完成、能改尺寸。
- 菜单栏的「登录时启动」依赖 `SMAppService`。如果系统拒绝，应用会在菜单 tooltip 里显示原因，不会静默失败。

## 卸载

```sh
rm -rf ~/Applications/TodoDesk.app
```
