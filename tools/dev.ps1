# Retoma el desarrollo de MuéveteUIO con un solo comando:
#
#   powershell -ExecutionPolicy Bypass -File tools\dev.ps1
#
# 1. Descarga dependencias (flutter pub get).
# 2. Arranca el emulador Medium_Phone_API_36.1 si no hay un dispositivo
#    conectado (un celular por USB con depuración activa también sirve).
# 3. Lanza la app en modo debug (r = recarga en caliente, q = salir).
#
# Al terminar, para liberar RAM: powershell -File tools\dev.ps1 -Stop

param([switch]$Stop)

$ErrorActionPreference = 'Stop'
Set-Location (Split-Path $PSScriptRoot -Parent)
$sdk = "$env:LOCALAPPDATA\Android\Sdk"
$adb = "$sdk\platform-tools\adb.exe"

if ($Stop) {
    if (Test-Path $adb) {
        & $adb devices | Select-String 'emulator-\d+' | ForEach-Object {
            & $adb -s $_.Matches[0].Value emu kill
        }
        & $adb kill-server
    }
    Push-Location android; .\gradlew.bat --stop; Pop-Location
    Get-Process dart, qemu-system-x86_64 -ErrorAction SilentlyContinue | Stop-Process -Force
    Write-Host 'Emulador, Gradle y Dart detenidos.'
    return
}

flutter pub get

$devices = if (Test-Path $adb) { & $adb devices | Select-String "`tdevice$" } else { @() }
if (-not $devices) {
    Write-Host 'Arrancando el emulador...'
    Start-Process "$sdk\emulator\emulator.exe" -ArgumentList '-avd', 'Medium_Phone_API_36.1'
    & $adb wait-for-device
    while ((& $adb shell getprop sys.boot_completed 2>$null) -ne '1') { Start-Sleep 2 }
}

# Al abrir la app, Google muestra "Precisión de la ubicación": pulsa "No, gracias".
flutter run
