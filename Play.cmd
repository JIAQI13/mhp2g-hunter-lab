@echo off
setlocal
rem Use Git for Windows, not a possible WSL bash.exe on PATH.
set "BASH_EXE="
for /f "delims=" %%G in ('where git.exe 2^>nul') do if exist "%%~dpG..\bin\bash.exe" set "BASH_EXE=%%~dpG..\bin\bash.exe"
if not defined BASH_EXE if exist "%ProgramFiles%\Git\bin\bash.exe" set "BASH_EXE=%ProgramFiles%\Git\bin\bash.exe"
if not defined BASH_EXE if exist "%LOCALAPPDATA%\Programs\Git\bin\bash.exe" set "BASH_EXE=%LOCALAPPDATA%\Programs\Git\bin\bash.exe"
if not defined BASH_EXE (
    echo Install Git for Windows or open godot-hunter-lab\project.godot in Godot 4.8 and press F5.
    pause
    exit /b 1
)
pushd "%~dp0" || exit /b 1
"%BASH_EXE%" ./Play.command %*
set "RESULT=%ERRORLEVEL%"
popd
if not "%RESULT%"=="0" pause
exit /b %RESULT%
