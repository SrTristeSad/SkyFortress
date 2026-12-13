@echo off
setlocal
cd /d "%~dp0"
where git >nul 2>&1 || (echo Instale Git.& exit /b 1)
if not exist "engine\.git\" (
  if exist "engine\" (echo Pasta engine existente sem Git.& exit /b 1)
  git clone --no-checkout https://github.com/sterium-ai/deepholm.git engine || exit /b 1
)
git -C engine checkout --detach 5fec9a79b9291b1914ba476cc143611d42c30641 || exit /b 1
xcopy "overlay\*" "engine\game\" /E /I /Y >nul || exit /b 1
echo Base instalada em engine\game.
