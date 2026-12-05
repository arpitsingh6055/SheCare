$ErrorActionPreference = 'Stop'
$taskRoot = Split-Path -Parent $PSScriptRoot
$env:PUB_CACHE = Join-Path $taskRoot '.tooling/pub-cache'
$flutterTool = Join-Path $taskRoot '.tooling/flutter/bin/flutter.bat'
if (!(Test-Path -LiteralPath $flutterTool)) { $flutterTool = 'flutter' }
Push-Location (Join-Path $taskRoot 'app')
# Windows PowerShell 5.1 turns any stderr line from a native tool (such as the
# Android SDK XML warning) into a fatal error under 'Stop'. Rely on exit codes.
$ErrorActionPreference = 'Continue'
try {
    & $flutterTool pub get
    if ($LASTEXITCODE -ne 0) { throw 'Dependency resolution failed' }
    & $flutterTool analyze
    if ($LASTEXITCODE -ne 0) { throw 'Analysis failed' }
    & $flutterTool test
    if ($LASTEXITCODE -ne 0) { throw 'Tests failed' }
} finally { Pop-Location }
