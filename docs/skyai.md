# 天空 AI 接入 Codex · Windows 客户指南

首次安装只需准备一把天空 AI 密钥。请勿把密钥发到群里、聊天窗口、工单或截图里。

## 1. 注册并创建密钥

1. 打开 [天空 AI 首页](https://api.skyai.icu/home)，选择 [免费注册](https://api.skyai.icu/register)，按提示验证邮箱。已有账户直接登录。
2. 在 [模型广场](https://api.skyai.icu/ai-models?model=gpt-6.2-sol) 确认 `gpt-6.2-sol` 可用的分组和计费方式。按量使用和月卡有不同的额度与分组，请核对账户可用额度。
3. 进入 [API 密钥](https://api.skyai.icu/keys)，点「创建密钥」。建议命名为 Codex，选择能使用该模型的对应分组，设置合适的额度和有效期。点击「复制」获取完整密钥，别复制省略号版本。可参考 [官方接入指南](https://api.skyai.icu/guide/#key)。

## 2. 第一次安装

下载 [Windows 自适应安装包](https://github.com/seaworld008/codex-one-click-installer/releases/latest/download/Codex-Browser-Windows.zip)，完整解压，双击 **Install.cmd**。新用户按提示粘贴密钥后回车，屏幕不会显示明文。看到 PASS 后，重新打开终端运行 `codex`。不需要手工编辑 TOML。

**整合包默认开启 Codex 完全访问**，可联网、访问工作区外文件及免逐次审批运行命令。请在可信设备和项目中使用。天空 AI 是第三方模型服务，模型请求会发送给天空 AI 及其上游。请先确认你有权提交相关数据。ChatGPT 桌面版与浏览器扩展按各自提示登录授权，天空 AI 密钥用于 Codex 模型请求。

## 3. 已装好，只想更换密钥

在 PowerShell 中复制执行这一行。注册和换密钥都不用把密钥写进命令。

```powershell
& "$HOME\.agents\skills\codex-browser-setup\Configure-API.cmd"
```

也可以在解压目录直接双击 **Configure-API.cmd**。输入新密钥，回车，看到 `PASS Responses API configuration saved` 后重启 Codex，打开新会话。安装时已有登录或其他服务会保留，需要主动切换时用上面的命令。

程序先检查模型目录和 Responses 路由，再备份当前用户的 `config.toml`，更新模型、审查模型、服务地址和相关功能。密钥由 Windows 当前用户加密保存，配置文件只保存取用方式。旧配置备份可能含历史私密信息，请妥善保管。更换成功后按需在控制台停用旧密钥。

## 4. 验证

发一句「只回复 OK」，收到回复后到 [使用记录](https://api.skyai.icu/usage) 核对调用。这一步可能产生费用。401 或 403 请检查密钥与分组，404 或 405 请检查接口，429 请稍后重试或检查额度。密钥失效可重新运行换密钥命令。
