# One-click launcher for DIAN Backend (8000) and PC Agent (8765)
$RootDir = Split-Path -Parent $MyInvocation.MyCommand.Path

Start-Process -FilePath "$RootDir\backend\.venv\Scripts\python.exe" `
  -ArgumentList "-m uvicorn app.main:app --host 0.0.0.0 --port 8000" `
  -WorkingDirectory "$RootDir\backend" `
  -WindowStyle Minimized

Start-Process -FilePath "$RootDir\pc_agent\.venv\Scripts\python.exe" `
  -ArgumentList "-m uvicorn agent.main:app --host 0.0.0.0 --port 8765" `
  -WorkingDirectory "$RootDir\pc_agent" `
  -WindowStyle Minimized

Write-Output "DIAN Backend (port 8000) dan PC Agent (port 8765) dijalankan di background."
