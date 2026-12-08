# Аудит v11: «Лента» и «Классика» на живом 2K (2560×1410), FullHD (1920×1080)
# и окне 844×390 физ. px. Только навигация, раскрытие и скриншоты; оценок не
# ставит (в БД не пишет). Запись — только в review_visual/screenshots/v11.
param([string]$Out = "review_visual\screenshots\v11")
$ErrorActionPreference = "Stop"
. (Join-Path $PSScriptRoot "ui.ps1")

$h = (Get-Process cardflow | Where-Object { $_.MainWindowHandle -ne 0 } | Select-Object -First 1).MainWindowHandle
Set-AppForeground -Handle $h
Set-AppClientSize -Handle $h -Width 1920 -Height 1080 | Out-Null
Start-Sleep -Milliseconds 800

function Shot([string]$name) {
  Park-AppMouse -Handle $h
  Save-AppShot -Handle $h -Path (Join-Path $Out ("{0}.png" -f $name)) | Out-Null
  Start-Sleep -Milliseconds 150
}

Shot "live_v11_00_decks_1920x1080"

# Открыть колоду «Электротехника», затем лист режимов («Учить»).
Invoke-AppClick -Handle $h -X 760 -Y 585 -DelayMs 1400
Shot "live_v11_01_deck_1920x1080"
Invoke-AppClick -Handle $h -X 960 -Y 415 -DelayMs 700
Invoke-AppClick -Handle $h -X 960 -Y 415 -DelayMs 1200
Shot "live_v11_02_sheet_1920x1080"
Write-Output "sheet-shot done"
