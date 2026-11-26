@echo off
setlocal
cd /d "%~dp0" || exit /b %errorlevel%
call dart format . || exit /b %errorlevel%

