@echo off
setlocal
set "UNISON=%~dp0state"
"%~dp0unison\bin\unison.exe" notes -ui text -silent
exit /b %ERRORLEVEL%
