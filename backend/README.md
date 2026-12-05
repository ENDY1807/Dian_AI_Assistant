# DIAN Backend (FastAPI)

## Setup & Run
```powershell
cd backend
python -m venv .venv
.venv\Scripts\activate
pip install -r requirements.txt
copy .env.example .env
uvicorn app.main:app --host 0.0.0.0 --port 8000
```

## Run Tests
```powershell
pytest
```
