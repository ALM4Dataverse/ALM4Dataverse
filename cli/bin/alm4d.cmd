@echo off
setlocal
pwsh -NoLogo -NoProfile -File "%~dp0alm4d.ps1" %*
exit /b %ERRORLEVEL%
