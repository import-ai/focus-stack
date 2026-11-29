# FocusStack

给 ADHD 用的 macOS 桌面悬浮组件：外置工作记忆 + 打断栈。没有菜单栏图标。

## 用法

| 快捷键 | 作用 |
|---|---|
| `⌥Space` | 快速记录一行，进收件箱 |
| `⌥⇧Space` | 插队：当前任务暂停压栈（顺手写一句"做到哪了"），新事情变成"现在" |
| `⌥⇧↩` | 完成当前任务，自动回到上一件，并弹出当时的笔记 |

- 悬浮小条置顶在所有窗口之上（全屏应用里不显示），只显示"现在"这一件、已用时间，`⏸N` 表示还有 N 件被打断的事；✓ 直接完成。
- 点小条展开/收起：查看栈、今天的任务（建议 ≤5 件）、整理收件箱（按 1/2/3/4 分到 今天/以后/已做完/删掉）、设置与退出。
- 拖动小条移动位置，会记住；放在屏幕右半边时向左展开。
- 提示（回到哪件事、温和提醒）显示在小条下方：20 分钟没在做事、或同一件做了 45 分钟各提醒一次。

## 构建

只需要 Command Line Tools：

```bash
./scripts/build-app.sh            # 生成 build/FocusStack.app
./scripts/build-app.sh --install  # 同时安装到 ~/Applications
./scripts/check.sh                # 核心逻辑自检
```

数据在 `~/Library/Application Support/FocusStack/state.json`。
