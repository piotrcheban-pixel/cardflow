# Аудит v12 (G8): серия лицевых и оборотных сторон «Ленты» на живом 2K.
# Оценок не ставит: раскрытие + авто-продвижение ленты (visit) в журнал не пишутся.
# Запись — только в review_visual/screenshots/v12 и raw_v12.
param([string]$Out = "review_visual\screenshots\v12", [int]$Count = 8)
$ErrorActionPreference = "Stop"
. (Join-Path $PSScriptRoot "ui.ps1")

$h = (Get-Process cardflow | Where-Object { $_.MainWindowHandle -ne 0 } | Select-Object -First 1).MainWindowHandle
Set-AppForeground -Handle $h
Set-AppClientSize -Handle $h -Width 1920 -Height 1080 | Out-Null
Start-Sleep -Milliseconds 900

# Лист режимов открыт (v12_nav1.ps1) -> «Лента» (правая плитка верхнего ряда).
Invoke-AppClick -Handle $h -X 1233 -Y 400 -DelayMs 2000
Park-AppMouse -Handle $h
Save-AppShot -Handle $h -Path (Join-Path $Out "live_v12_03_feed_open_1920x1080.png") | Out-Null

Set-AppClientSize -Handle $h -Width 2560 -Height 1410 | Out-Null
Start-Sleep -Milliseconds 1600
$g = Get-AppGeometry -Handle $h
Write-Output ("FEED GEOM client={0}x{1} logical={2}x{3} dpi={4}" -f `
  $g.ClientW, $g.ClientH, $g.LogicalW, $g.LogicalH, $g.Dpi)

for ($i = 1; $i -le $Count; $i++) {
  Park-AppMouse -Handle $h
  Start-Sleep -Milliseconds 250
  Save-AppShot -Handle $h -Path (Join-Path $Out ("live_v12_sweep_{0:d2}_Q_2560x1410.png" -f $i)) | Out-Null
  Write-Output ("front {0} shot" -f $i)
  # Раскрыть ответ тапом по центру карточки.
  Invoke-AppClick -Handle $h -X 1280 -Y 705 -DelayMs 950
  Park-AppMouse -Handle $h
  Start-Sleep -Milliseconds 150
  Save-AppShot -Handle $h -Path (Join-Path $Out ("live_v12_sweep_{0:d2}_A_2560x1410.png" -f $i)) | Out-Null
  Write-Output ("back  {0} shot" -f $i)
  # Авто-продвижение ленты: 5 с таймер + 300 мс анимация страницы.
  Start-Sleep -Milliseconds 6000
}
Write-Output "sweep done"
