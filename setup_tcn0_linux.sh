#!/usr/bin/env bash
set -euo pipefail
PROJECT_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ENV_PATH="$PROJECT_ROOT/TCN0"
if command -v python3.10 >/dev/null 2>&1; then
    PYTHON_BIN=python3.10
else
    PYTHON_BIN=python3
fi
"$PYTHON_BIN" -m venv "$ENV_PATH"
"$ENV_PATH/bin/python" -m pip install --upgrade pip
"$ENV_PATH/bin/python" -m pip install -r "$PROJECT_ROOT/requirements.txt"
"$ENV_PATH/bin/python" "$PROJECT_ROOT/python/check_environment.py"
echo "TCN0 is ready: $ENV_PATH/bin/python"
