@echo off
setlocal
cd /d "%~dp0"
where git >nul 2>&1 || exit /b 1
for /f "delims=" %%S in ('git status --porcelain') do (echo Existem alteracoes locais. Atualizacao cancelada.& exit /b 1)
git pull --ff-only origin main || exit /b 1
echo SkyFortress atualizado.
