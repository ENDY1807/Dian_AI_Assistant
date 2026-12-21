@echo off
title Dian AI — Launcher
cd /d "%~dp0"

echo [1/3] Starting Dian AI Core on http://0.0.0.0:8000 ...
start "Dian AI Core" /min cmd /c "cd /d "%~dp0services\core" && .venv\Scripts\uvicorn.exe app.main:app --host 0.0.0.0 --port 8000"

echo [2/3] Starting Dian AI Desktop UI on http://localhost:1420 ...
start "Dian AI Desktop" /min cmd /c "cd /d "%~dp0apps\desktop" && npm run dev"

timeout /t 3 /nobreak >nul
echo [3/3] Opening http://localhost:1420/ ...
start "" "http://localhost:1420/"
