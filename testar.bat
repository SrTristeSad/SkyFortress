@echo off
setlocal
cd /d "%~dp0"
call instalar.bat || exit /b 1
set "GODOT=godot"
if not "%~1"=="" set "GODOT=%~1"
"%GODOT%" --headless --path engine/game --import || exit /b 1
powershell -NoProfile -ExecutionPolicy Bypass -File "engine\game\scripts\tests\run_all_tests.ps1" -GodotPath "%GODOT%"
exit /b %errorlevel%
