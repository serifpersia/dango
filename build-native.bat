@echo off
setlocal
set ROOT=%~dp0

echo Select build target:
echo   1^) windows
echo   2^) linux
echo   3^) android (apk)
set /p CHOICE=Choice [1-3]: 

if "%CHOICE%"=="1" set TARGET=windows
if "%CHOICE%"=="2" set TARGET=linux
if "%CHOICE%"=="3" set TARGET=android
if "%CHOICE%"=="windows" set TARGET=windows
if "%CHOICE%"=="linux" set TARGET=linux
if "%CHOICE%"=="android" set TARGET=android
if not defined TARGET (
  echo Invalid choice
  exit /b 1
)

cd /d "%ROOT%native-app" || exit /b %errorlevel%
call flutter pub get || exit /b %errorlevel%
call flutter analyze || exit /b %errorlevel%
if "%TARGET%"=="windows" call flutter build windows || exit /b %errorlevel%
if "%TARGET%"=="linux" call flutter build linux || exit /b %errorlevel%
if "%TARGET%"=="android" call flutter build apk || exit /b %errorlevel%

echo Done.