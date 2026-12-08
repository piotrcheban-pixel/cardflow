# Аудит v12: шаг 1 — открыть колоду «Электротехника» и лист режимов.
$ErrorActionPreference = "Stop"
. (Join-Path $PSScriptRoot "ui.ps1")
$Out = "review_visual\screenshots\v12"
$h = (Get-Process cardflow | Where-Object { $_.MainWindowHandle -ne 0 } | Select-Object -First 1).MainWindowHandle
Set-AppForeground -Handle $h

function Shot([string]$name) {
  Park-AppMouse -Handle $h
  Save-AppShot -Handle $h -Path (Join-Path $Out ("{0}.png" -f $name)) | Out-Null
  Start-Sleep -Milliseconds 150
}

# Колода «Электротехника» (первая карточка).
Invoke-AppClick -Handle $h -X 760 -Y 585 -DelayMs 1500
Shot "live_v12_01_deck_1920x1080"

# «Учить» на экране колоды.
Invoke-AppClick -Handle $h -X 960 -Y 415 -DelayMs 700
Invoke-AppClick -Handle $h -X 960 -Y 415 -DelayMs 1300
Shot "live_v12_02_sheet_1920x1080"
Write-Output "nav step1 done"
