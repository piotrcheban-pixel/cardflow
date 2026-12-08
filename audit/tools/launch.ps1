# Запуск RELEASE-сборки CardFlow и первый кадр (аудит).
param(
  [string]$Out = "audit\screenshots\desktop",
  [int]$LogicalW = 1280,
  [int]$LogicalH = 720
)
$ErrorActionPreference = "Stop"
. (Join-Path $PSScriptRoot "ui.ps1")

Get-Process cardflow -ErrorAction SilentlyContinue | Stop-Process -Force
Start-Sleep -Milliseconds 900

$exe = Join-Path (Get-Location) "build\windows\x64\runner\Release\cardflow.exe"
if (-not (Test-Path $exe)) { throw "Нет release exe: $exe" }
$log = Join-Path (Get-Location) "audit\raw\app_stdout.txt"
$err = Join-Path (Get-Location) "audit\raw\app_stderr.txt"
New-Item -ItemType Directory -Force (Split-Path $log) | Out-Null
foreach ($p in @($log, $err)) { if (Test-Path $p) { Remove-Item $p -Force } }

$proc = Start-Process -FilePath $exe -WorkingDirectory (Split-Path $exe) `
  -RedirectStandardOutput $log -RedirectStandardError $err -PassThru
Write-Output ("STARTED pid={0}" -f $proc.Id)

$h = [IntPtr]::Zero
for ($i = 0; $i -lt 80; $i++) {
  Start-Sleep -Milliseconds 400
  $p = Get-Process cardflow -ErrorAction SilentlyContinue |
    Where-Object { $_.MainWindowHandle -ne 0 } | Select-Object -First 1
  if ($p) { $h = $p.MainWindowHandle; break }
}
if ($h -eq [IntPtr]::Zero) { throw "Окно cardflow не найдено" }
Set-AppForeground -Handle $h
for ($i = 0; $i -lt 40; $i++) {
  Start-Sleep -Milliseconds 400
  $g = Get-AppGeometry -Handle $h
  if ($g.ClientW -gt 300 -and $g.ClientH -gt 200) { break }
}
Start-Sleep -Milliseconds 1200
$g = Set-AppLogicalSize -Handle $h -Width $LogicalW -Height $LogicalH
Write-Output ("WINDOW handle={0} client={1}x{2} logical={3}x{4} dpi={5}" -f `
  $h, $g.ClientW, $g.ClientH, $g.LogicalW, $g.LogicalH, $g.Dpi)
New-Item -ItemType Directory -Force $Out | Out-Null
Start-Sleep -Milliseconds 1500
Park-AppMouse -Handle $h
$shot = Save-AppShot -Handle $h -Path (Join-Path $Out "00_start_${LogicalW}x${LogicalH}.png")
$shot | Format-List
