@echo off
:: Shortcut: build.bat [dev|quick|debug|profile|check|release|bench|deps|help] is wrentool build (src\tools\wrentool\builder).
:: Every other step: build\wrentool.exe <command> (help lists them).
cd /D "%~dp0"
if not exist build mkdir build
formula build --emit-obj --target windows --collection wb=src --collection trame=ext/gui_toolkit/src --collection vendor=ext/gui_toolkit/vendor src\tools\wrentool -o build\wrentool.obj
if errorlevel 1 exit /b 1
lld-link build\wrentool.obj kernel32.lib user32.lib advapi32.lib shell32.lib ws2_32.lib bcrypt.lib ole32.lib winhttp.lib ntdll.lib dbghelp.lib psapi.lib /SUBSYSTEM:CONSOLE /OUT:build\wrentool.exe
if errorlevel 1 exit /b 1
del /q build\wrentool.obj
build\wrentool.exe build %*
