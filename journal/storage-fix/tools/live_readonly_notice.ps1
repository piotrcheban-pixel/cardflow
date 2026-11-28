# Снимок owner-сценария: запуск релиза ИЗ КАТАЛОГА ПРОЕКТА (Low-integrity).
#
# Проверяет, что приложение не падает на read-only папке данных и сразу
# показывает причину (ADR-059), а не блокируется на генерации.
$ErrorActionPreference = "Stop"
$root = 'C:\Users\piotr\OneDrive\Desktop\CardFlow'
. (Join-Path $root 'review_final\tools\ui.ps1')

$Out = Join-Path $root 'journal\storage-fix\screens'
New-Item -ItemType Directory -Force $Out | Out-Null
$raw = Join-Path $root 'journal\storage-fix\raw'
New-Item -ItemType Directory -Force $raw | Out-Null
$exe = Join-Path $root 'build\windows\x64\runner\Release\cardflow.exe'

Get-Process cardflow -ErrorAction SilentlyContinue | Stop-Process -Force
Start-Sleep -Milliseconds 800
$proc = Start-Process -FilePath $exe -WorkingDirectory (Split-Path $exe) `
  -RedirectStandardOutput (Join-Path $raw 'low_stdout.txt') `
  -RedirectStandardError (Join-Path $raw 'low_stderr.txt') -PassThru
$h = [IntPtr]::Zero
for ($i = 0; $i -lt 100; $i++) {
  Start-Sleep -Milliseconds 400
  $p = Get-Process -Id $proc.Id -ErrorAction SilentlyContinue
  if ($p -and $p.MainWindowHandle -ne 0) { $h = $p.MainWindowHandle; break }
}
if ($h -eq [IntPtr]::Zero) { throw "Окно cardflow не найдено" }
Set-AppForeground -Handle $h | Out-Null
Start-Sleep -Milliseconds 2200
Park-AppMouse -Handle $h
Save-AppShot -Handle $h -Path (Join-Path $Out '10_readonly_notice_low.png') | Out-Null
Write-Output 'SHOT 10_readonly_notice_low'

# Приложение остаётся рабочим: экран колод доступен.
Start-Sleep -Milliseconds 1200
$still = Get-Process -Id $proc.Id -ErrorAction SilentlyContinue
Write-Output ("ALIVE={0}" -f ($null -ne $still))
Get-Process cardflow -ErrorAction SilentlyContinue | Stop-Process -Force
Write-Output 'DONE'
