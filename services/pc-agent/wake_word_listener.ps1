param(
    [string]$CoreUrl = "http://127.0.0.1:8000",
    [string]$UiUrl = "http://localhost:1420"
)

$ErrorActionPreference = "Continue"
Add-Type -AssemblyName System.Speech

$RepoRoot = (Resolve-Path (Join-Path $PSScriptRoot "..\..")).Path
$CoreDir = Join-Path $RepoRoot "services\core"
$DesktopDir = Join-Path $RepoRoot "apps\desktop"

$synth = New-Object System.Speech.Synthesis.SpeechSynthesizer
$synth.Rate = 0

function Ensure-DianRunning {
    $coreUp = $false
    try {
        $resp = Invoke-RestMethod -Uri "$CoreUrl/api/v1/health/live" -TimeoutSec 2
        if ($resp.status -eq "alive") { $coreUp = $true }
    } catch {}

    if (-not $coreUp) {
        Write-Host "[DIAN] Starting DIAN AI Core..." -ForegroundColor Cyan
        $uvicornExe = Join-Path $CoreDir ".venv\Scripts\uvicorn.exe"
        Start-Process -FilePath $uvicornExe -ArgumentList "app.main:app --host 127.0.0.1 --port 8000" -WorkingDirectory $CoreDir -WindowStyle Minimized
        Start-Sleep -Seconds 2
    }

    $uiUp = $false
    try {
        $uiResp = Invoke-WebRequest -Uri $UiUrl -UseBasicParsing -TimeoutSec 2
        if ($uiResp.StatusCode -eq 200) { $uiUp = $true }
    } catch {}

    if (-not $uiUp) {
        Write-Host "[DIAN] Starting DIAN AI Desktop UI..." -ForegroundColor Cyan
        Start-Process -FilePath "cmd.exe" -ArgumentList "/c npm run dev" -WorkingDirectory $DesktopDir -WindowStyle Minimized
        Start-Sleep -Seconds 2
    }
}

$recognizer = New-Object System.Speech.Recognition.SpeechRecognitionEngine
$choices = New-Object System.Speech.Recognition.Choices
$choices.Add([string[]]@("Dian wake up", "Hey Dian", "Dian sleep"))

$gb = New-Object System.Speech.Recognition.GrammarBuilder
$gb.Append($choices)
$grammar = New-Object System.Speech.Recognition.Grammar($gb)
$recognizer.LoadGrammar($grammar)

try {
    $recognizer.SetInputToDefaultAudioDevice()
} catch {
    Write-Host "[ERROR] No default microphone detected. Please connect/enable a microphone and try again." -ForegroundColor Red
    exit 1
}

Write-Host "=====================================================" -ForegroundColor Cyan
Write-Host " DIAN AI Wake-Word Listener Active" -ForegroundColor Cyan
Write-Host " Say: 'Dian wake up' to start/wake DIAN AI" -ForegroundColor Green
Write-Host " Press Ctrl+C to stop." -ForegroundColor DarkGray
Write-Host "=====================================================" -ForegroundColor Cyan

while ($true) {
    $result = $recognizer.Recognize()
    if ($null -eq $result) { continue }

    $text = $result.Text
    $conf = [math]::Round($result.Confidence, 2)
    Write-Host "[Heard] '$text' (confidence: $conf)" -ForegroundColor DarkGray

    if ($conf -lt 0.50) { continue }

    if ($text -eq "Dian wake up" -or $text -eq "Hey Dian") {
        Write-Host "[DIAN] Wake word detected! Waking DIAN AI..." -ForegroundColor Green
        Ensure-DianRunning
        try {
            $body = @{ state = "listening"; continuous_mode = $true } | ConvertTo-Json
            Invoke-RestMethod -Uri "$CoreUrl/api/v1/voice/state" -Method Post -ContentType "application/json" -Body $body | Out-Null
        } catch {}
        $synth.Speak("DIAN AI is awake and listening.")
        Start-Process $UiUrl
    } elseif ($text -eq "Dian sleep") {
        Write-Host "[DIAN] Going to idle state." -ForegroundColor Yellow
        try {
            $body = @{ state = "idle"; continuous_mode = $false } | ConvertTo-Json
            Invoke-RestMethod -Uri "$CoreUrl/api/v1/voice/state" -Method Post -ContentType "application/json" -Body $body | Out-Null
        } catch {}
        $synth.Speak("DIAN AI standing by.")
    }
}
