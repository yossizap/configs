#!/usr/bin/env bash
set -euo pipefail

conda_root="${CONDA_DIR:-$HOME/miniconda3}"
snapshot_root="${XDG_STATE_HOME:-$HOME/.local/state}/configs/conda-snapshots"
if [ ! -x "$conda_root/bin/conda" ] || [ ! -x "$conda_root/bin/python" ]; then
    echo "Missing Conda base at $conda_root" >&2
    exit 1
fi
mkdir -p "$snapshot_root"
snapshot_dir="$(mktemp -d "$snapshot_root/base-$(date -u +%Y%m%dT%H%M%SZ)-XXXXXX")"
"$conda_root/bin/conda" list --prefix "$conda_root" --explicit > "$snapshot_dir/conda-explicit.txt"
"$conda_root/bin/conda" list --prefix "$conda_root" --json > "$snapshot_dir/packages.json"
"$conda_root/bin/python" - "$snapshot_dir/packages.json" > "$snapshot_dir/pip-packages.txt" <<'PY'
import json
import sys

with open(sys.argv[1], encoding='utf-8') as stream:
    packages = json.load(stream)
for package in sorted(packages, key=lambda item: item['name'].lower()):
    if package.get('channel') == 'pypi':
        print(f"{package['name']}=={package['version']}")
PY
"$conda_root/bin/python" --version > "$snapshot_dir/python-version.txt" 2>&1
"$conda_root/bin/conda" --version > "$snapshot_dir/conda-version.txt" 2>&1
printf '%s\n' "$snapshot_dir"
