@echo off
setlocal DisableDelayedExpansion
set "ERRORLEVEL="
set "YTWSB_SCRIPT=%~dp0YTWSB.ps1"
set "YTWSB_ENGINE=%SystemRoot%\System32\WindowsPowerShell\v1.0\powershell.exe"
set "YTWSB_POLICY="
rem Let Windows PowerShell initialise its own module paths when called from PowerShell 7.
set "PSModulePath="

"%YTWSB_ENGINE%" -NoLogo -NoProfile -NonInteractive -Command ^
    "$ErrorActionPreference = 'Stop';" ^
    "function StopLaunch([string]$message) { [Console]::Error.WriteLine($message); exit 1 };" ^
    "if (-not [IO.File]::Exists($env:YTWSB_SCRIPT)) { StopLaunch 'Keep YTWSB.cmd and YTWSB.ps1 in the same folder.' };" ^
    "$policy = Get-ExecutionPolicy;" ^
    "if ($policy -eq 'Restricted') {" ^
    "    if ((Get-ExecutionPolicy -Scope MachinePolicy) -ne 'Undefined' -or (Get-ExecutionPolicy -Scope UserPolicy) -ne 'Undefined') { StopLaunch 'Your organisation blocks PowerShell scripts through Group Policy. Ask your administrator for an approved way to run YTWSB.' }" ^
    "};" ^
    "if ($policy -eq 'AllSigned' -and (Get-AuthenticodeSignature -LiteralPath $env:YTWSB_SCRIPT).Status -eq 'NotSigned') { StopLaunch 'This device requires signed scripts. Ask for a copy of YTWSB.ps1 signed by a trusted publisher.' };" ^
    "if ($policy -in 'Restricted','RemoteSigned') {" ^
    "    $zone = Get-Content -LiteralPath $env:YTWSB_SCRIPT -Stream Zone.Identifier -ErrorAction SilentlyContinue;" ^
    "    if ($zone -match '^\s*ZoneId\s*=\s*[34]\s*$' -and (Get-AuthenticodeSignature -LiteralPath $env:YTWSB_SCRIPT).Status -eq 'NotSigned') { StopLaunch 'Windows marked YTWSB.ps1 as downloaded. If you have reviewed the script and trust its source, open its Properties, select Unblock, and run YTWSB.cmd again.' }" ^
    "};" ^
    "if ($policy -eq 'Restricted') { exit 10 }; exit 0"
set "YTWSB_EXIT=%errorlevel%"
if "%YTWSB_EXIT%"=="10" set "YTWSB_POLICY=-ExecutionPolicy RemoteSigned"
if not "%YTWSB_EXIT%"=="0" if not "%YTWSB_EXIT%"=="10" goto failed

"%YTWSB_ENGINE%" -NoLogo -NoProfile %YTWSB_POLICY% -File "%YTWSB_SCRIPT%" %*
set "YTWSB_EXIT=%errorlevel%"
if "%YTWSB_EXIT%"=="0" exit /b 0
if "%YTWSB_EXIT%"=="130" exit /b 130

:failed
echo.
echo YTWSB stopped with exit code %YTWSB_EXIT%. See the message above.
"%YTWSB_ENGINE%" -NoLogo -NoProfile -Command "if ([Environment]::UserInteractive -and -not [Console]::IsInputRedirected) { $null = Read-Host 'Press Enter to close YTWSB' }"
exit /b %YTWSB_EXIT%
