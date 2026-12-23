param([ValidateSet('windows','android')][string]$Target = 'windows')
$ErrorActionPreference = 'Stop'
$transportRoot = [IO.Path]::GetFullPath((Join-Path $PSScriptRoot '../native/yggtransport'))
$projectRoot = [IO.Path]::GetFullPath((Join-Path $PSScriptRoot '..'))
$mobileToolsVersion = 'v0.0.0-20261210021432-8278c22f72ca'
$savedTransportPath = $env:PATH
$savedTransportGoBin = $env:GOBIN
Push-Location $transportRoot
try {
  if ($Target -eq 'windows') {
    $transportOutput = Join-Path $projectRoot 'build/native/yggtransport-agent.exe'
    New-Item -ItemType Directory -Path (Split-Path $transportOutput) -Force | Out-Null
    go build -trimpath -ldflags='-s -w' -o $transportOutput ./cmd/agent
    if ($LASTEXITCODE -ne 0) { throw 'Falha ao compilar o agente.' }
  } else {
    $transportTools = Join-Path $env:TEMP 'gestor-ygg-go-tools'
    New-Item -ItemType Directory -Path $transportTools -Force | Out-Null
    $env:GOBIN = $transportTools
    go install "golang.org/x/mobile/cmd/gomobile@$mobileToolsVersion"
    if ($LASTEXITCODE -ne 0) { throw 'Falha ao instalar gomobile.' }
    go install "golang.org/x/mobile/cmd/gobind@$mobileToolsVersion"
    if ($LASTEXITCODE -ne 0) { throw 'Falha ao instalar gobind.' }
    $env:PATH = $transportTools + [IO.Path]::PathSeparator + $env:PATH
    $transportOutput = Join-Path $projectRoot 'mobile/android/app/libs/yggtransport.aar'
    New-Item -ItemType Directory -Path (Split-Path $transportOutput) -Force | Out-Null
    # anet upstream requires this build-time compatibility flag on Go >=1.23.
    # TLS identity and application authorization checks remain mandatory.
    & (Join-Path $transportTools 'gomobile.exe') bind '-target=android/arm,android/arm64,android/amd64' -androidapi=24 '-ldflags=-checklinkname=0' -o $transportOutput .
    if ($LASTEXITCODE -ne 0) { throw 'Falha ao gerar o AAR.' }
  }
  Get-Item -LiteralPath $transportOutput | Select-Object FullName,Length
} finally {
  $env:PATH = $savedTransportPath
  if ($null -eq $savedTransportGoBin) { Remove-Item Env:GOBIN -ErrorAction SilentlyContinue }
  else { $env:GOBIN = $savedTransportGoBin }
  Pop-Location
}
