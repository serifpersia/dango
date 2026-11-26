@echo off
setlocal
cd /d "%~dp0" || exit /b %errorlevel%
call dart format --set-exit-if-changed . || exit /b %errorlevel%
call flutter analyze || exit /b %errorlevel%
echo OK

