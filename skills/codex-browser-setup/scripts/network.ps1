# Windows PowerShell 5.1. Probe in parallel, but fetch each package from one source at a time.
function Get-SourceOrder([string[]]$Sources, [string]$Probe) {
    Add-Type -AssemblyName System.Net.Http
    $client = New-Object Net.Http.HttpClient
    $client.Timeout = [TimeSpan]::FromSeconds(4)
    $pending = [ordered]@{}
    $failed = @()
    try {
        foreach ($source in $Sources) {
            $req = New-Object Net.Http.HttpRequestMessage ([Net.Http.HttpMethod]::Head), ($source+$Probe)
            $pending[$source] = $client.SendAsync($req)
        }
        $clock = [Diagnostics.Stopwatch]::StartNew()
        while ($pending.Count -and $clock.ElapsedMilliseconds -lt 4300) {
            foreach ($source in @($pending.Keys)) {
                $task = $pending[$source]
                if (!$task.IsCompleted) { continue }
                $pending.Remove($source)
                if ($task.Status -eq 'RanToCompletion' -and $task.Result.IsSuccessStatusCode) {
                    Write-Host "可用 $source $($clock.ElapsedMilliseconds) ms"
                    $source
                } else { $failed += $source }
            }
            if ($pending.Count) { Start-Sleep -Milliseconds 25 }
        }
        # Some proxies reject HEAD but serve GET. Keep them for last.
        $failed
        @($pending.Keys)
    } finally { $client.Dispose() }
}

function Invoke-SourceFallback([string[]]$Sources, [scriptblock]$Attempt) {
    foreach ($source in $Sources) {
        Write-Host "尝试 $source"
        if (& $Attempt $source) { return }
        Write-Warning "该源下载或校验未通过 $source"
    }
    throw '所有下载源均未通过，请检查网络、代理或证书后重试。'
}

function Install-NodeRuntime {
    $arch = if ($env:PROCESSOR_ARCHITECTURE -eq 'ARM64' -or $env:PROCESSOR_ARCHITEW6432 -eq 'ARM64') { 'arm64' } else { 'x64' }
    $hashes = @{
        arm64 = 'e182bd1026a6811c5ef22d8380dcc0bbb78006f752ee911f830f9b418e0da22f'
        x64 = '97cde0e6f2bfc44422cdb37ea507ca06f257b8bd70852ee532d44684e46561fc'
    }
    $name = "node-v24.24.0-win-$arch"
    $folder = Join-Path $base $name
    if (!(Test-Path -LiteralPath "$folder\node.exe")) {
        if (!$canInstall) { throw '缺少 Node.js 环境。' }
        $file = "v24.24.0/$name.zip"
        $sources = @(Get-SourceOrder @('https://nodejs.org/dist/','https://npmmirror.com/mirrors/node/','https://repo.huaweicloud.com/nodejs/') $file)
        $tmp = Join-Path $base ([guid]::NewGuid().ToString('N') + '.zip')
        [IO.Directory]::CreateDirectory($base) | Out-Null
        try {
            Invoke-SourceFallback $sources {
                param($uri)
                & "$env:SystemRoot\System32\curl.exe" -fsSL --proto '=https' --connect-timeout 8 --max-time 150 --max-filesize 100000000 -o $tmp ($uri+$file)
                return ($LASTEXITCODE -eq 0 -and (Get-FileHash -LiteralPath $tmp).Hash -eq $hashes[$arch])
            }
            Add-Type -AssemblyName System.IO.Compression.FileSystem
            [IO.Compression.ZipFile]::ExtractToDirectory($tmp, $base)
        } finally { if (Test-Path -LiteralPath $tmp) { Remove-Item -LiteralPath $tmp -Force } }
    }
    $env:Path = "$folder;$env:Path"
    if (!(Test-Node)) { throw '独立 Node.js 运行环境未通过验收。' }
}

function Install-LockedPackages([string]$SourceDir, [string]$Target, [string[]]$Required) {
    $servers = @('https://registry.npmjs.org/','https://registry.npmmirror.com/','https://repo.huaweicloud.com/repository/npm/','https://mirrors.cloud.tencent.com/npm/')
    $probe = if ($SourceDir.EndsWith('\cli')) { '@openai/codex/-/codex-0.180.0.tgz' } else { 'chrome-devtools-mcp/-/chrome-devtools-mcp-1.17.0.tgz' }
    $order = @(Get-SourceOrder $servers $probe)
    $stage = Join-Path $base ('.tmp-' + [guid]::NewGuid().ToString('N').Substring(0,12))
    [IO.Directory]::CreateDirectory($stage) | Out-Null
    foreach ($f in @('package.json','package-lock.json')) { [IO.File]::Copy("$SourceDir\$f","$stage\$f") }
    try {
        Invoke-SourceFallback $order {
            param($registry)
            & npm.cmd ci --prefix "$stage" --registry=$registry --replace-registry-host=npmjs --prefer-offline --ignore-scripts --include=optional --no-fund --no-audit --fetch-retries=0 --fetch-timeout=90000 --no-update-notifier | Out-Host
            if ($LASTEXITCODE) { return $false }
            # npm may exit successfully when an optional platform binary failed.
            foreach ($f in $Required) {
                if (!(Test-Path -LiteralPath "$stage\node_modules\$f" -PathType Leaf)) { return $false }
            }
            return $true
        }
        $old = "$Target.previous-$([guid]::NewGuid().ToString('N'))"
        if (Test-Path -LiteralPath $Target) { [IO.Directory]::Move($Target,$old) }
        try { [IO.Directory]::Move($stage,$Target) }
        catch {
            if (Test-Path -LiteralPath $old) { [IO.Directory]::Move($old,$Target) }
            throw
        }
    } finally {
        if ((Test-Path -LiteralPath $stage) -and (Split-Path $stage -Parent) -eq $base -and $stage -match '\.tmp-[a-f0-9]{12}$') {
            Remove-Item -LiteralPath $stage -Force -Recurse
        }
    }
}

function Install-ManagedCli {
    $arch = & node.exe -p 'process.arch'
    $triple = if ($arch -eq 'arm64') { 'aarch64' } else { 'x86_64' }
    $relative = "@openai\codex-win32-$arch\vendor\$triple-pc-windows-msvc\bin\codex.exe"
    $target = Join-Path $base "cli-0.180.0-$arch"
    $exe = "$target\node_modules\$relative"
    if (!(Test-Path -LiteralPath $exe)) {
        Install-LockedPackages "$PSScriptRoot\cli" $target @($relative, '@openai\codex\bin\codex.js')
    }
    $version = & $exe --version
    if ($LASTEXITCODE -or $version -ne 'codex-cli 0.180.0') { throw 'Codex CLI 版本验收失败。' }
    $bin = Split-Path -Parent $exe
    $env:Path = "$bin;$env:Path"
    $userPath = [Environment]::GetEnvironmentVariable('Path','User')
    if ($bin -notin ($userPath -split ';')) {
        [Environment]::SetEnvironmentVariable('Path',("$userPath;$bin").Trim(';'),'User')
    }
}
