Set WshShell = CreateObject("WScript.Shell")
WshShell.CurrentDirectory = "D:\Coding\Ai Assistant\pc_agent"
WshShell.Run """D:\Coding\Ai Assistant\pc_agent\.venv\Scripts\pythonw.exe"" -m uvicorn agent.main:app --host 0.0.0.0 --port 8765", 0, False
