# Sets up the Insulink backend on Windows and runs the tests.
# Run it from the backend folder:
#   powershell -ExecutionPolicy Bypass -File .\setup_windows.ps1
# It is safe to run again: an existing .venv is reused and nothing is deleted.
$ErrorActionPreference = "Stop"
Set-Location $PSScriptRoot

function Test-Python($exe, $pyArgs) {
    # The pinned packages have ready-made Windows files for Python 3.11, 3.12 and 3.13.
    if (-not (Get-Command $exe -ErrorAction SilentlyContinue)) { return $false }
    $old = $ErrorActionPreference
    $ErrorActionPreference = "Continue"
    & $exe @pyArgs -c "import sys; sys.exit(0 if (3, 11) <= sys.version_info[:2] <= (3, 13) else 1)" 2>$null | Out-Null
    $ok = ($LASTEXITCODE -eq 0)
    $ErrorActionPreference = $old
    return $ok
}

$venvPython = Join-Path $PSScriptRoot ".venv\Scripts\python.exe"

if (-not (Test-Path $venvPython)) {
    $found = $false
    foreach ($candidate in @(@("py", "-3.12"), @("py", "-3.13"), @("py", "-3.11"), @("python"))) {
        $exe = $candidate[0]
        $pyArgs = @($candidate | Select-Object -Skip 1)
        if (Test-Python $exe $pyArgs) { $found = $true; break }
    }
    if (-not $found) {
        Write-Host "Python 3.11, 3.12 or 3.13 was not found. Install 3.12 with:" -ForegroundColor Red
        Write-Host "  winget install Python.Python.3.12"
        Write-Host "Then close this window, open a new one and run this script again."
        exit 1
    }
    Write-Host "1/3 Creating the virtual environment (.venv) ..."
    & $exe @pyArgs -m venv .venv
    if ($LASTEXITCODE -ne 0) { Write-Host "Could not create .venv" -ForegroundColor Red; exit 1 }
} else {
    Write-Host "1/3 Using the existing virtual environment (.venv)"
}

Write-Host "2/3 Installing the packages ..."
& $venvPython -m pip install --disable-pip-version-check -r requirements.txt
if ($LASTEXITCODE -ne 0) { Write-Host "Package installation failed (see the message above)." -ForegroundColor Red; exit 1 }

Write-Host "3/3 Running the tests ..."
& $venvPython -m pytest -q
if ($LASTEXITCODE -ne 0) { Write-Host "Some tests failed (see above)." -ForegroundColor Red; exit 1 }

Write-Host "Ready. Start the server with:" -ForegroundColor Green
Write-Host "  .\.venv\Scripts\python.exe -m uvicorn app.main:app --reload"
