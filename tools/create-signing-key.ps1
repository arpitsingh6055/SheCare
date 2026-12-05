$ErrorActionPreference = 'Stop'
$taskRoot = Split-Path -Parent $PSScriptRoot
$signingDir = Join-Path $taskRoot '.tooling/signing'
New-Item -ItemType Directory -Path $signingDir -Force | Out-Null
$keystore = Join-Path $signingDir 'avela-release.jks'
$passwordFile = Join-Path $signingDir 'password.txt'
if (Test-Path -LiteralPath $keystore) { throw 'Signing key already exists. Preserve it for updates; do not replace it.' }
$randomBytes = New-Object byte[] 32
[System.Security.Cryptography.RandomNumberGenerator]::Fill($randomBytes)
$password = [Convert]::ToBase64String($randomBytes)
[IO.File]::WriteAllText($passwordFile, $password, [Text.Encoding]::ASCII)
$taskJava = Get-ChildItem (Join-Path $taskRoot '.tooling/java') -Directory -ErrorAction SilentlyContinue | Select-Object -First 1
$keytool = if ($taskJava) { Join-Path $taskJava.FullName 'bin/keytool.exe' } else { 'keytool' }
& $keytool -genkeypair -keystore $keystore -storetype JKS -alias avela -keyalg RSA -keysize 3072 -validity 10000 -dname 'CN=Avela Personal App' "-storepass:file" $passwordFile "-keypass:file" $passwordFile
if ($LASTEXITCODE -ne 0) { throw 'Signing-key generation failed' }
$properties = @("storeFile=$($keystore.Replace('\','/'))", "storePassword=$password", "keyAlias=avela", "keyPassword=$password")
[IO.File]::WriteAllLines((Join-Path $taskRoot 'app/android/key.properties'), $properties, [Text.Encoding]::ASCII)
Write-Output 'Signing key created. Preserve .tooling/signing securely for future updates; do not distribute it with source.'
