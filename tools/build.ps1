param([switch]$DebugBuild)
$ErrorActionPreference = 'Stop'
$taskRoot = Split-Path -Parent $PSScriptRoot
$env:PUB_CACHE = Join-Path $taskRoot '.tooling/pub-cache'
$env:GRADLE_USER_HOME = Join-Path $taskRoot '.tooling/gradle'
$flutterTool = Join-Path $taskRoot '.tooling/flutter/bin/flutter.bat'
if (!(Test-Path -LiteralPath $flutterTool)) { $flutterTool = 'flutter' }
if (Test-Path (Join-Path $taskRoot '.tooling/android-sdk')) { $env:ANDROID_HOME = Join-Path $taskRoot '.tooling/android-sdk' }
$taskJava = Get-ChildItem (Join-Path $taskRoot '.tooling/java') -Directory -ErrorAction SilentlyContinue | Select-Object -First 1
if ($taskJava) { $env:JAVA_HOME = $taskJava.FullName }
Push-Location (Join-Path $taskRoot 'app')
# Windows PowerShell 5.1 turns any stderr line from a native tool (such as the
# Android SDK XML warning) into a fatal error under 'Stop'. Rely on exit codes.
$ErrorActionPreference = 'Continue'
try {
    & $flutterTool pub get
    if ($LASTEXITCODE -ne 0) { throw 'Dependency resolution failed' }
    if ($DebugBuild) { & $flutterTool build apk --debug } else { & $flutterTool build apk --release }
    if ($LASTEXITCODE -ne 0) { throw 'APK compilation failed' }
} finally { Pop-Location }
