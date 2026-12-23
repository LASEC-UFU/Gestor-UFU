param([string]$ReportPath = '')
$ErrorActionPreference = 'Stop'
$taskRepo = [IO.Path]::GetFullPath((Join-Path $PSScriptRoot '..'))
$taskTemporaryRoot = [IO.Path]::GetFullPath([IO.Path]::GetTempPath())
$taskWorkspace = Join-Path $taskTemporaryRoot ('gestor_web_validation_' + [Guid]::NewGuid().ToString('N'))
New-Item -ItemType Directory -Path $taskWorkspace | Out-Null
try {
  # Same production sources and tests, without unrelated native PTY hooks.
  foreach ($taskPart in @('lib/modules/inserir_documentos_sei', 'lib/platform/command',
    'lib/platform/contracts', 'lib/platform/services', 'lib/data/services/ai_agent', 'third_party/puppeteer',
    'assets/web_automation', 'assets/parecer_editor')) {
    $taskSource = Join-Path $taskRepo $taskPart
    $taskTarget = Join-Path $taskWorkspace $taskPart
    New-Item -ItemType Directory -Path (Split-Path -Parent $taskTarget) -Force | Out-Null
    Copy-Item -LiteralPath $taskSource -Destination $taskTarget -Recurse
  }
  $taskTests = @('modules/web_process_test.dart','modules/web_process_browser_test.dart',
    'modules/web_recovery_test.dart','modules/web_recovery_browser_test.dart',
    'agent_text_request_test.dart','agent_login_test.dart')
  New-Item -ItemType Directory -Path (Join-Path $taskWorkspace 'test/modules') -Force | Out-Null
  foreach ($taskTest in $taskTests) {
    Copy-Item -LiteralPath (Join-Path $taskRepo "test/$taskTest") -Destination (Join-Path $taskWorkspace "test/$taskTest")
  }
  @'
name: gestor_ufu
environment:
  sdk: ^3.11.3
dependencies:
  flutter:
    sdk: flutter
  path: ^1.9.1
  puppeteer: ^3.29.0
  shared_preferences: ^2.5.3
  uuid: ^4.5.1
  html: ^0.15.7
  http: ^1.4.0
  flutter_secure_storage: ^10.3.4
dev_dependencies:
  flutter_test:
    sdk: flutter
dependency_overrides:
  puppeteer:
    path: third_party/puppeteer
flutter:
  assets:
    - assets/web_automation/
    - assets/parecer_editor/
'@ | Set-Content -LiteralPath (Join-Path $taskWorkspace 'pubspec.yaml') -Encoding utf8
  Push-Location $taskWorkspace
  try {
    & flutter pub get
    if ($LASTEXITCODE -ne 0) { throw 'Falha ao resolver dependências de validação.' }
    $taskArguments = @('test', '--concurrency=1', '--reporter=expanded') + @($taskTests | ForEach-Object { "test/$_" })
    if ($ReportPath) {
      & flutter @taskArguments 2>&1 | Tee-Object -FilePath $ReportPath
    } else {
      & flutter @taskArguments
    }
    if ($LASTEXITCODE -ne 0) { throw 'Falha na validação integrada da automação web.' }
  } finally { Pop-Location }
} finally {
  # Verify the resolved absolute path before any recursive cleanup.
  $taskResolved = [IO.Path]::GetFullPath($taskWorkspace)
  if ($taskResolved.StartsWith($taskTemporaryRoot, [StringComparison]::OrdinalIgnoreCase) -and
      (Split-Path -Leaf $taskResolved).StartsWith('gestor_web_validation_')) {
    Remove-Item -LiteralPath $taskResolved -Recurse -Force
  }
}
