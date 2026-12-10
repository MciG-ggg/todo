# TodoDesk

看板的 macOS 原生客户端。**窗口是主入口**，菜单栏图标和桌面贴片只是快捷方式。

## 它做什么

- **主窗口**：左侧「看板 / 设置」两页。看板页按网页端的排版来：概览统计、Agent 区、分区标题在左、卡片在右，每张卡片是状态药丸 + 标题 + 元信息行。设置页放菜单栏数字口径、贴片层级、登录时启动和看板地址。
- **状态菜单**：点条目左边的药丸弹出状态菜单，和网页端一模一样：六个状态、当前项标「当前」，重复项顶上多一行「今天做完了 / 取消今天的打卡」，挂给 Agent、等别人、不做了会先问一句。做完的条目也能点回去改成「还没做」。
- **菜单栏图标**：显示 `checklist` 和未完成数（可切今天 / 全部）。左键打开主窗口，右键是快捷菜单（快速列表、设置、贴片、退出）。
- **桌面贴片**：常驻桌面的小窗，每 30 秒刷新；可拖动、可缩放，位置和尺寸都记住。贴片有两种层级：**桌面层**（默认，在所有应用窗口之下，前台是全屏应用时自动隐藏）和**悬浮层**（在应用窗口之上），在设置页或贴片底部的按钮里切换。
- 写入走网页同一套 API，署名是 `board`。改标题、备注、评论仍然走网页或 `todo` CLI。

不依赖浏览器，打开就是本机窗口。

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
