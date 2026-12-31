@echo off
rem SentinelOne installer. Double-click it, or run silently from GPO/RMM as SYSTEM: Install-SentinelOne.cmd /s
rem Exit codes: 0 = agent is running, 1 = failed, 5 = administrator approval was not given
setlocal
title SentinelOne Install
set "URL=https://raw.githubusercontent.com/RonFahima1/s1/6e19d903d295b15c08b3399f39882f617d6a5f48/install.ps1"
if not "%PROCESSOR_ARCHITEW6432%"=="AMD64" goto native
"%SystemRoot%\Sysnative\cmd.exe" /c ""%~f0" %~1"
exit /b

:native
fltmc >nul 2>&1
if not errorlevel 1 goto admin
if /i "%~1"=="/s" exit /b 5
set "SELF=%~f0"
powershell -NoProfile -Command "try { $q=[char]34; Start-Process -FilePath $env:ComSpec -ArgumentList ('/c '+$q+$q+$env:SELF+$q+$q) -Verb RunAs -ErrorAction Stop } catch { exit 1 }"
if not errorlevel 1 exit /b 0
echo Administrator approval was not given. Nothing was installed.
pause
exit /b 5

:admin
powershell -NoProfile -ExecutionPolicy Bypass -Command "[Net.ServicePointManager]::SecurityProtocol=3072; irm %URL% | iex"
set RC=1
sc query SentinelAgent 2>nul | find "RUNNING" >nul && set RC=0
if /i not "%~1"=="/s" pause
exit /b %RC%
