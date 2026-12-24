[CmdletBinding(DefaultParameterSetName='Install')]
param(
    [Parameter(ParameterSetName='Restore')][switch]$RestorePermissions,
    [Parameter(ParameterSetName='Check')][switch]$CheckOnly,
    [Parameter(ParameterSetName='Verify')][switch]$VerifyOnly,
    [Parameter(ParameterSetName='Install')][switch]$OpenExtension,
    [Parameter(ParameterSetName='Install')][switch]$InitializeApi,
    [Parameter(ParameterSetName='Api')][switch]$ConfigureApi,
    [Parameter(ParameterSetName='Install')][switch]$RepairRuntime
)
Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'
if ($PSVersionTable.PSVersion.Major -eq 5) { $env:PSModulePath = "$PSHOME\Modules;$env:PSModulePath" }
[Console]::OutputEncoding = [Text.UTF8Encoding]::new($false)
$ProgressPreference = 'SilentlyContinue'
$root = Split-Path -Parent $PSScriptRoot
$base = Join-Path $env:LOCALAPPDATA 'CodexBrowserKit'
$skills = Join-Path $env:USERPROFILE '.agents\skills'
$names = @('agent-browser','browser-testing-with-devtools','playwright','playwright-pro','webapp-testing')
$extension = 'hehggadaopoacecdllhhajmbjkdcmajg'
$kitKey = $null
if ($env:CODEX_KIT_API_KEY) {
    $kitKey = ConvertTo-SecureString -String $env:CODEX_KIT_API_KEY -AsPlainText -Force
    Remove-Item Env:CODEX_KIT_API_KEY
}
$script:backedUp = $false
$canInstall = !$CheckOnly -and !$VerifyOnly -and !$RestorePermissions

function Find-App([string]$Name) {
    $app = Get-Command $Name -CommandType Application -ErrorAction SilentlyContinue | Select-Object -First 1
    if ($app) { return $app.Path }
}
function Find-Chrome {
    foreach ($dir in @($env:ProgramFiles, [Environment]::GetEnvironmentVariable('ProgramFiles(x86)'), $env:LOCALAPPDATA)) {
        if (!$dir) { continue }
        $path = Join-Path $dir 'Google\Chrome\Application\chrome.exe'
        if (Test-Path -LiteralPath $path -PathType Leaf) { return $path }
    }
}
function Install-Prerequisite([string]$Id) {
    if (!$canInstall -or !(Find-App 'winget.exe')) { throw "缺少 $Id，请先通过 winget 安装。" }
    & winget.exe install --source winget --id $Id --exact --silent --accept-package-agreements --accept-source-agreements --disable-interactivity
    if ($LASTEXITCODE -ne 0) { throw "winget 安装 $Id 失败，退出码 $LASTEXITCODE" }
    Update-ProcessPath
}
function Update-ProcessPath {
    $env:Path += ';' + [Environment]::GetEnvironmentVariable('Path','Machine') + ';' + [Environment]::GetEnvironmentVariable('Path','User')
}
function Get-Cli {
    $exe = Find-App 'codex'
    if ($exe) {
        $v = & $exe --version
        if ($LASTEXITCODE -ne 0 -or @(@($v) -cmatch '^codex-cli \d+\.\d+\.\d+[\w.-]*$').Count -ne 1) {
            throw 'PATH 中的 codex 未通过版本验证，请检查 where.exe codex。'
        }
        Write-Host "CLI $v"
        return $exe
    }
}
function Get-Desktop {
    Get-AppxPackage -Name OpenAI.Codex | Where-Object { $_.Status -eq 'Ok' -and $_.PackageFamilyName -eq 'OpenAI.Codex_2p2nqsd0c76g0' } | Select-Object -First 1
}
function Test-Node {
    if (!(Find-App 'node.exe') -or !(Find-App 'npm.cmd')) { return $false }
    & node.exe -e "const [a,b]=process.versions.node.split('.').map(Number);process.exit(a>22||(a===22&&b>=12)?0:1)"
    return ($LASTEXITCODE -eq 0)
}
function Get-Servers {
    $raw = & $cli mcp list --json
    if ($LASTEXITCODE -ne 0) { throw '无法读取 Codex MCP 列表，未写入配置。' }
    $json = ($raw -join [Environment]::NewLine).Trim()
    if (!$json.StartsWith('[')) { throw 'Codex MCP 列表格式异常。' }
    foreach ($item in (ConvertFrom-Json -InputObject $json)) { $item }
}
function Test-MatchServer($Server, [string[]]$Arguments) {
    if (!$Server.enabled -or $Server.transport.type -ne 'stdio' -or $Server.transport.command -ne $node) { return $false }
    $actual = @($Server.transport.args)
    if ($actual.Count -ne $Arguments.Count) { return $false }
    for ($i=0; $i -lt $actual.Count; $i++) {
        if ($actual[$i] -cne $Arguments[$i]) { return $false }
    }
    return $true
}
function Register-Server([string]$Name, [string[]]$Arguments) {
    $servers = @(Get-Servers)
    foreach ($id in @($Name, "$Name-kit")) {
        $found = $servers | Where-Object name -eq $id
        if ($found) {
            if (Test-MatchServer $found $Arguments) { Write-Host "PASS MCP $id"; return }
            Write-Host "保留已有 $id 设置。"
            if ($Name -eq 'playwright') { return }
            continue
        }
        if (!$canInstall) { throw "未找到安装包配置的 $id。" }
        $configDir = if ($env:CODEX_HOME) { $env:CODEX_HOME } else { Join-Path $env:USERPROFILE '.codex' }
        $config = Join-Path $configDir 'config.toml'
        if (!$script:backedUp -and (Test-Path -LiteralPath $config -PathType Leaf)) {
            $backup = "$config.before-mcp-$([guid]::NewGuid().ToString('N')).bak"
            [IO.File]::Copy($config, $backup)
            Write-Host "MCP 配置备份 $backup"
            $script:backedUp = $true
        }
        & $cli mcp add $id --env CHROME_DEVTOOLS_MCP_NO_UPDATE_CHECKS=1 -- $node @Arguments
        if ($LASTEXITCODE -ne 0) { throw "注册 $id 失败。" }
        $saved = Get-Servers | Where-Object name -eq $id
        if (!$saved -or !(Test-MatchServer $saved $Arguments)) {
            throw "MCP $id 写入后回读不匹配，请检查 codex mcp get $id。"
        }
        Write-Host "PASS MCP $id"
        return
    }
    throw "两个 $Name 名称都被占用，未覆盖自定义设置。"
}
function Install-Skills {
    $self = Join-Path $skills 'codex-browser-setup'
    $missing = @($names | Where-Object { !(Test-Path -LiteralPath (Join-Path $skills $_)) })
    if ($canInstall -and ($missing.Count -gt 0 -or !(Test-Path -LiteralPath $self))) {
        [IO.Directory]::CreateDirectory($skills) | Out-Null
        $stage = Join-Path $skills ('.kit-' + [guid]::NewGuid().ToString('N'))
        [IO.Directory]::CreateDirectory($stage) | Out-Null
        try {
            Expand-Archive -LiteralPath (Join-Path $root 'assets\browser-skills.zip') -DestinationPath $stage
            foreach ($name in $missing) {
                [IO.Directory]::Move((Join-Path $stage $name), (Join-Path $skills $name))
            }
            if (!(Test-Path -LiteralPath $self)) {
                $temp = Join-Path $stage 'codex-browser-setup'
                foreach ($item in $paths) {
                    $dest = Join-Path $temp $item
                    [IO.Directory]::CreateDirectory((Split-Path -Parent $dest)) | Out-Null
                    [IO.File]::Copy((Join-Path $root $item),$dest)
                }
                [IO.Directory]::Move($temp, $self)
            }
        } finally {
            if ((Split-Path -Parent $stage) -eq $skills -and (Split-Path -Leaf $stage) -match '^\.kit-[a-f0-9]{32}$') {
                Remove-Item -LiteralPath $stage -Force -Recurse
            }
        }
    }
    foreach ($name in ($names + 'codex-browser-setup')) {
        $entry = Join-Path $skills "$name\SKILL.md"
        if (!(Test-Path -LiteralPath $entry -PathType Leaf) -or !(Select-String -LiteralPath $entry -Pattern "^name:\s*$name\s*$" -Quiet)) {
            throw "技能缺失或同名目录异常，已保留现场 $entry"
        }
        Write-Host "PASS skill $name"
    }
}

try {
    if (!(Test-Path -LiteralPath "$root\manifest.sha256")) {
        throw '请先解压完整安装包。源码构建使用 python scripts/build-browser-kit.py。'
    }
    $paths = @('manifest.sha256')
    foreach ($line in Get-Content -LiteralPath "$root\manifest.sha256") {
        if ($line -cnotmatch '^([0-9a-f]{64})  ([a-zA-Z0-9._/-]+)$' -or $Matches[2].Contains('..') -or $Matches[2].StartsWith('/')) { throw '校验清单格式异常。' }
        $path = $Matches[2]
        $hash = $Matches[1]
        if ((Get-FileHash -Algorithm SHA256 -LiteralPath (Join-Path $root $path)).Hash -ne $hash) { throw "文件校验失败 $path" }
        $paths += $path
    }
    . "$PSScriptRoot\network.ps1"
    . "$PSScriptRoot\provider.ps1"
    $cli = Get-Cli
    if (!$CheckOnly -and !(Test-Node)) {
        try { Install-NodeRuntime }
        catch {
            if (!$canInstall -or $ConfigureApi) { throw }
            Write-Warning '独立 Node.js 下载失败，尝试 winget。'
            Install-Prerequisite 'OpenJS.NodeJS.LTS'
            if (!(Test-Node)) { throw 'Node.js 运行环境不可用。' }
        }
    }
    if ($ConfigureApi) {
        if (!$cli) { throw '请先运行 Install.cmd。' }
        Initialize-Provider
        exit 0
    }
    if ($RestorePermissions) {
        if (!$cli -or !(Find-App 'node.exe')) { throw '恢复需要 node.exe 和 codex。' }
        & node.exe "$PSScriptRoot\permissions.mjs" $cli restore
        exit $LASTEXITCODE
    }
    Write-Host '本包默认开启 Codex 完全访问，可联网、访问工作区外文件、无需逐次确认执行命令。' -ForegroundColor Yellow
    $desktop = Get-Desktop
    $chrome = Find-Chrome
    $hasExtension = @(Get-ChildItem -LiteralPath "$env:LOCALAPPDATA\Google\Chrome\User Data" -Directory -ErrorAction SilentlyContinue |
        Where-Object { $_.Name -match '^(Default|Profile \d+)$' -and (Test-Path -LiteralPath (Join-Path $_.FullName "Extensions\$extension")) }).Count -gt 0
    Write-Host "ChatGPT Desktop=$([bool]$desktop)  Node/npm=$(Test-Node)  Chrome=$chrome  ChatGPT 扩展文件=$hasExtension"
    if ($CheckOnly) {
        Write-Host '仅预检。安装时将补齐缺失项，配置 Chrome DevTools MCP、Playwright 和浏览器技能。'
        exit 0
    }
    if (!$cli -and $canInstall) {
        try { Install-ManagedCli }
        catch {
            Write-Warning '锁定的 CLI 未安装成功，回退到 OpenAI 官方安装器。'
            & "$env:SystemRoot\System32\WindowsPowerShell\v1.0\powershell.exe" -NoProfile -ExecutionPolicy Bypass -File "$PSScriptRoot\install-codex.ps1" -NoPause -NonInteractive
            if ($LASTEXITCODE) { throw 'CLI 安装失败。' }
            Update-ProcessPath
        }
        $cli = Get-Cli
    }
    if (!$cli) { throw '缺少 Codex CLI。' }
    if (!$chrome) { Install-Prerequisite 'Google.Chrome'; $chrome = Find-Chrome }
    if (!$chrome) { throw '未找到 Google Chrome 稳定版。' }
    $node = Find-App 'node.exe'
    $lock = (Get-FileHash -LiteralPath "$PSScriptRoot\package-lock.json").Hash
    $runtime = Join-Path $base ("runtime-" + $lock.Substring(0,12))
    $modules = Join-Path $runtime 'node_modules'
    $dev = Join-Path $modules 'chrome-devtools-mcp\out\Default\gen\src\bin\chrome-devtools-mcp.js'
    $pw = Join-Path $modules '@playwright\mcp\cli.js'
    $agent = Join-Path $modules 'agent-browser\bin\agent-browser.js'
    $required = @('chrome-devtools-mcp\out\Default\gen\src\bin\chrome-devtools-mcp.js','@playwright\mcp\cli.js','agent-browser\bin\agent-browser.js')
    if ((& $node -p 'process.arch') -eq 'x64') { $required += '@agent-browser\cli-win32-x64-msvc\package.json' }
    $missingRuntime = @($required | Where-Object { !(Test-Path -LiteralPath "$modules\$_") }).Count -gt 0
    if ($canInstall -and ($RepairRuntime -or $missingRuntime -or !(Test-Path -LiteralPath "$runtime\ready"))) {
        Install-LockedPackages $PSScriptRoot $runtime $required
    }
    $devArgs = @($dev,'--executablePath',$chrome,'--no-usage-statistics','--no-performance-crux','--redactNetworkHeaders')
    $pwArgs = @($pw,'--executable-path',$chrome,'--isolated')
    & $node "$PSScriptRoot\verify.mjs" devtools @devArgs --headless --isolated
    if ($LASTEXITCODE -ne 0) { throw 'Chrome DevTools MCP 必选项未通过真实点击验证。' }
    & $node "$PSScriptRoot\verify.mjs" playwright @pwArgs --headless
    if ($LASTEXITCODE -ne 0) { throw 'Playwright MCP 自检失败。' }
    if ((& $node -p 'process.arch') -eq 'x64') {
        & $node $agent --version
        if ($LASTEXITCODE -ne 0) { throw 'agent-browser CLI 自检失败。' }
        Write-Host "agent-browser CLI 位于 $modules\.bin\agent-browser.cmd"
    } else {
        Write-Warning '当前架构无配套 agent-browser 原生 CLI，仅安装该技能，使用 DevTools MCP 执行浏览器任务。'
    }
    if ($canInstall -and !(Test-Path -LiteralPath "$runtime\ready")) { [IO.File]::WriteAllText("$runtime\ready",$lock) }
    Install-Skills
    Register-Server 'chrome-devtools' ($devArgs + @('--userDataDir',(Join-Path $base 'ChromeProfile')))
    Register-Server 'playwright' $pwArgs
    $mode = if ($VerifyOnly) { 'verify' } else { 'install' }
    & $node "$PSScriptRoot\permissions.mjs" $cli $mode
    if ($LASTEXITCODE -ne 0) { throw 'Codex 完全访问未通过验收，请检查版本或管理员策略。' }
    $apiError = $null
    if ($canInstall -and ($InitializeApi -or $kitKey -or $env:CODEX_KIT_BASE_URL -or $env:CODEX_KIT_MODEL)) {
        try { Initialize-Provider } catch { $apiError = $_.Exception.Message; Write-Warning $apiError }
    }
    if (!$desktop -and $canInstall) {
        & "$env:SystemRoot\System32\WindowsPowerShell\v1.0\powershell.exe" -NoProfile -ExecutionPolicy Bypass -File "$PSScriptRoot\install-codex.ps1" -NoPause -NonInteractive -DesktopOnly
        $desktop = Get-Desktop
    }
    if ($desktop) { Write-Host "PASS ChatGPT $($desktop.Version)" }
    if (!$hasExtension) {
        Write-Host '日常 Chrome 另需确认安装 ChatGPT 扩展，桌面版中选择 设置 > Computer Use > Chrome。'
        if ($OpenExtension) {
            Start-Process -FilePath $chrome -ArgumentList "https://chromewebstore.google.com/detail/chatgpt/$extension"
        }
    } else {
        Write-Host '检测到 ChatGPT 扩展文件。请在桌面应用 Computer Use 中查看当前浏览器授权状态。'
    }
    if (!$desktop) { throw 'CLI 与浏览器已通过，但 ChatGPT 桌面版未就绪。重新运行可补装。' }
    if ($apiError) { throw $apiError }
    Write-Host 'PASS 重启 Codex 后使用 Chrome DevTools MCP，将自动开启专用 Chrome 调试窗口。' -ForegroundColor Green
} catch {
    Write-Host "FAIL $($_.Exception.Message)" -ForegroundColor Red
    exit 1
}
