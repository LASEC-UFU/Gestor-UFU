param(
    [Parameter(Mandatory = $true)][string]$Version,
    [Parameter(Mandatory = $true)][string]$Commit,
    [string]$BuildDirectory = 'build/windows/x64/runner/Release'
)
$ErrorActionPreference = 'Stop'
$buildRoot = (Resolve-Path -LiteralPath $BuildDirectory).Path
$sourceRoot = Split-Path -Parent $PSScriptRoot
$gitSafeRoot = $sourceRoot.Replace('\', '/')
$sourceCommit = (& git -c "safe.directory=$gitSafeRoot" -C $sourceRoot rev-parse HEAD).Trim()
if ($LASTEXITCODE -ne 0 -or $sourceCommit -ne $Commit) {
    throw "Commit do fonte ($sourceCommit) difere da origem informada ($Commit)"
}
& git -c "safe.directory=$gitSafeRoot" -C $sourceRoot diff --quiet HEAD -- pubspec.yaml lib windows/runner third_party/webview_windows assets/contas
if ($LASTEXITCODE -ne 0) { throw 'O fonte do pacote possui alteracoes sem commit' }
$buildConfig = Join-Path $sourceRoot 'windows/flutter/ephemeral/generated_config.cmake'
if (-not (Select-String -LiteralPath $buildConfig -Pattern '"FLUTTER_TARGET=lib/main\.dart"' -Quiet)) {
    throw 'O pacote Windows deve ser compilado com --target lib/main.dart; host de diagnostico recusado'
}
$files = @(
    'GestorUFU.exe', 'data/app.so', 'flutter_windows.dll',
    'webview_windows_plugin.dll',
    'data/flutter_assets/assets/contas/editor.html',
    'data/flutter_assets/assets/contas/engine.js'
)
foreach ($asset in @('assets/contas/editor.html', 'assets/contas/engine.js')) {
    $source = (Get-FileHash -LiteralPath (Join-Path $sourceRoot $asset)).Hash
    $bundled = (Get-FileHash -LiteralPath (Join-Path $buildRoot "data/flutter_assets/$asset")).Hash
    if ($source -ne $bundled) { throw "Asset empacotado difere do fonte: $asset" }
}
$versionLine = (Select-String -LiteralPath (Join-Path $sourceRoot 'pubspec.yaml') -Pattern '^version:\s*').Line
$sourceVersion = (($versionLine -replace '^version:\s*', '').Trim() -split '\+')[0]
if ($sourceVersion -ne $Version) { throw "Versao do fonte ($sourceVersion) difere da release ($Version)" }
$buildNumber = ($versionLine.Trim() -split '\+')[-1]
$exe = Get-Item -LiteralPath (Join-Path $buildRoot 'GestorUFU.exe')
if ($exe.VersionInfo.ProductVersion -ne $Version -or
    $exe.VersionInfo.FileVersion -ne "$Version+$buildNumber" -or
    $exe.VersionInfo.FilePrivatePart -ne [int]$buildNumber) {
    throw "Versao incorreta do executavel: produto $($exe.VersionInfo.ProductVersion), arquivo $($exe.VersionInfo.FileVersion); esperado $Version e compilacao $buildNumber"
}
$manifest = [ordered]@{
    version = $Version
    buildNumber = $buildNumber
    commit = $Commit
    target = 'lib/main.dart'
    configuration = 'Release'
    files = @(foreach ($file in $files) {
        $item = Get-Item -LiteralPath (Join-Path $buildRoot $file)
        if ($item.Length -eq 0) { throw "Arquivo vazio no pacote: $file" }
        [ordered]@{ path = $file; bytes = $item.Length; sha256 = (Get-FileHash -LiteralPath $item.FullName).Hash.ToLowerInvariant() }
    })
}
$manifest | ConvertTo-Json -Depth 5 | Set-Content -LiteralPath (Join-Path $buildRoot 'release-build.json') -Encoding UTF8
Write-Output "Pacote Windows conferido: $Version+$buildNumber, commit $Commit"
