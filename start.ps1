<#
.SYNOPSIS
  Starts Communifi: FastAPI backend, Vite web dev server, and React Native Metro
  (optionally building/launching the Android app). Each service opens in its own window.

.EXAMPLE
  .\start.ps1               # backend + web + Metro
  .\start.ps1 -Android      # ...and build/install the app on the running emulator/device
  .\start.ps1 -NoMobile     # backend + web only
  .\start.ps1 -Rebuild      # force reinstall of dependencies and rebuild web/dist
#>
param(
  [switch]$Android,
  [switch]$NoMobile,
  [switch]$Rebuild
)

$ErrorActionPreference = 'Stop'
$Root    = $PSScriptRoot
$Backend = Join-Path $Root 'backend'
$Web     = Join-Path $Root 'web'
$App     = Join-Path $Root 'app'

function Step($msg) { Write-Host "==> $msg" -ForegroundColor Cyan }
function Fail($msg) { Write-Host "ERROR: $msg" -ForegroundColor Red; exit 1 }
function Need($cmd, $hint) { if (-not (Get-Command $cmd -ErrorAction SilentlyContinue)) { Fail "'$cmd' not found. $hint" } }

# --- Prerequisites ---------------------------------------------------------
Step 'Checking prerequisites'
Need python 'Install Python 3.11+ from https://www.python.org/downloads/ (tick "Add to PATH").'
Need node   'Install Node.js 22.11+ from https://nodejs.org/.'
Need npm    'npm ships with Node.js.'

# --- Backend ---------------------------------------------------------------
$envFile = Join-Path $Backend '.env'
if (-not (Test-Path $envFile)) {
  Copy-Item (Join-Path $Backend '.env.example') $envFile
  Fail "Created backend\.env from .env.example. Fill in your keys (see README), then re-run."
}

$venvPy = Join-Path $Backend '.venv\Scripts\python.exe'
if (-not (Test-Path $venvPy)) {
  Step 'Creating Python virtual environment'
  python -m venv (Join-Path $Backend '.venv')
  $Rebuild = $true
}
if ($Rebuild -or -not (Test-Path (Join-Path $Backend '.venv\Lib\site-packages\fastapi'))) {
  Step 'Installing backend dependencies'
  & $venvPy -m pip install -q -r (Join-Path $Backend 'requirements.txt')
  if ($LASTEXITCODE) { Fail 'pip install failed' }
}

# --- Web -------------------------------------------------------------------
if ($Rebuild -or -not (Test-Path (Join-Path $Web 'node_modules'))) {
  Step 'Installing web dependencies'
  Push-Location $Web; npm install; $c = $LASTEXITCODE; Pop-Location
  if ($c) { Fail 'npm install (web) failed' }
}
# The backend mounts web/dist at /app and will not start without it.
if ($Rebuild -or -not (Test-Path (Join-Path $Web 'dist\index.html'))) {
  Step 'Building web UI (web/dist)'
  Push-Location $Web; npm run build; $c = $LASTEXITCODE; Pop-Location
  if ($c) { Fail 'npm run build (web) failed' }
}

# --- Mobile app deps -------------------------------------------------------
if (-not $NoMobile -and ($Rebuild -or -not (Test-Path (Join-Path $App 'node_modules')))) {
  Step 'Installing mobile app dependencies'
  Push-Location $App; npm install; $c = $LASTEXITCODE; Pop-Location
  if ($c) { Fail 'npm install (app) failed' }
}

# --- Launch ----------------------------------------------------------------
function Launch($title, $dir, $cmd) {
  $script = "`$Host.UI.RawUI.WindowTitle = 'Communifi - $title'; Set-Location '$dir'; $cmd"
  Start-Process powershell -ArgumentList '-NoExit', '-ExecutionPolicy', 'Bypass', '-Command', $script | Out-Null
  Write-Host "    started: $title" -ForegroundColor Green
}

Step 'Starting services'
Launch 'Backend :8000' $Backend "& '$venvPy' -m uvicorn main:app --host 0.0.0.0 --port 8000 --reload"
Launch 'Web :5173'     $Web     'npm run dev'

if (-not $NoMobile) {
  # App.js points at http://localhost:5173 / :8000, so forward those ports into the emulator/device.
  if (Get-Command adb -ErrorAction SilentlyContinue) {
    $devices = (adb devices) -match "`tdevice$"
    if ($devices) {
      adb reverse tcp:5173 tcp:5173 | Out-Null
      adb reverse tcp:8000 tcp:8000 | Out-Null
      adb reverse tcp:8081 tcp:8081 | Out-Null
      Write-Host '    adb reverse set for ports 5173, 8000, 8081' -ForegroundColor Green
    } else {
      Write-Host '    No Android device/emulator connected; skipping adb reverse. Start one and re-run with -Android.' -ForegroundColor Yellow
    }
  } else {
    Write-Host "    'adb' not on PATH; add %LOCALAPPDATA%\Android\Sdk\platform-tools to PATH." -ForegroundColor Yellow
  }

  Launch 'Metro :8081' $App 'npm start'
  if ($Android) {
    Start-Sleep -Seconds 3
    Launch 'Android build' $App 'npm run android -- --no-packager'
  }
}

Write-Host ''
Write-Host 'Communifi is starting:' -ForegroundColor Cyan
Write-Host '  API + docs     http://localhost:8000/docs'
Write-Host '  Web (built)    http://localhost:8000/'
Write-Host '  Web (hot dev)  http://localhost:5173/app/'
if (-not $NoMobile) { Write-Host '  Metro          http://localhost:8081' }
Write-Host 'Close the service windows (or Ctrl+C in each) to stop.'
