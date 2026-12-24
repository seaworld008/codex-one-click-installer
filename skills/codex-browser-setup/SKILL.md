---
name: codex-browser-setup
description: 在 Windows 安装、修复或验收 Codex CLI、新版 ChatGPT 桌面版、Chrome DevTools MCP、Playwright 和浏览器技能。适用于新机初始化、自动调试配置、无法连接 Chrome 的诊断。
---

# Windows 浏览器自动化安装

在本技能目录用 Windows PowerShell 5.1 运行。若缺 manifest.sha256，当前是源码，按仓库 docs/browser-kit.md 构建并解压后再运行。

- 仅查询环境时执行 `powershell.exe -NoProfile -ExecutionPolicy Bypass -File .\scripts\setup.ps1 -CheckOnly`。
- 用户请求安装时执行 `powershell.exe -NoProfile -ExecutionPolicy Bypass -File .\scripts\setup.ps1 -OpenExtension`。默认设置当前用户 Codex 完全访问，允许联网、工作区外读写和免逐次审批。用户只要求检查时不要执行安装。会联网补齐组件、注册 MCP 并安装缺失技能。保留已有登录、同名技能和自定义 MCP。
- 新装需初始化天空 AI 时加 `-InitializeApi`，已有登录默认保留。明确要求切换服务或更换密钥时让用户在本机运行 Configure-API.cmd，按 SkyAI.md 操作。不要在聊天中索取密钥。
- 用户要求恢复安装前权限时运行 Restore.cmd，仅恢复权限字段，保留浏览器工具。
- 仅验收时使用 `-VerifyOnly`，不带其他开关。它会启动临时无头浏览器并点击本地按钮。依赖损坏且用户要求修复时用 `-RepairRuntime` 重装本包锁定的 npm 依赖。
- 如果明确要求用日常 Chrome，请用户在 ChatGPT 设置的 Computer Use 中确认浏览器授权和扩展权限。勿替用户同意、迁移 Cookie 或修改日常 Chrome 调试策略。

以退出码及 PASS 行为准。区分已安装、MCP 实测和用户账号授权。新会话优先选本包的 chrome-devtools-kit（如存在），否则选 chrome-devtools。调用 new_page 后按工具 schema 将返回的 pageId 传给 take_snapshot 和 click。调试窗口保留独立登录，首次登录由用户完成。

agent-browser 的 Windows x64 命令路径见自检输出。需要调用时使用完整路径，或仅在当前进程把其 .bin 目录加入 PATH。Playwright 已有配置如被禁用，尊重该设置。
