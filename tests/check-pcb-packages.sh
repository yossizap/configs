#!/usr/bin/env bash
# Run inside the all-packages smoke container.
set -euo pipefail
for tool in kicad kicad-cli gerbv ngspice pdfinfo kcachegrind dot clangd clang-tidy clang-format zuban; do
    command -v "$tool"
done
dpkg-query -W kicad kicad-symbols kicad-footprints kicad-templates kicad-packages3d
du -sh /usr/share/kicad/*
if ! command -v freecad; then echo "FreeCAD unavailable"; fi
if ! command -v perf; then echo "No host perf command"; fi
kicad-cli version
python3 - <<'PY'
from pathlib import Path
import pcbnew
print("pcbnew", pcbnew.GetBuildVersion())
root = Path('/usr/share/kicad')
for suffix in ('kicad_sym', 'kicad_mod', 'step', 'wrl'):
    files = list(root.rglob('*.' + suffix))
    print(suffix, len(files))
    assert files and files[0].stat().st_size
board = pcbnew.BOARD()
pcbnew.SaveBoard('/tmp/check.kicad_pcb', board)
PY
if kicad-cli pcb --help 2>&1 | grep -qw drc; then
    kicad-cli pcb drc -o /tmp/check.rpt /tmp/check.kicad_pcb
else
    echo "CLI lacks pcb drc. Checking the native pcbnew report API."
    python3 - <<'PYTHON'
import pcbnew
board = pcbnew.LoadBoard('/tmp/check.kicad_pcb')
assert pcbnew.WriteDRCReport(board, '/tmp/check.rpt', pcbnew.EDA_UNITS_MILLIMETRES, True)
PYTHON
fi
test -s /tmp/check.rpt
dpkg --audit
