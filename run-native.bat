@echo off
setlocal
set ROOT=%~dp0
set MODE=%1
if "%MODE%"=="" goto ask
goto checkmode

:ask
echo Select mode:
echo   1^) dev  (fast debug, external Dango server)
echo   2^) prod (release app + bundled Node server)
set /p CHOICE=Choice [1-2]: 
if "%CHOICE%"=="1" set MODE=dev
if "%CHOICE%"=="2" set MODE=prod
if "%CHOICE%"=="dev" set MODE=dev
if "%CHOICE%"=="prod" set MODE=prod

:checkmode
if /I "%MODE%"=="dev" goto dev
if /I "%MODE%"=="prod" goto prod
echo Invalid mode. Use dev or prod.
exit /b 1

:dev
cd /d "%ROOT%native-app" || exit /b %errorlevel%
set STARTED_SERVER=0
set PIDFILE=%TEMP%\dango-dev-server.pid
echo [native] dev: checking external server at http://localhost:3000 ...
powershell -NoProfile -Command "try { $r=Invoke-WebRequest -UseBasicParsing http://localhost:3000/api/health -TimeoutSec 2; if($r.StatusCode -eq 200){exit 0}else{exit 1} } catch { exit 1 }" >nul 2>nul
if %errorlevel%==0 goto dev_run
echo [native] server not running, starting dango server dev...
powershell -NoProfile -Command "$p=Start-Process -FilePath 'cmd.exe' -ArgumentList '/c','pnpm --filter dango-server run dev' -WorkingDirectory '%ROOT%' -PassThru -WindowStyle Hidden; Set-Content -Path '%PIDFILE%' -Value $p.Id" >nul 2>nul
set STARTED_SERVER=1
echo [native] waiting for server health...
powershell -NoProfile -Command "for($i=0;$i -lt 60;$i++){ try { $r=Invoke-WebRequest -UseBasicParsing http://localhost:3000/api/health -TimeoutSec 2; if($r.StatusCode -eq 200){ exit 0 } } catch {}; Start-Sleep -Seconds 1 }; exit 1" >nul 2>nul
if %errorlevel%==0 goto dev_run
echo [native] server did not become healthy.
if exist "%PIDFILE%" for /f %%p in (%PIDFILE%) do powershell -NoProfile -Command "try{Invoke-WebRequest -UseBasicParsing -Method Post http://localhost:3000/api/internal/shutdown -TimeoutSec 2|Out-Null}catch{}; for($i=0;$i -lt 40;$i++){try{Invoke-WebRequest -UseBasicParsing http://localhost:3000/api/health -TimeoutSec 1|Out-Null; Start-Sleep -Milliseconds 250}catch{break}}; try{taskkill /PID %%p /T /F | Out-Null}catch{}" >nul 2>nul
del "%PIDFILE%" >nul 2>nul
exit /b 1

:dev_run
echo [native] server healthy, launching Flutter debug...
call flutter run -d windows --debug --dart-define=DANGO_MANAGED_SERVER=false --dart-define=DANGO_SERVER_MODE=dev %2 %3 %4 %5 %6 %7 %8 %9
set FLUTTER_EXIT=%errorlevel%
if "%STARTED_SERVER%"=="1" (
  echo [native] stopping dev server...
  powershell -NoProfile -Command "try{Invoke-WebRequest -UseBasicParsing -Method Post http://localhost:3000/api/internal/shutdown -TimeoutSec 2|Out-Null}catch{}; for($i=0;$i -lt 40;$i++){try{Invoke-WebRequest -UseBasicParsing http://localhost:3000/api/health -TimeoutSec 1|Out-Null; Start-Sleep -Milliseconds 250}catch{break}}"
  if exist "%PIDFILE%" for /f %%p in (%PIDFILE%) do powershell -NoProfile -Command "try{taskkill /PID %%p /T /F | Out-Null}catch{}" >nul 2>nul
  if exist "%PIDFILE%" del "%PIDFILE%" >nul 2>nul
)
exit /b %FLUTTER_EXIT%

:prod
cd /d "%ROOT%native-app" || exit /b %errorlevel%
echo [native] prod: ensuring bundled Node+server...
call python "%ROOT%native-app\scripts\fetch-node-desktop.py" --platform windows --arch x64 || exit /b %errorlevel%
call pnpm --filter dango-server run build || exit /b %errorlevel%
if not exist "%ROOT%native-app\server_bundle" mkdir "%ROOT%native-app\server_bundle"
xcopy /E /I /Y "%ROOT%server\dist" "%ROOT%native-app\server_bundle\dist" >nul || exit /b %errorlevel%
copy /Y "%ROOT%server\package.json" "%ROOT%native-app\server_bundle\package.json" >nul || exit /b %errorlevel%
copy /Y "%ROOT%package.json" "%ROOT%native-app\server_bundle\root-package.json" >nul || exit /b %errorlevel%
if not exist "%ROOT%native-app\server_bundle\node_modules" (
  echo [native] installing server bundle prod deps...
  call npm install --omit=dev --ignore-scripts --no-audit --no-fund --prefix "%ROOT%native-app\server_bundle" || exit /b %errorlevel%
)

set EXE=%ROOT%native-app\build\windows\x64\runner\Release\dango.exe
if not exist "%EXE%" (
  echo [native] no release build found, building once...
  call flutter build windows --release --dart-define=DANGO_MANAGED_SERVER=true --dart-define=DANGO_SERVER_MODE=prod || exit /b %errorlevel%
)

set RUNTIME_DST=%ROOT%native-app\build\windows\x64\runner\Release\server_runtime
set BUNDLE_DST=%ROOT%native-app\build\windows\x64\runner\Release\server_bundle
if exist "%RUNTIME_DST%" rmdir /S /Q "%RUNTIME_DST%"
xcopy /E /I /Y "%ROOT%native-app\server_runtime\windows" "%RUNTIME_DST%\windows" >nul
xcopy /E /I /Y "%ROOT%native-app\server_bundle" "%BUNDLE_DST%" >nul
if exist "%ROOT%native-app\server_bundle\root-package.json" copy /Y "%ROOT%native-app\server_bundle\root-package.json" "%ROOT%native-app\build\windows\x64\runner\Release\package.json" >nul

echo [native] launching release build...
start "" "%EXE%"
exit /b 0
