# Codex 浏览器自动化安装包 · Windows

**完全访问默认开启。** 安装后，当前用户的 Codex 可联网、读写工作区以外的文件，并且执行命令时不再逐次请求批准。此设置影响使用该用户配置的新会话。请只在可信电脑和可信项目中运行。Windows UAC、Chrome 扩展权限、账号登录和组织策略仍有效。

## 使用

1. 下载并校验 `Codex-Browser-Windows.zip`，完整解压到本地，在 `codex-browser-setup` 目录双击 **Install.cmd**。需要网络，建议 Windows 11 x64。缺少 Chrome 时需要 winget。请等待验收结束再关闭窗口。
2. 确认输出 `PASS Chrome DevTools MCP`、`PASS Codex full access` 和退出码 0。首次使用请按 [天空 AI 指南](https://github.com/seaworld008/codex-one-click-installer/blob/main/docs/skyai.md) 注册并粘贴密钥。更换密钥运行 Configure-API.cmd。完全退出并重新打开 Codex 或 ChatGPT 桌面版，在新会话中尝试下面的指令。

   > 使用 Chrome DevTools MCP 打开 https://example.com，读取网页标题和第一个链接，不要提交表单。

3. 如需操作日常 Chrome 的已登录标签页，打开 ChatGPT → 设置 → Computer Use → Chrome，按提示确认 [OpenAI 的 ChatGPT 扩展](https://chromewebstore.google.com/detail/chatgpt/hehggadaopoacecdllhhajmbjkdcmajg) 后在对话中选择 Chrome。未检测到扩展文件时，Install.cmd 会打开商店页面。文件存在不代表扩展已启用。详见 [OpenAI 浏览器授权](https://learn.chatgpt.com/docs/chrome-extension)。

**Verify.cmd** 检查现有环境、MCP 注册和权限，启动临时无头 Chrome，点击本地按钮并验证其文字变成 42。不会安装组件或改写权限。**Restore.cmd** 恢复安装前的 Codex 权限，保留新装工具。已是完全访问且从未由本包修改时，没有可回退的权限记录。

## 自动选源

探测 npm 官方、npmmirror、华为云和腾讯云。并行 HEAD 探测约 4 秒，优先尝试先响应的源，拒绝 HEAD 的源保留在末尾。npm 按锁文件 SHA512 校验并检查平台文件，使用本地缓存，单个网络请求超时 90 秒，失败换源。不会关闭 TLS 校验。Node.js 缺失时尝试 Node.js 官方、npmmirror 和华为云的 24.24.0 ZIP，固定官方 SHA256，失败尝试 winget。网络安装源与 API 服务端分开，镜像不会收到天空 AI 密钥。

## 安装内容

- 已有可用 CLI 和新版 ChatGPT 桌面版会保留。缺失时先通过 npm 锁文件部署 Codex CLI 0.180.0 到当前用户目录并追加用户 PATH，失败再调用 [OpenAI CLI 安装入口](https://learn.chatgpt.com/docs/codex/cli) 和 [新版 ChatGPT Windows 安装渠道](https://learn.chatgpt.com/docs/windows/windows-app)（Store 9PLM9XGG6VKS，签名 MSIX 兜底）。仅缺桌面版时使用 `-DesktopOnly`。
- [Chrome DevTools MCP](https://github.com/ChromeDevTools/chrome-devtools-mcp) 是必装的 Codex 工具。首次调用会自动启动专用 Chrome 调试窗口，不开放固定 9222 端口。登录保存在 `%LOCALAPPDATA%\CodexBrowserKit\ChromeProfile`。已有同名连接时新增 `chrome-devtools-kit`，用这个名字调用专用窗口。不要让两个会话同时占用同一专用目录。
- npm 锁文件固定 Chrome DevTools MCP 1.17.0、Playwright MCP 0.0.88 和 agent-browser 0.45.1，安装到 `%LOCALAPPDATA%\CodexBrowserKit`，不会改全局 npm 设置。已有 Playwright MCP 设置（包括禁用）会保留。agent-browser 的 Windows x64 命令路径见自检输出。Windows ARM64 使用 DevTools 或 Playwright，无配套 agent-browser 原生程序。
- 安装技能与 [浏览器技能仓库](https://github.com/seaworld008/Commonly-used-high-value-skills/tree/7fa68b67d82e9ae4fb3fcef22f9a70fa043a11f4/skills) 的 agent-browser、browser-testing-with-devtools、playwright、playwright-pro、webapp-testing 放入 `%USERPROFILE%\.agents\skills`。保留已有同名技能。附带示例中单独需要的 Python 和测试框架不在包内。
- 权限通过 Codex 自带配置接口写入当前用户的 config.toml。按 [权限文档](https://learn.chatgpt.com/docs/permissions) 使用 `approval_policy = "never"` 和 `sandbox_mode = "danger-full-access"`，同步启用工作区网络。已有权限配置档时沿用 `default_permissions = ":danger-full-access"`。不改管理员策略或 auth.json。配置备份与 browser-kit.permissions.json 位于 CODEX_HOME（默认 %USERPROFILE%\.codex），备份可能含私密信息，请勿转发。

## 排错与构建

解压目录内可执行 `powershell.exe -NoProfile -ExecutionPolicy Bypass -File .\scripts\setup.ps1 -CheckOnly` 仅预检，依赖损坏时换用 `-RepairRuntime` 重新安装依赖。Chrome 已打开但 MCP 无法启动时仅关闭专用窗口再重试。用 `codex mcp list` 查看实际注册名。若需要移除工具，用 `codex mcp remove <本包新增的名称>`，请保留安装前已有的连接。

维护者将两个仓库并排克隆，确保技能仓库包含 assets/source.txt 中的固定提交。在安装器仓库执行 `python scripts/build-browser-kit.py` 生成 dist 下的 ZIP 和 SHA256。也可通过 `--skills-repo` 指定技能仓库。此独立包与原跨平台基础安装入口分开维护。
