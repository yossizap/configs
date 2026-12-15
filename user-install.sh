#!/usr/bin/env bash
set -euo pipefail

skills_dir="${ENGINEERING_SKILLS_DIR:-$HOME/.local/share/engineering-skills}"
skills_url="${ENGINEERING_SKILLS_URL:-https://github.com/yossizap/skills.git}"
skills_ref="${ENGINEERING_SKILLS_REF:-v0.2.0}"

if [ ! -d "$skills_dir/.git" ]; then
    git clone --depth 1 --branch "$skills_ref" "$skills_url" "$skills_dir"
fi
if [ "$(git -C "$skills_dir" rev-parse HEAD)" != "$(git -C "$skills_dir" rev-parse "$skills_ref^{commit}")" ]; then
    git -C "$skills_dir" fetch --depth 1 origin "$skills_ref"
    git -C "$skills_dir" checkout --detach FETCH_HEAD
fi
python3 "$skills_dir/scripts/install.py" --host all --profiles
python3 "$skills_dir/scripts/install-routing.py" --host all
