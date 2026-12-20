#!/usr/bin/env bash
set -euo pipefail

conda_root="${1:?Usage: lock-base-pip.sh CONDA_ROOT}"
base_python="$conda_root/bin/python"
if [ ! -x "$base_python" ] || [ ! -x "$conda_root/bin/conda" ]; then
    echo "Conda base is missing at $conda_root" >&2
    exit 1
fi
if ! "$base_python" -m pip install --help | grep -q -- '--break-system-packages'; then
    echo "The base pip does not support --break-system-packages" >&2
    exit 1
fi
stdlib="$("$base_python" -c 'import sysconfig; print(sysconfig.get_path("stdlib"))')"
case "$stdlib" in
    "$conda_root"/lib/python*) ;;
    *) echo "Refusing to lock an unexpected Python prefix: $stdlib" >&2; exit 1 ;;
esac
cat > "$stdlib/EXTERNALLY-MANAGED" <<'EOF'
[externally-managed]
Error=This Conda base is managed by configs. Install project packages in a named environment. To update the selected base tool groups, rerun the configs installer. For an intentional one-off base change, use pip --break-system-packages.
EOF
printf 'Locked ordinary pip installs in %s\n' "$stdlib"
