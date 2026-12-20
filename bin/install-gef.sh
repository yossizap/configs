#!/usr/bin/env bash
# Install an opt-in GEF launcher without changing ~/.gdbinit.
set -euo pipefail

if [[ $# -ne 2 || ( $2 != true && $2 != false ) ]]; then
    printf 'Usage: %s SOURCE_ROOT OFFLINE_MODE(true|false)\n' "$0" >&2
    exit 2
fi

source_root=$1
offline_mode=$2
gef_commit=1b6f46a0054eb2600919ffde4d930319452d9fe4 # GEF 2024.06
gef_sha256=12881b1d42fb490ca72896099daf5c128c7c7382be0779c8f8f7db3a9161ab6f
gef_url="https://raw.githubusercontent.com/hugsy/gef/${gef_commit}/gef.py"
gef_dir="${HOME}/.local/share/gef"
bin_dir="${HOME}/.local/bin"
gef_file="${gef_dir}/gef.py"
launcher="${bin_dir}/gdb-gef"

if [[ $offline_mode == true ]]; then
    candidate="${source_root}/gef.py"
    if [[ ! -f $candidate ]]; then
        printf 'Missing offline GEF source: %s\n' "$candidate" >&2
        exit 1
    fi
else
    candidate=$(mktemp)
    trap 'rm -f -- "$candidate"' EXIT
    curl --fail --location --silent --show-error --retry 2 --connect-timeout 10 \
        --max-time 60 --output "$candidate" "$gef_url"
fi

actual_sha256=$(sha256sum -- "$candidate")
actual_sha256=${actual_sha256%% *}
if [[ $actual_sha256 != "$gef_sha256" ]]; then
    printf 'GEF checksum mismatch: expected %s, got %s\n' "$gef_sha256" "$actual_sha256" >&2
    exit 1
fi

mkdir -p -- "$gef_dir" "$bin_dir"
tmp_gef=$(mktemp "${gef_dir}/.gef.py.XXXXXXXX")
tmp_launcher=$(mktemp "${bin_dir}/.gdb-gef.XXXXXXXX")
cleanup() {
    rm -f -- "$tmp_gef" "$tmp_launcher"
    if [[ $offline_mode == false ]]; then rm -f -- "$candidate"; fi
}
trap cleanup EXIT

install -m 0644 -- "$candidate" "$tmp_gef"
cat > "$tmp_launcher" <<'LAUNCHER'
#!/usr/bin/env bash
set -euo pipefail
gef_file="${HOME}/.local/share/gef/gef.py"
exec gdb --nx --quiet -ex "source ${gef_file}" "$@"
LAUNCHER
chmod 0755 "$tmp_launcher"
mv -f -- "$tmp_gef" "$gef_file"
mv -f -- "$tmp_launcher" "$launcher"
printf 'Installed GEF %s at %s; launch with %s\n' "$gef_commit" "$gef_file" "$launcher"
