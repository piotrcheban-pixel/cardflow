# Аудит v12: выйти из «Ленты» -> колода -> лист режимов -> «Классический».
# Оценок не ставит. Запись — только в screenshots/v12.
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

# «Выйти» в диалоге (2K).
Invoke-AppClick -Handle $h -X 1394 -Y 805 -DelayMs 1400
Shot "live_v12_14_after_feed_exit_2560x1410"

# Навигация в FullHD (стабильные координаты), затем 2K внутри «Классики».
Set-AppClientSize -Handle $h -Width 1920 -Height 1080 | Out-Null
Start-Sleep -Milliseconds 1200
Shot "live_v12_15_deck_after_exit_1920x1080"
Invoke-AppClick -Handle $h -X 960 -Y 415 -DelayMs 700
Invoke-AppClick -Handle $h -X 960 -Y 415 -DelayMs 1300
Shot "live_v12_16_sheet_again_1920x1080"
# Плитка «Классический» (левая верхняя).
Invoke-AppClick -Handle $h -X 683 -Y 402 -DelayMs 2200
Shot "live_v12_17_classic_Q_1920x1080"

Set-AppClientSize -Handle $h -Width 2560 -Height 1410 | Out-Null
Start-Sleep -Milliseconds 1500
Shot "live_v12_18_classic_Q_2560x1410"
Write-Output "stage B done"
