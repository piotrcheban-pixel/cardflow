# Аудит v12: запуск живого приложения CardFlow (debug) с логом stdout/stderr.
# Только запуск/навигация/скриншоты; файлы проекта не изменяются.
$ErrorActionPreference = "Stop"
. (Join-Path $PSScriptRoot "ui.ps1")

Get-Process cardflow -ErrorAction SilentlyContinue | Stop-Process -Force
Start-Sleep -Milliseconds 800

$exe = Join-Path (Get-Location) "build\windows\x64\runner\Debug\cardflow.exe"
$out = Join-Path (Get-Location) "review_visual\raw_v12\live_app_stdout.txt"
$err = Join-Path (Get-Location) "review_visual\raw_v12\live_app_stderr.txt"
foreach ($p in @($out, $err)) { if (Test-Path $p) { Remove-Item $p -Force } }

$proc = Start-Process -FilePath $exe -WorkingDirectory (Split-Path $exe) `
  -RedirectStandardOutput $out -RedirectStandardError $err -PassThru
Write-Output ("STARTED pid={0}" -f $proc.Id)

$h = [IntPtr]::Zero
for ($i = 0; $i -lt 60; $i++) {
  Start-Sleep -Milliseconds 500
  $p = Get-Process cardflow -ErrorAction SilentlyContinue |
    Where-Object { $_.MainWindowHandle -ne 0 } | Select-Object -First 1
  if ($p) { $h = $p.MainWindowHandle; break }
}
if ($h -eq [IntPtr]::Zero) { throw "Окно cardflow не найдено" }
Set-AppForeground -Handle $h
Start-Sleep -Milliseconds 2500
$g = Set-AppClientSize -Handle $h -Width 1920 -Height 1080
Write-Output ("WINDOW handle={0} client={1}x{2} logical={3}x{4} dpi={5}" -f `
  $h, $g.ClientW, $g.ClientH, $g.LogicalW, $g.LogicalH, $g.Dpi)
New-Item -ItemType Directory -Force "review_visual\screenshots\v12" | Out-Null
Start-Sleep -Milliseconds 1200
Park-AppMouse -Handle $h
Save-AppShot -Handle $h -Path "review_visual\screenshots\v12\live_v12_00_decks_1920x1080.png" | Out-Null
Write-Output "shot 00 done"
