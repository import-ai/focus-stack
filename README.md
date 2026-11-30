# FocusStack

给 ADHD 用的 macOS 桌面待办悬浮窗。没有菜单栏图标，置顶在所有窗口之上（全屏应用里不显示）。

## 用法

| 操作 | 作用 |
|---|---|
| `⌥Space` | 快速添加一条待办 |
| `⌥⇧Space` | 添加并 Pin |
| 点 ○ | 完成（1.5 秒内再点一次可撤销） |
| 点 📌 | Pin / 取消 Pin。Pin 的待办永远显示，其余的可折叠 |
| 双击标题 | 重命名 |
| 右键 | Pin / 重命名 / 删除 |
| 拖动标题栏「待办」 | 移动位置（会记住；放在屏幕右半边时向左对齐） |
| ⚙ | 登录时自动启动、打开数据文件夹、退出 |

## 构建

只需要 Command Line Tools：

```bash
./scripts/build-app.sh            # 生成 build/FocusStack.app
./scripts/build-app.sh --install  # 同时安装到 ~/Applications
./scripts/check.sh                # 数据逻辑自检
```

数据在 `~/Library/Application Support/FocusStack/state.json`。

## 发布

CI（`.github/workflows/build.yml`）在 PR / main 上构建 Universal 的未签名 dmg 作为 artifact；
推 `v*` tag（须与 `Resources/Info.plist` 的 `CFBundleShortVersionString` 一致）时用组织的
Developer ID 签名、公证、staple，并发布到 GitHub Release：

```bash
git tag v0.1.0 && git push origin v0.1.0
```

调试用环境变量：`FOCUSSTACK_DATA_DIR`（换数据目录）、`FOCUSSTACK_EXPANDED=1`（启动即展开）、
`FOCUSSTACK_SNAPSHOT_DIR`（把折叠/展开两种状态截图到该目录后退出）。

## License

[Apache-2.0](LICENSE)
