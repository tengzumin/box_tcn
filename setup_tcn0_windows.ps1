$ErrorActionPreference = "Stop"
$ProjectRoot = Split-Path -Parent $MyInvocation.MyCommand.Path
$EnvPath = Join-Path $ProjectRoot "TCN0"

if (Test-Path (Join-Path $EnvPath "python.exe")) {
    Write-Host "TCN0 already exists: $EnvPath"
} elseif (Get-Command conda -ErrorAction SilentlyContinue) {
    conda create --prefix $EnvPath python=3.10 -y
} elseif (Get-Command py -ErrorAction SilentlyContinue) {
    py -3.10 -m venv $EnvPath
} else {
    throw "Python 3.10 was not found. Install Python 3.10 or Miniconda first."
}

$PythonExe = Join-Path $EnvPath "python.exe"
if (-not (Test-Path $PythonExe)) {
    $PythonExe = Join-Path $EnvPath "Scripts\python.exe"
}
& $PythonExe -m pip install --upgrade pip
& $PythonExe -m pip install -r (Join-Path $ProjectRoot "requirements.txt")
& $PythonExe (Join-Path $ProjectRoot "python\check_environment.py")
Write-Host "TCN0 is ready: $PythonExe"
