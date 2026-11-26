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

if "%TARGET%"=="windows" (
  call python "%ROOT%native-app\scripts\fetch-node-desktop.py" --platform windows --arch x64 || exit /b %errorlevel%
)
if "%TARGET%"=="linux" (
  call python "%ROOT%native-app\scripts\fetch-node-desktop.py" --platform linux --arch x64 || exit /b %errorlevel%
)

if not "%TARGET%"=="android" (
  call pnpm --filter dango-server run build || exit /b %errorlevel%
  if not exist "%ROOT%native-app\server_bundle" mkdir "%ROOT%native-app\server_bundle"
  xcopy /E /I /Y "%ROOT%server\dist" "%ROOT%native-app\server_bundle\dist" >nul || exit /b %errorlevel%
  copy /Y "%ROOT%server\package.json" "%ROOT%native-app\server_bundle\package.json" >nul || exit /b %errorlevel%
  copy /Y "%ROOT%package.json" "%ROOT%native-app\server_bundle\root-package.json" >nul || exit /b %errorlevel%
  if not exist "%ROOT%native-app\server_bundle\node_modules" call npm install --omit=dev --ignore-scripts --no-audit --no-fund --prefix "%ROOT%native-app\server_bundle" || exit /b %errorlevel%
)

cd /d "%ROOT%native-app" || exit /b %errorlevel%
call dart format --set-exit-if-changed . || exit /b %errorlevel%
call flutter analyze || exit /b %errorlevel%
if "%TARGET%"=="windows" (
  call flutter build windows --release --no-pub --dart-define=DANGO_MANAGED_SERVER=true --dart-define=DANGO_SERVER_MODE=prod || exit /b %errorlevel%
  xcopy /E /I /Y "%ROOT%native-app\server_runtime" "%ROOT%native-app\build\windows\x64\runner\Release\server_runtime" >nul
  xcopy /E /I /Y "%ROOT%native-app\server_bundle" "%ROOT%native-app\build\windows\x64\runner\Release\server_bundle" >nul
  if exist "%ROOT%native-app\server_bundle\root-package.json" copy /Y "%ROOT%native-app\server_bundle\root-package.json" "%ROOT%native-app\build\windows\x64\runner\Release\package.json" >nul
)
if "%TARGET%"=="linux" (
  call flutter build linux --release --no-pub --dart-define=DANGO_MANAGED_SERVER=true --dart-define=DANGO_SERVER_MODE=prod || exit /b %errorlevel%
  xcopy /E /I /Y "%ROOT%native-app\server_runtime" "%ROOT%native-app\build\linux\x64\release\bundle\server_runtime" >nul
  xcopy /E /I /Y "%ROOT%native-app\server_bundle" "%ROOT%native-app\build\linux\x64\release\bundle\server_bundle" >nul
)
if "%TARGET%"=="android" (
  call python "%ROOT%native-app\scripts\fetch-termux-node.py" --arch arm64-v8a,armeabi-v7a || exit /b %errorlevel%
  call pnpm --filter dango-server run build || exit /b %errorlevel%
  if not exist "%ROOT%native-app\server_bundle" mkdir "%ROOT%native-app\server_bundle"
  xcopy /E /I /Y "%ROOT%server\dist" "%ROOT%native-app\server_bundle\dist" >nul || exit /b %errorlevel%
  copy /Y "%ROOT%server\package.json" "%ROOT%native-app\server_bundle\package.json" >nul || exit /b %errorlevel%
  call flutter build apk --release --split-per-abi --dart-define=DANGO_MANAGED_SERVER=false --dart-define=DANGO_SERVER_MODE=prod --flavor arm64 -Ptarget-platform=android-arm64 || exit /b %errorlevel%
  call flutter build apk --release --split-per-abi --dart-define=DANGO_MANAGED_SERVER=false --dart-define=DANGO_SERVER_MODE=prod --flavor armv7 -Ptarget-platform=android-arm || exit /b %errorlevel%
)

echo Done.
