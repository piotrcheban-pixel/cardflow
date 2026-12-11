# ORCH3 session 2 · live bench runner (P-path через реальный DeepSeek).
# Ключ читается из User-окружения и передаётся ТОЛЬКО дочернему процессу;
# значение не печатается. Каждый вызов пишется в orchestration/orch3/live_cost.jsonl
# самим тестом (test/live/generation_bench_live_test.dart).
param(
  [string]$Label = 'adhoc',
  [string]$Scenarios = 'bio',
  [int]$N = 0,
  [string]$Images = '0',
  [string]$Wishes = $null,
  [string]$Tag = 'adhoc',
  [string]$Patch = $null
)

$ErrorActionPreference = 'Stop'
$env:Path = "C:\Users\piotr\fvm;" + $env:Path
$env:DEEPSEEK_API_KEY = [Environment]::GetEnvironmentVariable('DEEPSEEK_API_KEY', 'User')
if (-not $env:DEEPSEEK_API_KEY) { throw 'DEEPSEEK_API_KEY отсутствует в User-окружении' }
$env:TEZO_LIVE_TESTS = '1'
$env:TEZO_BENCH_LABEL = $Label
$env:TEZO_BENCH_SCENARIOS = $Scenarios
$env:TEZO_BENCH_IMAGES = $Images
if ($N -gt 0) { $env:TEZO_BENCH_N = "$N" } else { Remove-Item Env:TEZO_BENCH_N -ErrorAction SilentlyContinue }
# ВАЖНО: [string]-параметр без значения приводится к '' — проверяем именно
# факт передачи, иначе «пожелания пустые» просачиваются в baseline (баг сессии 2).
if ($PSBoundParameters.ContainsKey('Wishes')) { $env:TEZO_BENCH_WISHES = $Wishes } else { Remove-Item Env:TEZO_BENCH_WISHES -ErrorAction SilentlyContinue }
if ($PSBoundParameters.ContainsKey('Patch')) { $env:TEZO_BENCH_PATCH = $Patch } else { Remove-Item Env:TEZO_BENCH_PATCH -ErrorAction SilentlyContinue }

$log = ".dsh-orch3-live-$Tag.log"
$wishesText = $null
if ($null -ne $Wishes) { $wishesText = $Wishes } else { $wishesText = '(scenario)' }
$stamp = Get-Date -Format o
"=== $Label | $Scenarios | N=$N | images=$Images | wishes=$wishesText | $stamp ===" |
  Tee-Object -FilePath $log -Append
fvm flutter test --no-pub test/live/generation_bench_live_test.dart 2>&1 |
  Tee-Object -FilePath $log -Append | Select-String -Pattern 'BENCH |All tests passed|Some tests failed|tariff=' |
  ForEach-Object { $_.Line }
$code = $LASTEXITCODE
Write-Output "RUN_EXIT=$code"
return $code
