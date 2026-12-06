# Register DIAN PC Agent to auto-start in your interactive Windows desktop session
$AgentDir = Split-Path -Parent $MyInvocation.MyCommand.Path
$PythonExe = Join-Path $AgentDir ".venv\Scripts\pythonw.exe"
$TaskName = "DIAN_PC_Agent"

if (!(Test-Path $PythonExe)) {
    Write-Error "Virtual environment not found at $PythonExe."
    exit 1
}

$Action = New-ScheduledTaskAction -Execute $PythonExe -Argument "run_agent.py" -WorkingDirectory $AgentDir
$Trigger = New-ScheduledTaskTrigger -AtLogOn -User $env:USERNAME
$Principal = New-ScheduledTaskPrincipal -UserId $env:USERNAME -LogonType Interactive -RunLevel Limited
Register-ScheduledTask -TaskName $TaskName -Action $Action -Trigger $Trigger -Principal $Principal -Force
Write-Output "Scheduled task '$TaskName' registered for interactive desktop user '$env:USERNAME'."
