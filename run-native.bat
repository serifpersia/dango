@echo off
setlocal
cd /d "%~dp0native-app" || exit /b %errorlevel%
call flutter pub get || exit /b %errorlevel%
call flutter run %*