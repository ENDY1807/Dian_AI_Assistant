# Register DIAN PC Agent to run automatically at Windows startup
$AgentDir = Split-Path -Parent $MyInvocation.MyCommand.Path
$PythonExe = Join-Path $AgentDir ".venv\Scripts\python.exe"
$TaskName = "DIAN_PC_Agent"

if (!(Test-Path $PythonExe)) {
    Write-Error "Virtual environment not found at $PythonExe. Run 'python -m venv .venv' and install requirements first."
    exit 1
}

$Action = New-ScheduledTaskAction -Execute $PythonExe -Argument "-m uvicorn agent.main:app --host 0.0.0.0 --port 8765" -WorkingDirectory $AgentDir
$Trigger = New-ScheduledTaskTrigger -AtStartup
$Principal = New-ScheduledTaskPrincipal -UserId "SYSTEM" -LogonType ServiceAccount -RunLevel Highest
Register-ScheduledTask -TaskName $TaskName -Action $Action -Trigger $Trigger -Principal $Principal -Force
Write-Output "Scheduled task '$TaskName' registered successfully."
