@echo off
setlocal
powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0build_delphi.ps1" %*
exit /b %errorlevel%
