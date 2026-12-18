@echo off
setlocal
set ROOT=%~dp0

echo Select build target:
echo   1^) windows
echo   2^) linux
echo   3^) android (apk)
set CHOICE=%~1
if "%CHOICE%"=="" set /p CHOICE=Choice [1-3]: 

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
  call pnpm --filter dango-client run build || exit /b %errorlevel%
  if not exist "%ROOT%native-app\server_bundle" mkdir "%ROOT%native-app\server_bundle"
  if exist "%ROOT%native-app\server_bundle\dist" rmdir /S /Q "%ROOT%native-app\server_bundle\dist"
  xcopy /E /I /Y "%ROOT%server\dist" "%ROOT%native-app\server_bundle\dist" >nul || exit /b %errorlevel%
  copy /Y "%ROOT%server\package.json" "%ROOT%native-app\server_bundle\package.json" >nul || exit /b %errorlevel%
  copy /Y "%ROOT%package.json" "%ROOT%native-app\server_bundle\root-package.json" >nul || exit /b %errorlevel%
  call npm install --omit=dev --ignore-scripts --no-audit --no-fund --prefix "%ROOT%native-app\server_bundle" || exit /b %errorlevel%
)

cd /d "%ROOT%native-app" || exit /b %errorlevel%
call dart format . || exit /b %errorlevel%
call flutter analyze || exit /b %errorlevel%
if "%TARGET%"=="windows" (
  call flutter build windows --release --dart-define=DANGO_MANAGED_SERVER=true --dart-define=DANGO_SERVER_MODE=prod || exit /b %errorlevel%
  if exist "%ROOT%native-app\build\windows\x64\runner\Release\server_runtime" rmdir /S /Q "%ROOT%native-app\build\windows\x64\runner\Release\server_runtime"
  if exist "%ROOT%native-app\build\windows\x64\runner\Release\server_bundle" rmdir /S /Q "%ROOT%native-app\build\windows\x64\runner\Release\server_bundle"
  xcopy /E /I /Y "%ROOT%native-app\server_runtime\windows" "%ROOT%native-app\build\windows\x64\runner\Release\server_runtime\windows" >nul
  xcopy /E /I /Y "%ROOT%native-app\server_bundle" "%ROOT%native-app\build\windows\x64\runner\Release\server_bundle" >nul
  if exist "%ROOT%native-app\server_bundle\root-package.json" copy /Y "%ROOT%native-app\server_bundle\root-package.json" "%ROOT%native-app\build\windows\x64\runner\Release\package.json" >nul
  if exist "%ROOT%native-app\build\windows\x64\runner\Release\client" rmdir /S /Q "%ROOT%native-app\build\windows\x64\runner\Release\client"
  xcopy /E /I /Y "%ROOT%client\dist" "%ROOT%native-app\build\windows\x64\runner\Release\client\dist" >nul
)
if "%TARGET%"=="linux" (
  call flutter build linux --release --no-pub --dart-define=DANGO_MANAGED_SERVER=true --dart-define=DANGO_SERVER_MODE=prod || exit /b %errorlevel%
  if exist "%ROOT%native-app\build\linux\x64\release\bundle\server_runtime" rmdir /S /Q "%ROOT%native-app\build\linux\x64\release\bundle\server_runtime"
  if exist "%ROOT%native-app\build\linux\x64\release\bundle\server_bundle" rmdir /S /Q "%ROOT%native-app\build\linux\x64\release\bundle\server_bundle"
  xcopy /E /I /Y "%ROOT%native-app\server_runtime\linux" "%ROOT%native-app\build\linux\x64\release\bundle\server_runtime\linux" >nul
  xcopy /E /I /Y "%ROOT%native-app\server_bundle" "%ROOT%native-app\build\linux\x64\release\bundle\server_bundle" >nul
  if exist "%ROOT%native-app\build\linux\x64\release\bundle\client" rmdir /S /Q "%ROOT%native-app\build\linux\x64\release\bundle\client"
  xcopy /E /I /Y "%ROOT%client\dist" "%ROOT%native-app\build\linux\x64\release\bundle\client\dist" >nul
)
if "%TARGET%"=="android" goto :android

echo Done.
exit /b 0

:android
set _PAYLOAD_OK=0
if exist "%ROOT%native-app\android\payload\manifest.txt" if exist "%ROOT%native-app\android\payload\arm64-v8a\bin\node" if exist "%ROOT%native-app\android\payload\armeabi-v7a\bin\node" set _PAYLOAD_OK=1
if /I "%FORCE_PAYLOAD%"=="1" set _PAYLOAD_OK=0
if /I "%SKIP_PAYLOAD%"=="1" set _PAYLOAD_OK=1
if "%_PAYLOAD_OK%"=="1" (
  echo [native] payload present, skipping fetch ^(set FORCE_PAYLOAD=1 to refresh^)
) else (
  call python "%ROOT%native-app\scripts\fetch-termux-node.py" --arch arm64-v8a,armeabi-v7a || exit /b %errorlevel%
)
if "%SKIP_SERVER_BUILD%"=="" call pnpm --filter dango-server run build || exit /b %errorlevel%
if not exist "%ROOT%native-app\server_bundle" mkdir "%ROOT%native-app\server_bundle"
if exist "%ROOT%native-app\server_bundle\dist" rmdir /S /Q "%ROOT%native-app\server_bundle\dist"
xcopy /E /I /Y "%ROOT%server\dist" "%ROOT%native-app\server_bundle\dist" >nul || exit /b %errorlevel%
copy /Y "%ROOT%server\package.json" "%ROOT%native-app\server_bundle\package.json" >nul || exit /b %errorlevel%
call npm install --omit=dev --ignore-scripts --no-audit --no-fund --prefix "%ROOT%native-app\server_bundle" || exit /b %errorlevel%
call pnpm --filter dango-client run build || exit /b %errorlevel%
set ABI=%~2
if "%ABI%"=="" set /p ABI=ABI [arm64/armv7/all, default all]: 
if "%ABI%"=="" set ABI=all
if /I "%ABI%"=="arm64" goto :build_arm64
if /I "%ABI%"=="armv7" goto :build_armv7
if /I "%ABI%"=="all" goto :build_all
echo Invalid ABI: %ABI% (use arm64, armv7, or all)
exit /b 1
:build_arm64
call flutter build apk --release --dart-define=DANGO_MANAGED_SERVER=false --dart-define=DANGO_SERVER_MODE=prod --flavor arm64 -Ptarget-platform=android-arm64 || exit /b %errorlevel%
goto :android_done
:build_armv7
call flutter build apk --release --dart-define=DANGO_MANAGED_SERVER=false --dart-define=DANGO_SERVER_MODE=prod --flavor armv7 -Ptarget-platform=android-arm || exit /b %errorlevel%
goto :android_done
:build_all
call flutter build apk --release --dart-define=DANGO_MANAGED_SERVER=false --dart-define=DANGO_SERVER_MODE=prod --flavor arm64 -Ptarget-platform=android-arm64 || exit /b %errorlevel%
call flutter build apk --release --dart-define=DANGO_MANAGED_SERVER=false --dart-define=DANGO_SERVER_MODE=prod --flavor armv7 -Ptarget-platform=android-arm || exit /b %errorlevel%
:android_done
echo Done.
exit /b 0
