# Аудит v11 (G8): серия лицевых сторон «Ленты» на живом 2K — разные карточки.
# Оценок не ставит: раскрытие + авто-продвижение ленты (visit) в журнал не пишутся.
# Запись — только в review_visual/screenshots/v11.
param([string]$Out = "review_visual\screenshots\v11", [int]$Count = 6)
$ErrorActionPreference = "Stop"
. (Join-Path $PSScriptRoot "ui.ps1")

$h = (Get-Process cardflow | Where-Object { $_.MainWindowHandle -ne 0 } | Select-Object -First 1).MainWindowHandle
Set-AppForeground -Handle $h
Set-AppClientSize -Handle $h -Width 1920 -Height 1080 | Out-Null
Start-Sleep -Milliseconds 800

# Колода -> «Учить» -> лист режимов -> «Лента».
Invoke-AppClick -Handle $h -X 960 -Y 415 -DelayMs 700
Invoke-AppClick -Handle $h -X 960 -Y 415 -DelayMs 1300
Invoke-AppClick -Handle $h -X 1233 -Y 407 -DelayMs 1600

Set-AppClientSize -Handle $h -Width 2560 -Height 1410 | Out-Null
Start-Sleep -Milliseconds 1100

for ($i = 1; $i -le $Count; $i++) {
  Park-AppMouse -Handle $h
  Save-AppShot -Handle $h -Path (Join-Path $Out ("live_v11_sweep_{0:d2}_Q_2560x1410.png" -f $i)) | Out-Null
  Write-Output ("front {0} shot" -f $i)
  if ($i -lt $Count) {
    # Раскрыть и дать ленте авто-продвинуться (без оценки).
    Invoke-AppClick -Handle $h -X 1280 -Y 700 -DelayMs 7000
  }
}
Write-Output "sweep done"
