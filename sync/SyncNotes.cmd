@echo off
call "%~dp0sync.cmd"
set "sync_result=%ERRORLEVEL%"
echo.
echo Sync result: %sync_result%
echo Log: %~dp0state\notes.log
pause
exit /b %sync_result%
