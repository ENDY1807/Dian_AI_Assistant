Set WshShell = CreateObject("WScript.Shell")
WshShell.CurrentDirectory = "D:\Coding\Ai Assistant\pc_agent"
WshShell.Run """D:\Coding\Ai Assistant\pc_agent\.venv\Scripts\pythonw.exe"" run_agent.py", 0, False
