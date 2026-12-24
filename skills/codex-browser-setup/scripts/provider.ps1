function Test-ResponsesEndpoint([string]$Api, [string]$Model, [Security.SecureString]$Secret) {
    Add-Type -AssemblyName System.Net.Http
    $handler = New-Object Net.Http.HttpClientHandler
    $handler.AllowAutoRedirect = $false
    $client = New-Object Net.Http.HttpClient $handler
    $client.Timeout = [TimeSpan]::FromSeconds(10)
    $client.MaxResponseContentBufferSize = 4194304
    $ptr = [Runtime.InteropServices.Marshal]::SecureStringToBSTR($Secret)
    try {
        $client.DefaultRequestHeaders.Authorization = New-Object Net.Http.Headers.AuthenticationHeaderValue 'Bearer', ([Runtime.InteropServices.Marshal]::PtrToStringBSTR($ptr))
        $client.DefaultRequestHeaders.Add('x-openai-actor-authorization','local-image-extension')
        try {
            $list = $client.GetAsync("$Api/models").GetAwaiter().GetResult()
            if ($list.IsSuccessStatusCode) {
                $catalog = $list.Content.ReadAsStringAsync().GetAwaiter().GetResult() | ConvertFrom-Json
                if ($catalog.PSObject.Properties['data'] -and @($catalog.data | Where-Object { $_.id -ceq $Model }).Count) {
                    Write-Host "PASS 模型列表包含 $Model"
                } else { Write-Warning '目录未确认该模型，请确认服务端权限。' }
            } else { Write-Warning "模型列表 HTTP $([int]$list.StatusCode)" }
        } catch { Write-Warning '模型目录查询未完成。' }
        # Intentionally omit model and input. Never send a real generation request on install.
        $body = New-Object Net.Http.StringContent '{}', ([Text.Encoding]::UTF8), 'application/json'
        $response = $client.PostAsync("$Api/responses",$body).GetAwaiter().GetResult()
        $code = [int]$response.StatusCode
        if ($code -in 401,403) { return '密钥或服务访问权限被拒绝。' }
        if ($code -in 404,405,501) { return '未找到 Responses API，不能使用仅支持 Chat Completions 的地址。' }
        if ($code -in 400,422 -and $response.Content.Headers.ContentType.MediaType -match 'json') {
            Write-Host "Responses 路由已响应 (HTTP $code)，未发起真实生成。"
            return 'ok'
        }
        return "Responses HTTP $code，无法确认兼容性。"
    } catch { return 'Responses 检测未完成，请检查证书、网络和密钥格式。' }
    finally {
        [Runtime.InteropServices.Marshal]::ZeroFreeBSTR($ptr)
        $client.Dispose()
    }
}

function Initialize-Provider {
    $homeDir = if ($env:CODEX_HOME) { $env:CODEX_HOME } else { Join-Path $env:USERPROFILE '.codex' }
    if (!$ConfigureApi) {
        if (Test-Path -LiteralPath "$homeDir\auth.json") { Write-Host '保留已有登录。切换天空 AI 请运行 Configure-API.cmd。'; return }
        & node.exe "$PSScriptRoot\permissions.mjs" $cli check-provider
        if ($LASTEXITCODE -eq 0) { Write-Host '保留已有模型服务。切换天空 AI 请运行 Configure-API.cmd。'; return }
        if ($LASTEXITCODE -ne 3) { throw '无法确认已有服务配置。' }
    }
    $url = 'https://api.skyai.icu/v1'
    $model = 'gpt-6.2-sol'
    if ($env:CODEX_KIT_BASE_URL) { $url = $env:CODEX_KIT_BASE_URL }
    if ($env:CODEX_KIT_MODEL) { $model = $env:CODEX_KIT_MODEL }
    $uri = $null
    if (![uri]::TryCreate($url, [UriKind]::Absolute, [ref]$uri) -or !$uri.Host -or $uri.UserInfo -or $uri.Query -or $uri.Fragment -or
        ($uri.Scheme -ne 'https' -and !($uri.Scheme -eq 'http' -and $uri.Host -in '127.0.0.1','localhost')) -or $uri.AbsolutePath -match '/chat/completions/?$') {
        throw '请输入无凭据的 HTTPS Responses API 基址。仅回环测试可用 HTTP。'
    }
    $api = $uri.AbsoluteUri.TrimEnd('/') -replace '/responses$',''
    if ($model -notmatch '^[A-Za-z0-9_][A-Za-z0-9_./:@+-]{0,199}$') { throw '模型 ID 为空或含不支持的字符。' }
    Write-Host "模型 $model。密钥和模型请求将发送至 $api。"
    if (!$kitKey -and $api -eq 'https://api.skyai.icu/v1') { Write-Host '注册 https://api.skyai.icu/register  创建并复制密钥 https://api.skyai.icu/keys' }
    if (!$kitKey) { $kitKey = Read-Host '请输入该服务的 API Key（隐藏输入，留空稍后配置）' -AsSecureString }
    if (!$kitKey -or !$kitKey.Length) { throw '未配置密钥，稍后运行 Configure-API.cmd。' }
    $status = Test-ResponsesEndpoint $api $model $kitKey
    if ($status -ne 'ok') { throw "$status 未更改原有服务，请用 Configure-API.cmd 重试。" }
    $folder = Join-Path $homeDir ("browser-kit-api\" + [guid]::NewGuid().ToString('N'))
    [IO.Directory]::CreateDirectory($folder) | Out-Null
    [IO.File]::Copy("$PSScriptRoot\token.ps1","$folder\token.ps1")
    [IO.File]::WriteAllText("$folder\key.dpapi", (ConvertFrom-SecureString $kitKey))
    $kitKey.Dispose()
    $env:KIT_PROVIDER_DIR = $folder
    $env:KIT_PROVIDER_URL = $api
    $env:KIT_PROVIDER_MODEL = $model
    try {
        & node.exe "$PSScriptRoot\permissions.mjs" $cli provider
        if ($LASTEXITCODE) { throw '写入第三方 API 配置失败，请检查 Codex 版本和管理员策略。' }
    } finally {
        Remove-Item Env:KIT_PROVIDER_DIR,Env:KIT_PROVIDER_MODEL,Env:KIT_PROVIDER_URL -ErrorAction SilentlyContinue
    }
}
