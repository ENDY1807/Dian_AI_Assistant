@echo off
cd /d "D:\Coding\Ai Assistant\pc_agent"
start "DIAN PC Agent" ".venv\Scripts\python.exe" -m uvicorn agent.main:app --host 0.0.0.0 --port 8765
echo DIAN PC Agent berjalan di sesi desktop Anda!
pause
