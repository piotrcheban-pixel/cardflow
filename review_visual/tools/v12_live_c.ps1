# Аудит v12: «Классический» на 2K и 844×390 (вопрос/ответ), диалог выхода.
# Оценок не ставит: только раскрытие (тап/пробел). Запись — screenshots/v12.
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

# «Показать ответ» на 2K.
Invoke-AppClick -Handle $h -X 1280 -Y 1024 -DelayMs 1200
Shot "live_v12_19_classic_A_2560x1410"

# Узкое окно 844×390 физ.: ответ «Классики».
Set-AppClientSize -Handle $h -Width 844 -Height 390 | Out-Null
Start-Sleep -Milliseconds 1400
Shot "live_v12_20_classic_A_844x390phys"
Send-AppWheel -Handle $h -Delta -360 -AtX 422 -AtY 195 -DelayMs 700
Shot "live_v12_21_classic_A_scrolled_844x390phys"

# Назад на 2K, диалог выхода «Классики».
Set-AppClientSize -Handle $h -Width 2560 -Height 1410 | Out-Null
Start-Sleep -Milliseconds 1300
Send-AppKey -Handle $h -Key "ESC" -DelayMs 900
Shot "live_v12_22_classic_exit_dialog_2560x1410"
Invoke-AppClick -Handle $h -X 1394 -Y 805 -DelayMs 1400
Shot "live_v12_23_after_classic_exit_2560x1410"

# Повторный вход в «Классику» для узкого вопроса (состояние «вопрос»).
Set-AppClientSize -Handle $h -Width 1920 -Height 1080 | Out-Null
Start-Sleep -Milliseconds 1200
Invoke-AppClick -Handle $h -X 960 -Y 415 -DelayMs 700
Invoke-AppClick -Handle $h -X 960 -Y 415 -DelayMs 1300
Invoke-AppClick -Handle $h -X 683 -Y 402 -DelayMs 2200
Set-AppClientSize -Handle $h -Width 844 -Height 390 | Out-Null
Start-Sleep -Milliseconds 1500
Shot "live_v12_24_classic_Q_844x390phys"
Send-AppKey -Handle $h -Key "SPACE" -DelayMs 1100
Shot "live_v12_25_classic_A_from_space_844x390phys"

# Выход из сессии (в FullHD, стабильные координаты диалога).
Set-AppClientSize -Handle $h -Width 1920 -Height 1080 | Out-Null
Start-Sleep -Milliseconds 1300
Send-AppKey -Handle $h -Key "ESC" -DelayMs 900
Shot "live_v12_26_classic_exit_dialog_1920x1080"
Invoke-AppClick -Handle $h -X 1077 -Y 605 -DelayMs 1500
Shot "live_v12_27_after_exit_1920x1080"
Write-Output "stage C done"
