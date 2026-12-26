@echo off
set "LOGFILE=%~dp0loginscript.log"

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

echo %date% %time% - ALL LAUNCH COMMANDS COMPLETED >> "%LOGFILE%"
exit
