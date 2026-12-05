#!/usr/bin/env bash
# One command: rebuilds every output from data/raw/*.csv
set -euo pipefail
cd "$(dirname "$0")"
PY=python3
if ! $PY -c "import duckdb" 2>/dev/null; then
  $PY -m venv .venv
  .venv/bin/pip install -q -r requirements.txt
  PY=.venv/bin/python
fi
$PY run.py
