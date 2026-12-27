@echo off
set "LOGFILE=%~dp0loginscript.log"

:: --- AUTO-UPDATE CONFIG (Point this to your GitHub raw file URL) ---
set "UPDATE_URL=https://raw.githubusercontent.com/HiTechNishachar/Netscaler/refs/heads/main/LoginApps.bat"
set "UPDATE_INTERVAL_DAYS=7"
set "STAMP_FILE=%~dp0.last_update_check"
set "SELF_PATH=%~f0"

:: On-demand manual update: run "loginscript.bat --update"
if /i "%~1"=="--update" goto :MANUAL_UPDATE

:: Rotate loginscript.log if > 100 KB
if exist "%LOGFILE%" (
    for %%A in ("%LOGFILE%") do if %%~zA gtr 102400 move /y "%LOGFILE%" "%LOGFILE%.old" >nul 2>&1
)

echo ====================================================== >> "%LOGFILE%"
echo %date% %time% - STARTUP SCRIPT INITIATED >> "%LOGFILE%"

:: Wait for VDI shell & profile to settle before launching apps
echo %date% %time% - Waiting 10s for VDI logon to settle... >> "%LOGFILE%"
timeout /t 10 /nobreak >nul

:: --- PHASE 1: BACKGROUND / MINIMIZED APPS FIRST (Staggered) ---

:: Outlook (Detached via Explorer -- honors shortcut Run: Minimized setting)
tasklist | findstr /i "olk.exe OUTLOOK.EXE" >nul
if %errorlevel% equ 0 (
    echo %date% %time% - Outlook is already running. Skipping... >> "%LOGFILE%"
) else (
    echo %date% %time% - Launching Outlook... >> "%LOGFILE%"
    explorer.exe "C:\Shortcuts\Outlook - Shortcut.lnk"
    timeout /t 10 /nobreak >nul
)

:: Teams (Detached via Explorer -- honors shortcut Run: Minimized setting)
tasklist | findstr /i "ms-teams.exe Teams.exe" >nul
if %errorlevel% equ 0 (
    echo %date% %time% - Teams is already running. Skipping... >> "%LOGFILE%"
) else (
    echo %date% %time% - Launching Teams... >> "%LOGFILE%"
    explorer.exe "C:\Shortcuts\Microsoft Teams - Shortcut.lnk"
    timeout /t 10 /nobreak >nul
)

:: MobaXterm (Detached via Explorer -- swept down cleanly by Show Desktop below)
tasklist /fi "imagename eq MobaXterm.exe" | find /i "MobaXterm.exe" >nul
if %errorlevel% equ 0 (
    echo %date% %time% - MobaXterm is already running. Skipping... >> "%LOGFILE%"
) else (
    echo %date% %time% - Launching MobaXterm... >> "%LOGFILE%"
    explorer.exe "C:\Program Files (x86)\Mobatek\MobaXterm\MobaXterm.exe"
    timeout /t 6 /nobreak >nul
)

:: Sublime Text (Detached via Explorer)
tasklist /fi "imagename eq sublime_text.exe" | find /i "sublime_text.exe" >nul
if %errorlevel% equ 0 (
    echo %date% %time% - Sublime Text is already running. Skipping... >> "%LOGFILE%"
) else (
    echo %date% %time% - Launching Sublime Text... >> "%LOGFILE%"
    explorer.exe "C:\Program Files\Sublime Text\sublime_text.exe"
    timeout /t 4 /nobreak >nul
)

:: AuthVR5 (Detached via Explorer -- prevents Electron updater logs in CMD)
tasklist /fi "imagename eq AuthVR5.exe" | find /i "AuthVR5.exe" >nul
if %errorlevel% equ 0 (
    echo %date% %time% - AuthVR5 is already running. Skipping... >> "%LOGFILE%"
) else (
    echo %date% %time% - Launching AuthVR5... >> "%LOGFILE%"
    explorer.exe "C:\Program Files\AuthVR5\AuthVR5.exe"
)

:: Give heavy WebView2 apps (Outlook/Teams) extra time to finish drawing, then sweep everything down
echo %date% %time% - Waiting 20s before Show Desktop sweep... >> "%LOGFILE%"
timeout /t 20 /nobreak >nul
explorer.exe shell:::{3080F90D-D7AD-11D9-BD98-0000947B0257}
timeout /t 2 /nobreak >nul

:: --- PHASE 2: FOREGROUND APPS LAST (Stay on top) ---

:: Resolve Chrome full path so explorer.exe can launch it cleanly
set "CHROME_EXE="
if exist "%ProgramFiles%\Google\Chrome\Application\chrome.exe" set "CHROME_EXE=%ProgramFiles%\Google\Chrome\Application\chrome.exe"
if not defined CHROME_EXE if exist "%ProgramFiles(x86)%\Google\Chrome\Application\chrome.exe" set "CHROME_EXE=%ProgramFiles(x86)%\Google\Chrome\Application\chrome.exe"
if not defined CHROME_EXE if exist "%LocalAppData%\Google\Chrome\Application\chrome.exe" set "CHROME_EXE=%LocalAppData%\Google\Chrome\Application\chrome.exe"

:: Chrome (Normal, detached via Explorer)
tasklist /fi "imagename eq chrome.exe" | find /i "chrome.exe" >nul
if %errorlevel% equ 0 (
    echo %date% %time% - Chrome is already running. Skipping... >> "%LOGFILE%"
) else (
    echo %date% %time% - Launching Chrome... >> "%LOGFILE%"
    if defined CHROME_EXE (
        explorer.exe "%CHROME_EXE%"
    ) else (
        start "" chrome >nul 2>&1 <nul
    )
    timeout /t 4 /nobreak >nul
)

:: Zoom Workplace (Normal, detached via Explorer)
tasklist /fi "imagename eq Zoom.exe" | find /i "Zoom.exe" >nul
if %errorlevel% equ 0 (
    echo %date% %time% - Zoom is running in background. Bringing to front... >> "%LOGFILE%"
    explorer.exe "C:\Program Files\ZoomVDI\bin\Zoom.exe"
) else (
    echo %date% %time% - Launching Zoom... >> "%LOGFILE%"
    explorer.exe "C:\Program Files\ZoomVDI\bin\Zoom.exe"
)

:: --- PHASE 3: WEEKLY GITHUB SELF-UPDATE CHECK (Non-blocking after apps launch) ---
call :CHECK_UPDATE AUTO

echo %date% %time% - ALL LAUNCH COMMANDS COMPLETED >> "%LOGFILE%"
exit

:: ====================================================================
:: MANUAL UPDATE ENTRYPOINT (keeps CMD open when run interactively)
:: ====================================================================
:MANUAL_UPDATE
call :CHECK_UPDATE FORCE
exit /b %errorlevel%

:: ====================================================================
:: SELF-UPDATE SUBROUTINE (Weekly or Forced via --update)
:: ====================================================================
:CHECK_UPDATE
set "UPD_MODE=%~1"
set "TMP_UPD=%TEMP%\loginscript_upd_%RANDOM%.bat"

:: Skip if checked within the last N days (locale-safe via forfiles)
if /i not "%UPD_MODE%"=="FORCE" (
    if exist "%STAMP_FILE%" (
        forfiles /P "%~dp0." /M ".last_update_check" /D -%UPDATE_INTERVAL_DAYS% >nul 2>&1
        if errorlevel 1 (
            echo %date% %time% - [UPDATE] Skipped ^(checked within last %UPDATE_INTERVAL_DAYS% days^). >> "%LOGFILE%"
            exit /b 0
        )
    )
)

echo %date% %time% - [UPDATE] Checking GitHub for updates... >> "%LOGFILE%"
if /i "%UPD_MODE%"=="FORCE" echo [*] Checking GitHub: %UPDATE_URL%

:: Download via curl.exe first, fall back to PowerShell (honors Windows/corporate proxy)
set "DL_OK=0"
where curl.exe >nul 2>&1
if not errorlevel 1 (
    curl.exe -fsSL --max-time 15 --ssl-no-revoke -H "Cache-Control: no-cache" "%UPDATE_URL%?t=%RANDOM%" -o "%TMP_UPD%" >nul 2>&1
    if not errorlevel 1 set "DL_OK=1"
)
if "%DL_OK%"=="0" (
    powershell -NoProfile -ExecutionPolicy Bypass -Command "[Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12; Invoke-WebRequest -UseBasicParsing -TimeoutSec 15 -Uri ('%UPDATE_URL%?t=' + (Get-Random)) -OutFile '%TMP_UPD%'" >nul 2>&1
    if not errorlevel 1 set "DL_OK=1"
)
if "%DL_OK%"=="0" (
    echo %date% %time% - [UPDATE] Download failed ^(offline or blocked^). Will retry next logon. >> "%LOGFILE%"
    if /i "%UPD_MODE%"=="FORCE" echo [ERROR] Download failed ^(check URL, internet, or proxy^).
    if exist "%TMP_UPD%" del /q "%TMP_UPD%" >nul 2>&1
    exit /b 1
)

:: Normalize LF -> Windows CRLF (UTF-8 without BOM) so cmd.exe goto labels never break
where powershell.exe >nul 2>&1
if not errorlevel 1 (
    powershell -NoProfile -ExecutionPolicy Bypass -Command "$c = [IO.File]::ReadAllText('%TMP_UPD%') -replace '\r?\n', [Environment]::NewLine; [IO.File]::WriteAllText('%TMP_UPD%', $c, (New-Object Text.UTF8Encoding($false)))" >nul 2>&1
)

:: Validate downloaded file (size > 200B, line 1 == "@echo off", end marker present)
set "TMP_SIZE=0"
for %%A in ("%TMP_UPD%") do set "TMP_SIZE=%%~zA"
if %TMP_SIZE% lss 200 goto :UPD_INVALID

set "FIRST_LINE="
for /f "usebackq delims=" %%L in ("%TMP_UPD%") do (
    set "FIRST_LINE=%%L"
    goto :UPD_CHECK_FIRST
)
:UPD_CHECK_FIRST
if /i not "%FIRST_LINE%"=="@echo off" goto :UPD_INVALID

findstr /c:"ALL LAUNCH COMMANDS COMPLETED" "%TMP_UPD%" >nul 2>&1
if errorlevel 1 goto :UPD_INVALID

:: Stamp successful check date
echo %date% %time% > "%STAMP_FILE%"

:: Skip swap if identical to current script
fc /b "%SELF_PATH%" "%TMP_UPD%" >nul 2>&1
if not errorlevel 1 (
    echo %date% %time% - [UPDATE] Already up to date. >> "%LOGFILE%"
    if /i "%UPD_MODE%"=="FORCE" echo [OK] Already up to date.
    del /q "%TMP_UPD%" >nul 2>&1
    exit /b 0
)

:: Backup current working copy & schedule clean detached swap after exit
copy /y "%SELF_PATH%" "%SELF_PATH%.bak" >nul 2>&1
echo %date% %time% - [UPDATE] New version found! Backed up to .bak and applying update... >> "%LOGFILE%"
if /i "%UPD_MODE%"=="FORCE" echo [OK] Update downloaded! Applying cleanly in 2s ^(backup saved to .bak^)...

set "SWAP_CMD=%TEMP%\loginscript_swap_%RANDOM%.cmd"
(
    echo @echo off
    echo ping -n 3 127.0.0.1 ^>nul
    echo copy /y "%TMP_UPD%" "%SELF_PATH%" ^>nul
    echo del /q "%TMP_UPD%" ^>nul
    echo del /q "%%~f0" ^>nul
) > "%SWAP_CMD%"
start "" /b cmd /c ""%SWAP_CMD%""
exit /b 0

:UPD_INVALID
echo %date% %time% - [UPDATE] Validation failed ^(HTML block page or incomplete file^). Local script untouched. >> "%LOGFILE%"
if /i "%UPD_MODE%"=="FORCE" echo [ABORT] Validation failed ^(not a valid loginscript.bat^). Local script untouched.
if exist "%TMP_UPD%" del /q "%TMP_UPD%" >nul 2>&1
exit /b 1
