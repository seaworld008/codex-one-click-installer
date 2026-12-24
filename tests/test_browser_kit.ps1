# Windows integration test. Run in a fresh Windows PowerShell process after building the ZIP.
Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'
$repo = Split-Path -Parent $PSScriptRoot
$zip = Join-Path $repo 'dist\Codex-Browser-Windows.zip'
if (!(Get-AppxPackage -Name OpenAI.Codex | Where-Object Status -eq 'Ok') -or
    !(Test-Path "$env:ProgramFiles\Google\Chrome\Application\chrome.exe")) {
    throw 'Install the ChatGPT desktop app and Chrome before this test.'
}
Get-Command codex,node.exe,npm.cmd -CommandType Application -ErrorAction Stop | Out-Null
& node.exe -e "if (parseInt(process.versions.node)<24) process.exit(1)"
if ($LASTEXITCODE) { throw 'Test host needs Node 24+.' }
$test = Join-Path $repo ('dist\kit test ' + [guid]::NewGuid().ToString('N'))
Expand-Archive -LiteralPath $zip -DestinationPath $test
$env:USERPROFILE = $test
$env:CODEX_HOME = Join-Path $test '.codex'
$env:LOCALAPPDATA = Join-Path $test 'Local'
[IO.Directory]::CreateDirectory($env:CODEX_HOME) | Out-Null
[IO.File]::WriteAllText("$test\.kit-test",'isolated')
$setup = Join-Path $test 'codex-browser-setup\scripts\setup.ps1'
$config = Join-Path $env:CODEX_HOME 'config.toml'
function Invoke-KitTest {
    & powershell.exe -NoProfile -ExecutionPolicy Bypass -File $setup @args
    if ($LASTEXITCODE) { throw "Kit test failed $args" }
}
Invoke-KitTest -CheckOnly
if (Test-Path $config) { throw 'Preflight wrote config.' }
Invoke-KitTest
$hash = (Get-FileHash $config).Hash
Invoke-KitTest
Invoke-KitTest -VerifyOnly
if ((Get-FileHash $config).Hash -ne $hash) { throw 'Repeated install changed config.' }
& node.exe "$PSScriptRoot\test_browser_kit.mjs"
if ($LASTEXITCODE) { throw 'Codex browser integration failed.' }
& node.exe "$PSScriptRoot\test_provider.mjs" $setup
if ($LASTEXITCODE) { throw 'API integration failed.' }
Invoke-KitTest -RestorePermissions
if (Select-String -LiteralPath $config -Pattern '^(approval_policy|default_permissions|sandbox_mode)\s*=') {
    throw 'Prior permissions were not restored.'
}
if (!(Select-String -LiteralPath $config -SimpleMatch '[mcp_servers.chrome-devtools]')) {
    throw 'Restore removed MCP.'
}
Add-Content -LiteralPath "$test\codex-browser-setup\scripts\verify.mjs" -Value '// changed'
& powershell.exe -NoProfile -ExecutionPolicy Bypass -File $setup -CheckOnly
if (!$LASTEXITCODE) { throw 'Modified payload accepted.' }
Write-Host "PASS kit installation, no-op repeat, verification, Codex thread, rollback and tamper detection. Test data: $test"
