# DIAN PC Agent (Windows 11 — Dell OptiPlex 3080)

## Setup
```powershell
cd pc_agent
python -m venv .venv
.venv\Scripts\activate
pip install -r requirements.txt
copy .env.example .env
# Edit .env dan isi PC_AGENT_TOKEN
uvicorn agent.main:app --host 0.0.0.0 --port 8765
```

## Auto-Start di Windows 11 (Administrator PowerShell)
```powershell
.\install_service.ps1
```
