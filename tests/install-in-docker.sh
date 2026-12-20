#!/usr/bin/env bash
set -euo pipefail

ubuntu_version="${1:?usage: $0 UBUNTU_VERSION}"
case "$ubuntu_version" in
    22.04 | 24.04 | 26.04) ;;
    *)
        echo "Unsupported Ubuntu test version: $ubuntu_version" >&2
        exit 2
        ;;
esac

repo_dir="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"

# Exercise the full search bundle once on a host with native scip-clang support.
search=false
if [ "$ubuntu_version" = 24.04 ]; then search=true; fi
# The continued lines belong to the script passed to the container shell.
# shellcheck disable=SC1004
docker run --rm \
    --env "TEST_SEARCH=$search" \
    --volume "$repo_dir:/source:ro" \
    "ubuntu:$ubuntu_version" \
    bash -euxo pipefail -c '
        export DEBIAN_FRONTEND=noninteractive
        apt-get update
        apt-get install -y --no-install-recommends ca-certificates rsync
        cp -a /source /tmp/configs
        cd /tmp/configs
        cp install-config.json /tmp/smoke.json
        if [ "$TEST_SEARCH" = true ]; then
            sed -i "s/\"yocto\": true/\"yocto\": false/" /tmp/smoke.json
            if bash install.sh --config /tmp/smoke.json --dry-run | grep -x yocto; then exit 1; fi
        fi
        env \
            VIM_FROM_SOURCE=false \
            TMUX_FROM_SOURCE=false \
            INSTALL_VIM_PLUGINS=false \
            INSTALL_OH_MY_ZSH=false \
            INSTALL_CODE_SEARCH="$TEST_SEARCH" \
            INSTALL_NVM="$TEST_SEARCH" \
            INSTALL_COMPLETION_TOOLS=false \
            INSTALL_DOCKER=false \
            INSTALL_CONDA=false \
            INSTALL_NERD_FONT=false \
            CONFIGURE_TERMINAL_FONT=false \
            CHANGE_DEFAULT_SHELL=true \
            ./install.sh --config /tmp/smoke.json
        export PATH="$HOME/.local/bin:$PATH"
        if [ "$TEST_SEARCH" = false ]; then
            for tool in chrpath cpio diffstat makeinfo; do command -v "$tool"; done
        fi
        for tool in clang bear ccache ninja cppcheck shellcheck lcov ruff mypy yamllint gcovr gdb abidiff cg_annotate callgrind_annotate; do
            command -v "$tool"
        done
        valgrind --tool=cachegrind --version
        if [ "$TEST_SEARCH" = true ]; then
            bash install.sh --step hardware
            for tool in iverilog verilator yosys gtkwave dtc; do command -v "$tool"; done
            bash install.sh --step gef
            gdb-gef -batch -ex "help gef" | grep -i gef
            bash install.sh --step pcb-review
            "$HOME/.local/share/configs/venvs/pcb-review/bin/python" -c "import pymupdf, xlrd, matplotlib, skrf, OCP"
        fi
        test "$(git -C /root/.local/share/engineering-skills rev-parse HEAD)" = "$(jq -r .settings.ENGINEERING_SKILLS_REF install-config.json)"
        test -r /root/.codex/skills/build-project-index/scripts/query_scip.py
        test -r /root/.codex/skills/verify-pcb-routing-evidence/scripts/route_report.py
        test "$(getent passwd root | cut -d: -f7)" = "$(command -v zsh)"
        test -r /root/.config/configs/nvm-env.sh
        test -r /root/.local/share/engineering-skills/plugins/engineering-methods/skills/run-reproducible-benchmark/SKILL.md
        test -L /root/.codex/skills/run-reproducible-benchmark
        test -L /root/.config/opencode/skills/run-reproducible-benchmark
        test -L /root/.omp/agent/skills/run-reproducible-benchmark
        test -L /root/.claude/skills/run-reproducible-benchmark
        if [ "$TEST_SEARCH" = true ]; then
            export PATH="$HOME/.local/bin:$PATH"
            export NVM_DIR="$HOME/.nvm"
            set +u
            . "$NVM_DIR/nvm.sh"
            set -u
            OFFLINE_MODE=true bash install.sh --step code-search
            command -v zoekt
            command -v zoekt-git-index
            scip --version
            scip-clang --version
            scip-python --version
            scip-typescript --version
            codegraph --version
        fi
        command -v vim
        command -v tmux
        command -v fzf
        command -v batcat
        bash -n .bashrc install.sh
        zsh -n .zshrc
        python3 -m unittest discover -s tests -q
        tmux -f .tmux.conf start-server
        vim -Nu .vimrc -n -es +qa
    '
