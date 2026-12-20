@echo off
rem  Снежные пятнашки — запуск сборки одним двойным щелчком.
rem  Нужен из-за политики выполнения PowerShell: скрипт запускается со снятием
rem  блокировки только для этого процесса, ничего в системе не меняется.
setlocal
set "DIR=%~dp0"
powershell.exe -NoProfile -ExecutionPolicy Bypass -File "%DIR%build.ps1" %*
set "RC=%ERRORLEVEL%"
echo.
if "%RC%"=="0" (echo Сборка успешна.) else (echo Сборка завершилась с кодом %RC%.)
if /I "%1"=="--no-pause" exit /b %RC%
pause
exit /b %RC%
