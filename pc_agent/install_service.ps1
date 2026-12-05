# Register DIAN PC Agent to auto-start in your interactive Windows desktop session
$AgentDir = Split-Path -Parent $MyInvocation.MyCommand.Path
$PythonExe = Join-Path $AgentDir ".venv\Scripts\python.exe"
$TaskName = "DIAN_PC_Agent"

if (!(Test-Path $PythonExe)) {
    Write-Error "Virtual environment not found at $PythonExe."
    exit 1
}

$Action = New-ScheduledTaskAction -Execute $PythonExe -Argument "-m uvicorn agent.main:app --host 0.0.0.0 --port 8765" -WorkingDirectory $AgentDir
$Trigger = New-ScheduledTaskTrigger -AtLogOn -User $env:USERNAME
$Principal = New-ScheduledTaskPrincipal -UserId $env:USERNAME -LogonType Interactive -RunLevel Highest
Register-ScheduledTask -TaskName $TaskName -Action $Action -Trigger $Trigger -Principal $Principal -Force
Write-Output "Scheduled task '$TaskName' registered for interactive desktop user '$env:USERNAME'."
