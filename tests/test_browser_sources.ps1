# Offline, no credentials and no installation. Simulate optional platform binary loss too.
Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'
$dir = Join-Path (Split-Path $PSScriptRoot -Parent) 'skills\codex-browser-setup\scripts'
foreach ($file in Get-ChildItem -LiteralPath $dir -Filter '*.ps1') {
    $tokens=$null; $errors=$null
    [void][Management.Automation.Language.Parser]::ParseFile($file.FullName,[ref]$tokens,[ref]$errors)
    if ($errors.Count) { throw "Parse error $file $errors" }
}
. "$dir\network.ps1"
$script:seen = @()
Invoke-SourceFallback @('timeout','bad-hash','valid','unused') {
    param($url)
    $script:seen += $url
    return $url -eq 'valid'
}
if (($script:seen -join ',') -ne 'timeout,bad-hash,valid') { throw 'fallback order' }
$failed=$false
try { Invoke-SourceFallback @('offline','corrupt') { return $false } } catch { $failed=$true }
if (!$failed) { throw 'unverified payload accepted' }
function Get-SourceOrder { return @('broken','incomplete','healthy') }
$script:attempts=0
function npm.cmd {
    $script:attempts++
    $stageDir=$args[2]
    $global:LASTEXITCODE=0
    if ($args[3] -eq '--registry=broken') { $global:LASTEXITCODE=1; return }
    if ($args[3] -eq '--registry=healthy') {
        [IO.Directory]::CreateDirectory("$stageDir\node_modules") | Out-Null
        [IO.File]::WriteAllText("$stageDir\node_modules\binary",'test')
    }
}
$base=Join-Path ([IO.Path]::GetTempPath()) ('kit-source-test-'+[guid]::NewGuid().ToString('N'))
Install-LockedPackages $dir "$base\runtime" @('binary')
if ($script:attempts -ne 3 -or !(Test-Path "$base\runtime\node_modules\binary")) { throw 'optional binary missing' }
Write-Host 'PASS browser package retry and optional dependency validation'
