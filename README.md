# FocusStack

给 ADHD 用的 macOS 菜单栏应用：外置工作记忆 + 打断栈。

## 用法

| 快捷键 | 作用 |
|---|---|
| `⌥Space` | 快速记录一行，进收件箱 |
| `⌥⇧Space` | 插队：当前任务暂停压栈（顺手写一句"做到哪了"），新事情变成"现在" |
| `⌥⇧↩` | 完成当前任务，自动回到上一件，并弹出当时的笔记 |

- 菜单栏只显示"现在"这一件和已用时间，`⏸N` 表示还有 N 件被打断的事。
- 点菜单栏：查看栈、今天的任务（建议 ≤5 件）、整理收件箱（按 1/2/3/4 分到 今天/以后/已做完/删掉）。
- 温和提醒：20 分钟没在做事、或同一件做了 45 分钟，会在右上角提示一次。

## 构建

只需要 Command Line Tools：

```bash
./scripts/build-app.sh            # 生成 build/FocusStack.app
./scripts/build-app.sh --install  # 同时安装到 ~/Applications
./scripts/check.sh                # 核心逻辑自检
```

数据在 `~/Library/Application Support/FocusStack/state.json`。
