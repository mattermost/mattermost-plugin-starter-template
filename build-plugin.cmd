@echo off
setlocal EnableExtensions
cd /d "%~dp0"

rem ---------------------------------------------------------------
rem Locate Go
rem ---------------------------------------------------------------
set "GO_BIN="
if defined GO if exist "%GO%" set "GO_BIN=%GO%"
if not defined GO_BIN for /f "delims=" %%i in ('where go 2^>nul') do if not defined GO_BIN set "GO_BIN=%%i"
if not defined GO_BIN if exist "%LOCALAPPDATA%\Programs\go\bin\go.exe" set "GO_BIN=%LOCALAPPDATA%\Programs\go\bin\go.exe"
if not defined GO_BIN if exist "%ProgramFiles%\Go\bin\go.exe" set "GO_BIN=%ProgramFiles%\Go\bin\go.exe"
if not defined GO_BIN if exist "%USERPROFILE%\sdk\go\bin\go.exe" set "GO_BIN=%USERPROFILE%\sdk\go\bin\go.exe"
if not defined GO_BIN (
    echo error: Go not found.
    echo   Install it from https://go.dev/dl/ or run: winget install GoLang.Go
    echo   Or set GO to the full path of go.exe.
    exit /b 1
)

rem ---------------------------------------------------------------
rem Build the manifest tool
rem ---------------------------------------------------------------
set "BUILD_HASH="
for /f "delims=" %%i in ('git rev-parse --short HEAD') do set "BUILD_HASH=%%i"
set "BUILD_TAG="
for /f "delims=" %%i in ('git tag --list v* --sort=-v:refname') do if not defined BUILD_TAG set "BUILD_TAG=%%i"
set "LDFLAGS=-X main.BuildHashShort=%BUILD_HASH%"
if defined BUILD_TAG set "LDFLAGS=%LDFLAGS% -X main.BuildTagLatest=%BUILD_TAG%"

if not exist build\bin mkdir build\bin
"%GO_BIN%" build -ldflags "%LDFLAGS%" -o build\bin\manifest.exe .\build\manifest
if errorlevel 1 exit /b 1
"%GO_BIN%" build -o build\bin\pack.exe .\build\pack
if errorlevel 1 exit /b 1

rem ---------------------------------------------------------------
rem Generate manifests and read id/version
rem ---------------------------------------------------------------
build\bin\manifest.exe apply
if errorlevel 1 exit /b 1

set "PLUGIN_ID="
for /f "delims=" %%i in ('build\bin\manifest.exe id') do set "PLUGIN_ID=%%i"
set "VERSION="
for /f "delims=" %%i in ('build\bin\manifest.exe version') do set "VERSION=%%i"
if not defined PLUGIN_ID (
    echo error: could not read the plugin id from plugin.json
    exit /b 1
)
if not defined VERSION (
    echo error: could not read the plugin version from plugin.json
    exit /b 1
)
echo     id=%PLUGIN_ID% version=%VERSION%

rem ---------------------------------------------------------------
rem Build the webapp
rem ---------------------------------------------------------------
if not exist webapp\node_modules (
    pushd webapp
    call npm ci
    if errorlevel 1 (
        popd
        exit /b 1
    )
    popd
)
pushd webapp
call npm run build
if errorlevel 1 (
    popd
    exit /b 1
)
popd

rem ---------------------------------------------------------------
rem Build the Linux amd64 server binary
rem ---------------------------------------------------------------
if exist server\dist rmdir /s /q server\dist
mkdir server\dist
pushd server
set "CGO_ENABLED=0"
set "GOOS=linux"
set "GOARCH=amd64"
"%GO_BIN%" build -trimpath -o dist\plugin-linux-amd64 .
if errorlevel 1 (
    popd
    exit /b 1
)
popd

rem ---------------------------------------------------------------
rem Package
rem ---------------------------------------------------------------
if exist dist rmdir /s /q dist
mkdir "dist\%PLUGIN_ID%"
build\bin\manifest.exe dist
if errorlevel 1 exit /b 1

if exist assets xcopy /E /I /Y "assets" "dist\%PLUGIN_ID%\assets" >nul
if exist public xcopy /E /I /Y "public" "dist\%PLUGIN_ID%\public" >nul

mkdir "dist\%PLUGIN_ID%\server"
xcopy /E /I /Y "server\dist" "dist\%PLUGIN_ID%\server\dist" >nul

mkdir "dist\%PLUGIN_ID%\webapp"
xcopy /E /I /Y "webapp\dist" "dist\%PLUGIN_ID%\webapp\dist" >nul

set "ARCHIVE=dist\%PLUGIN_ID%-%VERSION%.tar.gz"
build\bin\pack.exe "dist\%PLUGIN_ID%" "%ARCHIVE%"
if errorlevel 1 exit /b 1

rem ---------------------------------------------------------------
rem Refuse to report success on the old broken bundle
rem ---------------------------------------------------------------
tar -tzf "%ARCHIVE%" | findstr /C:"/server/dist/plugin-linux-amd64" >nul
if errorlevel 1 (
    echo error: %ARCHIVE% is missing server/dist/plugin-linux-amd64
    exit /b 1
)

rem Windows tar stores regular files as 0666, so verify the binary is executable
rem in the archive. Mattermost extracts with the header mode; without this the
rem plugin fails at fork/exec with "permission denied".
tar -tvzf "%ARCHIVE%" | findstr /C:"-rwxr-xr-x" | findstr /C:"/server/dist/plugin-linux-amd64" >nul
if errorlevel 1 (
    echo error: %ARCHIVE% does not mark server/dist/plugin-linux-amd64 as executable
    exit /b 1
)

echo.
echo Built: %ARCHIVE%
tar -tzf "%ARCHIVE%" | findstr /C:"plugin.json" /C:"server/dist/plugin-" /C:"main.js"
echo.
echo OK: upload this .tar.gz in System Console ^> Plugins ^> Plugin Management.
exit /b 0
