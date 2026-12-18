#!/usr/bin/env bash
set -euo pipefail

skills_dir="${ENGINEERING_SKILLS_DIR:-$HOME/.local/share/engineering-skills}"
skills_url="${ENGINEERING_SKILLS_URL:-https://github.com/yossizap/skills.git}"
skills_ref="${ENGINEERING_SKILLS_REF:-v0.3.0}"

if [ ! -d "$skills_dir/.git" ]; then
    git clone --depth 1 --branch "$skills_ref" "$skills_url" "$skills_dir"
fi
if ! target=$(git -C "$skills_dir" rev-parse --verify --quiet "$skills_ref^{commit}"); then
    case "$skills_ref" in
        v[0-9]*) git -C "$skills_dir" fetch --depth 1 origin "refs/tags/$skills_ref:refs/tags/$skills_ref" ;;
        *) git -C "$skills_dir" fetch --depth 1 origin "$skills_ref" ;;
    esac
    target=$(git -C "$skills_dir" rev-parse --verify 'FETCH_HEAD^{commit}')
fi
if [ "$(git -C "$skills_dir" rev-parse HEAD)" != "$target" ]; then
    git -C "$skills_dir" checkout --detach "$target"
fi
python3 "$skills_dir/scripts/install.py" --host all --profiles
python3 "$skills_dir/scripts/install-routing.py" --host all
