# Аудит v12: окно 844×390 физ. в «Ленте», диалог выхода и возврат на колоду.
# Оценок не ставит (в БД ничего не пишет). Запись — только в screenshots/v12.
$ErrorActionPreference = "Stop"
. (Join-Path $PSScriptRoot "ui.ps1")
$Out = "review_visual\screenshots\v12"
$h = (Get-Process cardflow | Where-Object { $_.MainWindowHandle -ne 0 } | Select-Object -First 1).MainWindowHandle
Set-AppForeground -Handle $h

function Shot([string]$name) {
  Park-AppMouse -Handle $h
  Save-AppShot -Handle $h -Path (Join-Path $Out ("{0}.png" -f $name)) | Out-Null
  Start-Sleep -Milliseconds 120
}

# «Лента» сейчас на 2K; проверить узкое окно.
Set-AppClientSize -Handle $h -Width 844 -Height 390 | Out-Null
Start-Sleep -Milliseconds 1300
$g = Get-AppGeometry -Handle $h
Write-Output ("NARROW GEOM client={0}x{1} logical={2}x{3}" -f $g.ClientW, $g.ClientH, $g.LogicalW, $g.LogicalH)
Shot "live_v12_10_feed_Q_844x390phys"

# Тап по карточке -> ответ.
Invoke-AppClick -Handle $h -X 422 -Y 195 -DelayMs 950
Shot "live_v12_11_feed_A_844x390phys"
Send-AppWheel -Handle $h -Delta -360 -AtX 422 -AtY 195 -DelayMs 700
Shot "live_v12_12_feed_A_scrolled_844x390phys"

# Назад на 2K и диалог выхода.
Set-AppClientSize -Handle $h -Width 2560 -Height 1410 | Out-Null
Start-Sleep -Milliseconds 1400
Send-AppKey -Handle $h -Key "ESC" -DelayMs 900
Shot "live_v12_13_feed_exit_dialog_2560x1410"
Write-Output "stage A done"
