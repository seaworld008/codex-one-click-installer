# Called only by Codex's provider auth protocol. Never log or trace its stdout.
param([Parameter(Mandatory=$true)][string]$File)
$ErrorActionPreference = 'Stop'
if ($PSVersionTable.PSVersion.Major -eq 5) { $env:PSModulePath = "$PSHOME\Modules;$env:PSModulePath" }
$key = ConvertTo-SecureString ([IO.File]::ReadAllText($File))
$ptr = [Runtime.InteropServices.Marshal]::SecureStringToBSTR($key)
try { [Console]::WriteLine([Runtime.InteropServices.Marshal]::PtrToStringBSTR($ptr)) }
finally { [Runtime.InteropServices.Marshal]::ZeroFreeBSTR($ptr); $key.Dispose() }
