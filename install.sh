#!/usr/bin/env bash
set -euo pipefail

REPO_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
CONFIG_FILE="$REPO_DIR/install-config.json"
INSTALL_MODE=auto
SELECTED_STEP=
while [ "$#" -gt 0 ]; do
    case "$1" in
        --config) CONFIG_FILE="$2"; shift 2 ;;
        --tui) INSTALL_MODE=tui; shift ;;
        --all) INSTALL_MODE=all; shift ;;
        --step) SELECTED_STEP="$2"; INSTALL_MODE=step; shift 2 ;;
        --list-steps) INSTALL_MODE=list; shift ;;
        --dry-run) INSTALL_MODE=dry-run; shift ;;
        --help)
            echo "Usage: bash install.sh [--config FILE] [--tui | --all | --step NAME | --list-steps | --dry-run]"
            exit 0 ;;
        *) echo "Unknown option: $1" >&2; exit 2 ;;
    esac
done

if [ "$INSTALL_MODE" = auto ] && [ -t 0 ] && [ -t 1 ]; then
    INSTALL_MODE=tui
fi
if [ "$INSTALL_MODE" = tui ]; then
    if [ ! -t 0 ] || [ ! -t 1 ]; then
        echo "The TUI requires a terminal." >&2
        exit 2
    fi
    if [ "$(id -u)" -ne 0 ]; then
        sudo -v
        BOOTSTRAP_SUDO=sudo
    else
        BOOTSTRAP_SUDO=
    fi
    if ! command -v python3 >/dev/null 2>&1 || ! python3 -c 'import curses' >/dev/null 2>&1; then
        $BOOTSTRAP_SUDO apt-get update
        $BOOTSTRAP_SUDO env DEBIAN_FRONTEND=noninteractive apt-get install -y --no-install-recommends python3 libncursesw6
    fi
    python3 -c 'import curses' >/dev/null || { echo "Python curses support is required for the TUI." >&2; exit 1; }
    python3 "$REPO_DIR/bin/install-tui.py" "$CONFIG_FILE" || exit $?
    exec bash "$REPO_DIR/install.sh" --config "$CONFIG_FILE" --all
fi

if ! command -v python3 >/dev/null 2>&1; then
    if [ "$(id -u)" -ne 0 ]; then
        BOOTSTRAP_SUDO=sudo
    else
        BOOTSTRAP_SUDO=
    fi
    $BOOTSTRAP_SUDO apt-get update
    $BOOTSTRAP_SUDO env DEBIAN_FRONTEND=noninteractive apt-get install -y --no-install-recommends python3
fi
CONFIG_VALUES="$(mktemp)"
trap 'rm -f "$CONFIG_VALUES"' EXIT
python3 "$REPO_DIR/bin/install-config.py" shell "$CONFIG_FILE" "$REPO_DIR" > "$CONFIG_VALUES"
# shellcheck disable=SC1090
. "$CONFIG_VALUES"
INSTALL_USER="${INSTALL_USER:-${SUDO_USER:-$(id -un)}}"
CONDA_CHANNEL="${CONDA_CHANNEL%/}"
export REQUESTS_CA_BUNDLE

if command -v sudo >/dev/null 2>&1 && [ "$(id -u)" -ne 0 ]; then
    SUDO=sudo
else
    SUDO=
fi

is_wsl() {
    grep -qiE '(microsoft|wsl)' /proc/version 2>/dev/null ||
        grep -qiE '(microsoft|wsl)' /proc/sys/kernel/osrelease 2>/dev/null
}

set_wsl_conf_value() {
    local section="$1"
    local key="$2"
    local value="$3"
    local tmp

    tmp="$(mktemp)"
    if [ -f /etc/wsl.conf ]; then
        awk -v section="$section" -v key="$key" -v value="$value" '
            BEGIN {
                in_section = 0
                section_seen = 0
                key_set = 0
            }
            /^[[:space:]]*\[/ {
                if (in_section && !key_set) {
                    print key " = " value
                    key_set = 1
                }
                in_section = ($0 == "[" section "]")
                if (in_section) {
                    section_seen = 1
                    key_set = 0
                }
            }
            {
                if (in_section && $0 ~ "^[[:space:]]*" key "[[:space:]]*=") {
                    print key " = " value
                    key_set = 1
                    next
                }
                print
            }
            END {
                if (!section_seen) {
                    print ""
                    print "[" section "]"
                    print key " = " value
                } else if (in_section && !key_set) {
                    print key " = " value
                }
            }
        ' /etc/wsl.conf > "$tmp"
    else
        {
            printf '[%s]\n' "$section"
            printf '%s = %s\n' "$key" "$value"
        } > "$tmp"
    fi

    $SUDO install -m 0644 "$tmp" /etc/wsl.conf
    rm -f "$tmp"
}

configure_wsl() {
    local usbip_path
    local windows_profile
    local windows_workspace

    if ! is_wsl; then
        return
    fi

    echo "Configuring WSL integration..."
    apt_install_available linux-tools-virtual hwdata usbutils systemd systemd-sysv
    if [ -f /etc/wsl.conf ] && [ ! -e /etc/wsl.conf.bak ]; then
        $SUDO cp -a /etc/wsl.conf /etc/wsl.conf.bak
    fi

    if ! command -v usbip >/dev/null 2>&1; then
        usbip_path="$(find /usr/lib/linux-tools -path '*/usbip' -type f 2>/dev/null | sort -V | tail -n 1 || true)"
        if [ -n "$usbip_path" ]; then
            $SUDO update-alternatives --install /usr/local/bin/usbip usbip "$usbip_path" 20
        else
            echo "usbip command not found; install linux-tools-virtual manually if this Ubuntu release does not provide it."
        fi
    fi

    set_wsl_conf_value boot systemd true
    set_wsl_conf_value user default "$INSTALL_USER"
    set_wsl_conf_value automount enabled true
    set_wsl_conf_value automount root /mnt/
    set_wsl_conf_value automount options '"metadata,umask=022,fmask=011,case=dir"'
    set_wsl_conf_value automount mountFsTab true
    set_wsl_conf_value network generateHosts true
    set_wsl_conf_value network generateResolvConf true
    set_wsl_conf_value interop enabled true
    set_wsl_conf_value interop appendWindowsPath true
    set_wsl_conf_value time useWindowsTimezone true

    $SUDO systemctl enable ssh.service
    if [ "$(ps -p 1 -o comm=)" = systemd ]; then
        $SUDO systemctl restart ssh.service
    fi

    if command -v cmd.exe >/dev/null 2>&1 && command -v wslpath >/dev/null 2>&1; then
        windows_profile="$(cmd.exe /c '<nul set /p =%USERPROFILE%' 2>/dev/null | tr -d '\r')"
        windows_profile="$(wslpath -u "$windows_profile" 2>/dev/null || true)"
        if [ -n "$windows_profile" ] && [ -d "$windows_profile" ]; then
            windows_workspace="$windows_profile/workspace"
            mkdir -p "$windows_workspace"
            if [ ! -e "$HOME/windows-workspace" ] && [ ! -L "$HOME/windows-workspace" ]; then
                ln -s "$windows_workspace" "$HOME/windows-workspace"
            fi
            echo "Windows workspace: $HOME/windows-workspace"
        fi
    fi

    echo "WSL USB/IP Windows-side setup still needs PowerShell:"
    echo "  winget install --interactive --exact dorssel.usbipd-win"
    echo "  usbipd list"
    echo "  usbipd bind --busid <busid>"
    echo "  usbipd attach --wsl --busid <busid>"
    echo "Then restart WSL with: wsl --shutdown"
}

apt_install() {
    $SUDO env DEBIAN_FRONTEND=noninteractive \
        apt-get install -y --no-install-recommends "$@"
}

update_apt_lists() {
    if $SUDO apt-get update; then
        echo "Upgrading installed packages..."
        $SUDO env DEBIAN_FRONTEND=noninteractive apt-get upgrade -y
        return
    fi

    echo "apt-get update failed; continuing with the available package lists." >&2
}

apt_install_available() {
    local packages=()
    local package

    for package in "$@"; do
        if [ "$OFFLINE_MODE" = true ]; then
            packages+=("$package")
        elif apt-cache show "$package" >/dev/null 2>&1; then
            packages+=("$package")
        else
            echo "Package $package not found; skipping"
        fi
    done
    if [ "${#packages[@]}" -gt 0 ]; then
        apt_install "${packages[@]}"
    fi
}

ensure_en_us_utf8_locale() {
    if locale -a 2>/dev/null | grep -Eiq '^en_US\.utf-?8$'; then
        return
    fi

    echo "Generating en_US.UTF-8 locale..."
    if [ -f /etc/locale.gen ]; then
        $SUDO sed -i 's/^# *\(en_US.UTF-8 UTF-8\)/\1/' /etc/locale.gen
    fi
    if command -v locale-gen >/dev/null 2>&1; then
        $SUDO locale-gen en_US.UTF-8
    fi
    if command -v update-locale >/dev/null 2>&1; then
        $SUDO update-locale LANG=en_US.UTF-8
    fi
}

find_source_file() {
    local name="$1"

    [ -d "$SRC_ROOT" ] || return 1
    find "$SRC_ROOT" -type f -name "$name" -print -quit
}

install_config_file() {
    local source="$1"
    local dest="$2"

    mkdir -p "$(dirname "$dest")"
    if { [ -e "$dest" ] || [ -L "$dest" ]; } &&
        ! cmp -s "$source" "$dest" &&
        { [ ! -e "$dest.bak" ] && [ ! -L "$dest.bak" ]; }; then
        cp -a -- "$dest" "$dest.bak"
        echo "Backed up $dest to $dest.bak"
    fi
    rsync -ah -- "$source" "$dest"
}

normalize_repo_url() {
    local repo="$1"

    repo="${repo#https://github.com/}"
    repo="${repo#http://github.com/}"
    repo="${repo#git@github.com:}"
    printf '%s\n' "${repo%.git}"
}

find_source_checkout() {
    local repo="$1"
    local git_dir
    local checkout
    local remote

    [ -d "$SRC_ROOT" ] || return 1
    while IFS= read -r -d '' git_dir; do
        checkout="${git_dir%/.git}"
        remote="$(git -C "$checkout" remote get-url origin 2>/dev/null || true)"
        if [ "$(normalize_repo_url "$remote")" = "$(normalize_repo_url "$repo")" ]; then
            printf '%s\n' "$checkout"
            return
        fi
    done < <(find "$SRC_ROOT" -type d -name .git -print0)
    return 1
}

add_user_to_group() {
    local user="$1"
    local group="$2"

    if [ -z "$user" ] || ! id "$user" >/dev/null 2>&1; then
        return
    fi
    if ! getent group "$group" >/dev/null 2>&1; then
        return
    fi
    if id -nG "$user" | tr ' ' '\n' | grep -qx "$group"; then
        return
    fi
    echo "Adding $user to $group group"
    $SUDO usermod -aG "$group" "$user"
}

ask_yes_no() {
    local prompt="$1"
    local default_answer="$2"
    local reply
    local suffix

    if [ "$default_answer" = yes ]; then
        suffix="[Y/n]"
    else
        suffix="[y/N]"
    fi

    read -r -p "$prompt $suffix " reply
    case "${reply:-$default_answer}" in
        [Yy]|[Yy][Ee][Ss]) return 0 ;;
        *) return 1 ;;
    esac
}

should_run() {
    local setting="$1"
    local prompt="$2"
    local default_answer="$3"

    case "$setting" in
        true) return 0 ;;
        false) return 1 ;;
        prompt)
            if [ -t 0 ]; then
                ask_yes_no "$prompt" "$default_answer"
            elif [ "$default_answer" = yes ]; then
                echo "$prompt [non-interactive: yes]"
                return 0
            else
                echo "$prompt [non-interactive: no]"
                return 1
            fi
            ;;
        *)
            echo "Unsupported toggle value: $setting" >&2
            echo "Use true, false, or prompt." >&2
            exit 1
            ;;
    esac
}

clone_or_update() {
    local repo="$1"
    local dest="$2"
    local ref="$3"
    local name
    local owner
    local repo_path
    local offline_source

    repo_path="${repo#*github.com/}"
    repo_path="${repo_path%.git}"
    owner="${repo_path%%/*}"
    name="${repo_path##*/}"
    name="${name%.git}"
    if [ "$owner" = "$name" ]; then
        offline_source="$SRC_ROOT/$name"
    else
        offline_source="$SRC_ROOT/$owner-$name"
    fi
    if [ "$OFFLINE_MODE" = true ]; then
        offline_source="$(find_source_checkout "$repo" || printf '%s' "$offline_source")"
    fi

    if [ -d "$dest/.git" ]; then
        if [ "$OFFLINE_MODE" = true ]; then
            echo "Using offline checkout: $dest"
            return
        fi
        if [ -n "$(git -C "$dest" status --porcelain)" ]; then
            echo "Preserving modified checkout: $dest"
            return
        fi
        git -C "$dest" remote set-url origin "$repo" ||
            git -C "$dest" remote add origin "$repo"
        git -C "$dest" fetch --depth 1 origin "$ref" 2>/dev/null ||
            git -C "$dest" fetch --depth 1 origin
        if [ "$(git -C "$dest" rev-parse HEAD)" = "$(git -C "$dest" rev-parse 'FETCH_HEAD^{commit}')" ]; then
            echo "Using existing checkout: $dest"
        else
            git -C "$dest" checkout --detach FETCH_HEAD
        fi
    elif [ -e "$dest" ]; then
        echo "Source path exists and is not a git checkout: $dest" >&2
        exit 1
    elif [ "$OFFLINE_MODE" = true ]; then
        if [ -d "$offline_source/.git" ]; then
            mkdir -p "$(dirname "$dest")"
            git clone "$offline_source" "$dest"
        else
            echo "Missing offline Git checkout: $dest" >&2
            echo "Also checked: $offline_source" >&2
            exit 1
        fi
    else
        if [ "$ref" = master ]; then
            git clone --depth 1 "$repo" "$dest"
        else
            git clone --depth 1 --single-branch --branch "$ref" "$repo" "$dest" ||
                git clone --depth 1 "$repo" "$dest"
        fi
    fi
}

install_fzf() {
    local artifact
    local artifact_arch
    local download_url
    local tmp_dir

    case "$(uname -m)" in
        x86_64) artifact_arch=amd64 ;;
        aarch64 | arm64) artifact_arch=arm64 ;;
        *)
            echo "fzf is not supported on architecture $(uname -m)" >&2
            exit 1
            ;;
    esac

    if [ -x "$HOME/.local/bin/fzf" ]; then
        echo "fzf artifact already installed"
        return
    fi

    echo "Installing fzf release artifact..."
    artifact="$(find_source_file "fzf-*-linux_${artifact_arch}.tar.gz" || true)"
    tmp_dir="$(mktemp -d)"
    if [ -z "$artifact" ]; then
        if [ "$OFFLINE_MODE" = true ]; then
            echo "Offline fzf installation requires fzf-*-linux_${artifact_arch}.tar.gz in sources/" >&2
            exit 1
        fi
        download_url="https://github.com/junegunn/fzf/releases/download/v${FZF_VERSION}/fzf-${FZF_VERSION}-linux_${artifact_arch}.tar.gz"
        artifact="$tmp_dir/fzf.tar.gz"
        curl -fL "$download_url" -o "$artifact"
    fi

    tar -xzf "$artifact" -C "$tmp_dir"
    mkdir -p "$HOME/.local/bin"
    install -m 0755 "$tmp_dir/fzf" "$HOME/.local/bin/fzf"
    rm -rf "$tmp_dir"
}

install_nvm() {
    local node_bin

    echo "Installing nvm $NVM_REF..."
    clone_or_update https://github.com/nvm-sh/nvm.git "$NVM_SRC_DIR" "$NVM_REF"
    mkdir -p "$NVM_DIR"
    rsync -ah --exclude .git "$NVM_SRC_DIR/" "$NVM_DIR/"

    export NVM_DIR
    (
        set -eo pipefail
        set +u
        # shellcheck source=/dev/null
        . "$NVM_DIR/nvm.sh" --no-use
        if [ "$OFFLINE_MODE" = true ]; then
            if [ "$(nvm version 22)" = N/A ]; then
                echo "Offline nvm installation requires Node 22 in $NVM_DIR." >&2
                exit 1
            fi
        else
            node_dist_dir="$REPO_DIR/source/node-dist"
            if [ ! -f "$node_dist_dir/index.tab" ]; then
                node_dist_dir="$SRC_ROOT/node-dist"
            fi
            if [ -f "$node_dist_dir/index.tab" ]; then
                node_dist_port_file="$(mktemp)"
                python3 -u - "$node_dist_dir" > "$node_dist_port_file" <<'PY' &
import http.server
import sys

class Handler(http.server.SimpleHTTPRequestHandler):
    def __init__(self, *args, **kwargs):
        super().__init__(*args, directory=sys.argv[1], **kwargs)

    def log_message(self, *args):
        pass

with http.server.ThreadingHTTPServer(("127.0.0.1", 0), Handler) as server:
    print(server.server_port, flush=True)
    server.serve_forever()
PY
                node_dist_pid=$!
                trap 'kill "$node_dist_pid" 2>/dev/null || true; wait "$node_dist_pid" 2>/dev/null || true; rm -f "$node_dist_port_file"' EXIT
                for ((attempt = 0; attempt < 50; attempt++)); do
                    if read -r node_dist_port < "$node_dist_port_file"; then
                        break
                    fi
                    kill -0 "$node_dist_pid" 2>/dev/null || exit 1
                    sleep 0.1
                done
                [ -n "${node_dist_port:-}" ] || { echo "Node distribution server did not start." >&2; exit 1; }
                export NVM_NODEJS_ORG_MIRROR="http://127.0.0.1:$node_dist_port"
            fi
            nvm install 22
        fi
        nvm alias default 22
        nvm use --silent default
    )
    node_bin="$(
        set -eo pipefail
        set +u
        # shellcheck source=/dev/null
        . "$NVM_DIR/nvm.sh" --no-use
        nvm use --silent default >/dev/null
        printf '%s\n' "${NVM_BIN:?nvm did not select a Node binary}"
    )"
    export PATH="$node_bin:$PATH"
    hash -r
}

configure_shell_startup() {
    local profile
    mkdir -p "$HOME/.config/configs"
    # Persist custom NVM_DIR values for future sessions, with shell-safe quoting.
    printf 'export NVM_DIR=%q\n' "$NVM_DIR" > "$HOME/.config/configs/nvm-env.sh"

    # Bash reads only the first existing login profile, not necessarily .profile.
    profile="$HOME/.profile"
    if [ -f "$HOME/.bash_profile" ]; then
        profile="$HOME/.bash_profile"
    elif [ -f "$HOME/.bash_login" ]; then
        profile="$HOME/.bash_login"
    fi
    if ! grep -q '^# >>> configs bash login >>>$' "$profile" 2>/dev/null; then
        cat >> "$profile" <<'EOF'

# >>> configs bash login >>>
if [ -n "${BASH_VERSION:-}" ]; then
    case $- in
        *i*) [ ! -r "$HOME/.bashrc" ] || . "$HOME/.bashrc" ;;
    esac
fi
# <<< configs bash login <<<
EOF
    fi
}

configured_login_shell() {
    getent passwd "$INSTALL_USER" | cut -d: -f7
}

ensure_default_zsh() {
    local zsh_bin login_shell
    zsh_bin="$(command -v zsh)" || {
        echo "zsh is required as the default login shell, but is not installed." >&2
        return 1
    }
    login_shell="$(configured_login_shell)"
    if [ "${login_shell##*/}" != zsh ]; then
        if ! should_run "$CHANGE_DEFAULT_SHELL" "Make zsh the default login shell?" yes; then
            echo "Default login shell must be zsh; CHANGE_DEFAULT_SHELL prevented changing it." >&2
            return 1
        fi
        $SUDO chsh -s "$zsh_bin" "$INSTALL_USER" || {
            echo "Failed to set zsh as the default login shell for $INSTALL_USER." >&2
            return 1
        }
    fi
    login_shell="$(configured_login_shell)"
    if [ "${login_shell##*/}" != zsh ] || [ ! -x "$login_shell" ]; then
        echo "Default login shell for $INSTALL_USER is not an executable zsh: $login_shell" >&2
        return 1
    fi
    export SHELL="$login_shell"
}

refresh_default_shell() {
    local login_shell
    login_shell="$(configured_login_shell)"
    if [ "${login_shell##*/}" != zsh ] || [ ! -x "$login_shell" ]; then
        echo "Cannot refresh shell: default login shell must be an executable zsh." >&2
        return 1
    fi
    export SHELL="$login_shell"
    echo "Installation complete!"
    if [ -t 0 ] && [ -t 1 ]; then
        echo "Starting a fresh zsh login session..."
        exec "$login_shell" -il
    fi
    # Batch installs cannot replace their parent shell or open an interactive TTY.
    echo "Default shell verified as zsh; new terminal sessions will load the updated configuration."
}

install_zsh_plugins() {
    local custom_dir="${ZSH_CUSTOM:-$HOME/.oh-my-zsh/custom}"

    echo "Installing zsh plugins..."
    clone_or_update https://github.com/esc/conda-zsh-completion.git \
        "$CONDA_ZSH_COMPLETION_SRC_DIR" master
    clone_or_update https://github.com/zsh-users/zsh-syntax-highlighting.git \
        "$ZSH_SYNTAX_HIGHLIGHTING_SRC_DIR" master

    mkdir -p \
        "$custom_dir/plugins/conda-zsh-completion" \
        "$custom_dir/plugins/zsh-syntax-highlighting"
    rsync -ah --exclude .git \
        "$CONDA_ZSH_COMPLETION_SRC_DIR/" \
        "$custom_dir/plugins/conda-zsh-completion/"
    rsync -ah --exclude .git \
        "$ZSH_SYNTAX_HIGHLIGHTING_SRC_DIR/" \
        "$custom_dir/plugins/zsh-syntax-highlighting/"
}

install_zuban() {
    local wheel
    local pip_args=(--user --upgrade)

    if [ -x "$CONDA_DIR/bin/python" ]; then
        local args=(--disable-pip-version-check "--only-binary=:all:")
        if [ "$OFFLINE_MODE" = true ]; then
            args+=(--no-index --find-links "$SRC_ROOT/wheels")
        fi
        "$CONDA_DIR/bin/python" -m pip install --break-system-packages "${args[@]}" \
            -r "$REPO_DIR/conda/requirements-completion.txt"
        return
    fi
    if command -v zuban >/dev/null 2>&1; then
        echo "Zuban already installed"
        return
    fi
    if python3 -m pip install --help 2>/dev/null | grep -q -- '--break-system-packages'; then
        pip_args+=(--break-system-packages)
    fi
    if [ "$OFFLINE_MODE" = true ]; then
        wheel="$(find_source_file 'zuban-*.whl' || true)"
        if [ -z "$wheel" ]; then
            echo "Offline Zuban install requires a zuban-*.whl file in sources/" >&2
            exit 1
        fi
        python3 -m pip install "${pip_args[@]}" --no-index "$wheel"
    else
        python3 -m pip install "${pip_args[@]}" zuban
    fi
}

install_json_language_server() {
    if command -v vscode-json-language-server >/dev/null 2>&1; then
        echo "JSON language server already installed"
        return
    fi
    if ! command -v npm >/dev/null 2>&1; then
        echo "npm is required to install the JSON language server" >&2
        exit 1
    fi
    if [ "$OFFLINE_MODE" = true ]; then
        npm install --global --offline vscode-langservers-extracted
    else
        npm install --global vscode-langservers-extracted
    fi
}

verify_vim_features() {
    local feature
    local function_name
    local vim_bin="$1"
    local version

    version="$("$vim_bin" --version)"
    for feature in \
        autocmd channel cscope insert_expand job lambda lua menu multi_byte \
        perl popupwin python3 quickfix ruby terminal termguicolors textprop timers; do
        if ! grep -Eq "(^|[[:space:]])[+]$feature([[:space:]]|$)" <<<"$version"; then
            echo "Vim is missing +$feature, required by the configured plugins" >&2
            exit 1
        fi
    done
    for function_name in complete_info json_decode popup_create; do
        if ! "$vim_bin" --clean -Nu NONE -n -es \
            "+if !exists('*$function_name') | cquit | endif" +qa; then
            echo "Vim is missing $function_name(), required by the configured plugins" >&2
            exit 1
        fi
    done
    if ! "$vim_bin" --clean -Nu NONE -n -es \
        '+if !exists("+completepopup") | cquit | endif' +qa; then
        echo "Vim is missing the completepopup option" >&2
        exit 1
    fi
}

install_vim_plugins_from_config() {
    local line
    local repo
    local name
    local ref
    local as_name

    mkdir -p "$VIM_CONFIG_DIR/plugged"
    while IFS= read -r line; do
        repo="${line#Plug \'}"
        repo="${repo%%\'*}"
        name="${repo##*/}"
        name="${name%.git}"
        as_name="$name"
        ref="master"
        if [[ "$line" == *"'as': '"* ]]; then
            as_name="${line#*"'as': '"}"
            as_name="${as_name%%\'*}"
        fi
        if [[ "$line" == *"'tag': '"* ]]; then
            ref="${line#*"'tag': '"}"
            ref="${ref%%\'*}"
        fi
        clone_or_update "https://github.com/$repo.git" "$VIM_CONFIG_DIR/plugged/$as_name" "$ref"
    done < <(grep "^Plug '" "$REPO_DIR/.vimrc")
}

install_tmux_plugins_from_config() {
    local line
    local repo
    local name

    mkdir -p "$HOME/.tmux/plugins"
    while IFS= read -r line; do
        repo="${line#set -g @plugin \'}"
        repo="${repo%%\'*}"
        name="${repo##*/}"
        name="${name%.git}"
        clone_or_update "https://github.com/$repo.git" "$HOME/.tmux/plugins/$name" master
    done < <(grep "^set -g @plugin '" "$REPO_DIR/.tmux.conf")
}

install_tmux_theme_plugins() {
    local repo
    local name

    mkdir -p "$HOME/.tmux/theme-plugins"
    while IFS= read -r repo; do
        [ -n "$repo" ] || continue
        name="${repo//\//-}"
        name="${name%.git}"
        clone_or_update "https://github.com/$repo.git" "$HOME/.tmux/theme-plugins/$name" master
    done < <("$REPO_DIR/bin/select-tmux-theme" --repos)
}

install_nerd_font() (
    local archive
    local tmp_dir

    if [ "$NERD_FONT_REFRESH" != true ] &&
        command -v fc-match >/dev/null 2>&1 &&
        fc-match "$NERD_FONT_FAMILY:charset=e0b0" | grep -qi "$NERD_FONT_NAME"; then
        echo "$NERD_FONT_FAMILY already installed"
        return
    fi

    echo "Installing $NERD_FONT_FAMILY..."
    tmp_dir="$(mktemp -d)"
    trap 'rm -rf "$tmp_dir"' EXIT
    if [ "$OFFLINE_MODE" = true ]; then
        archive="$(find_source_file "$NERD_FONT_NAME.zip" || true)"
        if [ -z "$archive" ]; then
            archive="$(find_source_file "$NERD_FONT_NAME.tar.xz" || true)"
        fi
        if [ -z "$archive" ]; then
            echo "Offline Nerd Font installation requires $NERD_FONT_NAME.tar.xz or $NERD_FONT_NAME.zip in sources/" >&2
            exit 1
        fi
    else
        archive="$tmp_dir/$NERD_FONT_NAME.zip"
        curl -fL --retry 3 \
            "https://github.com/ryanoasis/nerd-fonts/releases/latest/download/$NERD_FONT_NAME.zip" \
            -o "$archive"
    fi

    mkdir -p "$tmp_dir/extracted"
    case "$archive" in
        *.tar.xz)
            tar -xJf "$archive" -C "$tmp_dir/extracted" --wildcards '*NerdFontMono*.ttf'
            ;;
        *.zip)
            unzip -q "$archive" '*NerdFontMono*.ttf' -d "$tmp_dir/extracted"
            ;;
    esac
    if ! find "$tmp_dir/extracted" -type f -iname '*NerdFontMono*.ttf' -print -quit |
        grep -q .; then
        echo "No $NERD_FONT_FAMILY files found in $archive" >&2
        exit 1
    fi

    mkdir -p "$USER_FONT_DIR"
    find "$tmp_dir/extracted" -type f -iname '*NerdFontMono*.ttf' \
        -exec cp -f -t "$USER_FONT_DIR" {} +

    if command -v fc-cache >/dev/null 2>&1; then
        fc-cache -f "$USER_FONT_DIR"
    fi
)

configure_terminal_font() {
    local font_spec="$NERD_FONT_FAMILY $NERD_FONT_SIZE"
    local default_profile
    local profile_path

    if ! command -v gsettings >/dev/null 2>&1; then
        echo "gsettings not found; skipping terminal font configuration"
        return
    fi

    if gsettings list-schemas | grep -qx 'org.gnome.desktop.interface'; then
        echo "Setting GNOME monospace font to $font_spec"
        gsettings set org.gnome.desktop.interface monospace-font-name "$font_spec" || true
    fi

    if ! gsettings list-schemas | grep -qx 'org.gnome.Terminal.ProfilesList'; then
        echo "GNOME Terminal schema not found; skipping terminal profile font"
        return
    fi

    default_profile="$(gsettings get org.gnome.Terminal.ProfilesList default 2>/dev/null | tr -d "'")"
    if [ -z "$default_profile" ]; then
        echo "GNOME Terminal default profile not found; skipping terminal profile font"
        return
    fi

    profile_path="/org/gnome/terminal/legacy/profiles:/:$default_profile/"
    echo "Setting GNOME Terminal font to $font_spec"
    gsettings set "org.gnome.Terminal.Legacy.Profile:$profile_path" use-system-font false || true
    gsettings set "org.gnome.Terminal.Legacy.Profile:$profile_path" font "$font_spec" || true
}

install_conda_shortcuts() {
    local package_command=conda
    local rc
    local marker_start="# >>> configs conda shortcuts >>>"
    local marker_end="# <<< configs conda shortcuts <<<"

    if [ -x "$CONDA_DIR/bin/mamba" ]; then
        package_command=mamba
    fi

    for rc in "$HOME/.zshrc" "$HOME/.bashrc"; do
        touch "$rc"
        sed -i "/^$marker_start$/,/^$marker_end$/d" "$rc"
        cat >>"$rc" <<EOF
$marker_start
if [ -r "$CONDA_DIR/etc/profile.d/conda.sh" ]; then
    . "$CONDA_DIR/etc/profile.d/conda.sh"
    conda activate base
fi
alias cenv='conda env list'
alias cact='conda activate'
alias cdeact='conda deactivate'
alias cnew='$package_command create -n'
alias cinst='$package_command install'
alias cup='$package_command update'
alias cclean='conda clean -a'
$marker_end
EOF
    done
}

seed_conda_standalone() {
    local subdir="$1"
    local tmp_dir="$2"
    local repodata
    local filename
    local index_name

    for index_name in current_repodata.json repodata.json; do
        repodata="$tmp_dir/$index_name"
        if ! curl -fL --retry 3 --retry-all-errors \
            "$CONDA_CHANNEL/$subdir/$index_name" -o "$repodata"; then
            continue
        fi
        if ! filename="$(python3 - "$repodata" <<'PY'
import json
import sys

try:
    with open(sys.argv[1], encoding="utf-8") as source:
        repodata = json.load(source)
except (OSError, ValueError):
    raise SystemExit(1)

candidates = [
    (metadata.get("timestamp", 0), filename)
    for packages in (repodata.get("packages", {}), repodata.get("packages.conda", {}))
    for filename, metadata in packages.items()
    if metadata.get("name") == "conda-standalone"
    and "_single_" in metadata.get("build", "")
]
if candidates:
    print(max(candidates)[1])
PY
)"; then
            continue
        fi
        if [ -n "$filename" ] && curl -fL --retry 3 --retry-all-errors \
            "$CONDA_CHANNEL/$subdir/$filename" -o "$tmp_dir/$filename"; then
            printf '%s\n' "$tmp_dir/$filename"
            return
        fi
    done
    echo "Unable to seed conda-standalone from $CONDA_CHANNEL/$subdir; check CONDA_CHANNEL and its repodata." >&2
    return 1
}

lock_base_pip() {
    bash "$REPO_DIR/conda/lock-base-pip.sh" "$CONDA_DIR"
}

install_conda() {
    local archive
    local subdir
    local tmp_dir

    if [ -x "$CONDA_DIR/bin/conda" ]; then
        echo "Conda already installed at $CONDA_DIR"
    else
        case "$(uname -m)" in
            x86_64) subdir=linux-64 ;;
            aarch64 | arm64) subdir=linux-aarch64 ;;
            *)
                echo "Conda is not supported on architecture $(uname -m)" >&2
                exit 1
                ;;
        esac

        archive="$(find_source_file 'conda-standalone-*_single_*.conda' || true)"
        if [ -z "$archive" ]; then
            archive="$(find_source_file 'conda-standalone-*_single_*.tar.bz2' || true)"
        fi
        tmp_dir="$(mktemp -d)"
        if [ -z "$archive" ]; then
            if [ "$OFFLINE_MODE" = true ]; then
                echo "Missing conda-standalone archive under $SRC_ROOT" >&2
                exit 1
            fi

            archive="$(seed_conda_standalone "$subdir" "$tmp_dir")"
        fi

        echo "Creating Conda environment at $CONDA_DIR..."
        case "$archive" in
            *.conda)
                unzip -q "$archive" 'pkg-*.tar.zst' -d "$tmp_dir"
                unzstd -c "$tmp_dir"/pkg-*.tar.zst | tar -xf - -C "$tmp_dir"
                ;;
            *.tar.bz2)
                tar -xjf "$archive" -C "$tmp_dir"
                ;;
        esac
        "$tmp_dir/standalone_conda/conda.exe" create -y \
            --prefix "$CONDA_DIR" \
            --override-channels \
            --channel "$CONDA_CHANNEL" \
            --repodata-fn repodata.json \
            conda 'python=3.13' pip
        rm -rf "$tmp_dir"
    fi

    if [ "$INSTALL_MAMBA" = true ]; then
        if [ -x "$CONDA_DIR/bin/mamba" ]; then
            echo "Mamba already installed at $CONDA_DIR"
        elif [ "$OFFLINE_MODE" = true ]; then
            echo "Mamba is missing and cannot be installed from conda-forge in offline mode." >&2
            echo "Use an installer that includes mamba, or install once online before going offline." >&2
            exit 1
        else
            echo "Installing mamba into the base conda environment..."
            "$CONDA_DIR/bin/conda" install -n base -c "$MAMBA_CHANNEL" -y mamba
        fi
    fi

    lock_base_pip
    install_conda_shortcuts
    echo "Conda shortcuts added to .zshrc and .bashrc"
}

maybe_install_conda() {
    case "$INSTALL_CONDA" in
        true)
            install_conda
            ;;
        false)
            echo "Skipping conda install"
            ;;
        *)
            echo "Unsupported INSTALL_CONDA value: $INSTALL_CONDA" >&2
            echo "Use true or false." >&2
            exit 1
            ;;
    esac
}

step_common() {
    if [ "$OFFLINE_MODE" = true ]; then
        echo "Offline mode enabled; skipping apt-get update"
    else
        echo "Updating package lists..."
        update_apt_lists
    fi

    echo "Installing common utilities..."
    apt_install \
        ca-certificates \
        curl \
        git \
        fd-find \
        fzf \
        ripgrep \
        rsync \
        openssh-server \
        net-tools \
        python3 \
        unzip \
        fontconfig \
        ncurses-term \
        fonts-powerline \
        build-essential \
        bzip2 \
        pkg-config \
        cmake \
        debianutils \
        file \
        gawk \
        iputils-arping \
        iputils-ping \
        libacl1 \
        lz4 \
        locales \
        python3-dev \
        python3-pip \
        python3-venv \
        universal-ctags \
        patch \
        socat \
        wget \
        xz-utils \
        zstd
}

step_yocto() {
    apt_install chrpath cpio diffstat libcrypt-dev texinfo \
        python3-git python3-jinja2 python3-pexpect python3-subunit
}

step_build_tools() {
    apt_install ninja-build bear ccache clang
}

pcb_review_python() {
    local candidate
    for candidate in "$@"; do
        if [ -x "$candidate" ] && "$candidate" -c 'import sys, venv
sys.exit(not ((3, 11) <= sys.version_info[:2] <= (3, 14)))'; then
            printf '%s\n' "$candidate"
            return 0
        fi
    done
    echo "pcb-review needs Python 3.11–3.14 for binary wheels. Enable conda or set PCB_REVIEW_PYTHON to a compatible executable." >&2
    return 1
}

install_group_python() {
    local group="$1" env_dir="$HOME/.local/share/configs/venvs/$1"
    local args=(--disable-pip-version-check "--only-binary=:all:")
    shift
    if [ "$OFFLINE_MODE" = true ]; then
        args+=(--no-index --find-links "$SRC_ROOT/wheels")
    fi
    if [ -x "$CONDA_DIR/bin/python" ]; then
        if [ -f "$REPO_DIR/conda/requirements-$group.txt" ]; then
            "$CONDA_DIR/bin/python" -m pip install --break-system-packages "${args[@]}" \
                -r "$REPO_DIR/conda/requirements-$group.txt"
        else
            "$CONDA_DIR/bin/python" -m pip install --break-system-packages "${args[@]}" "$@"
        fi
        return
    fi
    apt_install python3-venv
    local interpreter=/usr/bin/python3 backup
    if [ "$group" = quality ] && [ -x "$CONDA_DIR/bin/python" ]; then
        interpreter="$CONDA_DIR/bin/python"
    fi
    if [ "$group" = pcb-review ]; then
        interpreter=$(pcb_review_python "$env_dir/bin/python" "${PCB_REVIEW_PYTHON:-}" \
            /usr/bin/python3 "$CONDA_DIR/bin/python" "$(command -v python3)")
    fi
    if [ -e "$env_dir" ] && [ "$(readlink -f "$interpreter")" != "$(readlink -f "$env_dir/bin/python")" ]; then
        if [ ! -f "$env_dir/pyvenv.cfg" ]; then
            echo "Refusing to replace non-venv directory $env_dir" >&2
            return 1
        fi
        backup=$(mktemp -d "$env_dir.backup.XXXXXXXX")
        mv "$env_dir" "$backup/"
        echo "Saved existing environment under $backup"
    fi
    if [ ! -x "$env_dir/bin/python" ]; then
        "$interpreter" -m venv "$env_dir"
    fi
    echo "Installing $group tools in $env_dir"
    "$env_dir/bin/python" -m pip install "${args[@]}" "$@"
}

step_quality() {
    local tool dest env_dir="$HOME/.local/share/configs/venvs/quality"
    apt_install cppcheck shellcheck lcov
    apt_install_available shfmt
    install_group_python quality ruff mypy yamllint gcovr
    if [ -x "$CONDA_DIR/bin/python" ]; then
        env_dir="$CONDA_DIR"
    fi
    mkdir -p "$HOME/.local/bin"
    for tool in ruff mypy yamllint gcovr; do
        dest="$HOME/.local/bin/$tool"
        if [ -L "$dest" ] && [ "$(readlink "$dest")" = "$HOME/.local/share/configs/venvs/quality/bin/$tool" ]; then
            ln -sfn "$env_dir/bin/$tool" "$dest"
        elif [ -e "$dest" ] || [ -L "$dest" ]; then
            if [ ! "$dest" -ef "$env_dir/bin/$tool" ]; then
                echo "Keeping existing $dest. Installed tool at $env_dir/bin/$tool" >&2
            fi
        else
            ln -s "$env_dir/bin/$tool" "$dest"
        fi
    done
}

step_diagnostics() {
    apt_install gdb patchelf elfutils abigail-tools strace ltrace valgrind
    local perf_package
    perf_package="linux-tools-$(uname -r)"
    if apt-cache show "$perf_package" >/dev/null 2>&1; then
        apt_install linux-tools-common "$perf_package"
    else
        echo "No matching perf package for $(uname -r). Use the host kernel tools." >&2
    fi
}

step_gef() {
    apt_install gdb curl ca-certificates
    bash "$REPO_DIR/bin/install-gef.sh" "$SRC_ROOT" "$OFFLINE_MODE"
}

step_kcachegrind() {
    apt_install kcachegrind graphviz
}

step_hardware() {
    apt_install device-tree-compiler minicom picocom iverilog verilator yosys gtkwave
}

step_pcb() {
    apt_install kicad kicad-symbols kicad-footprints kicad-templates gerbv ngspice poppler-utils
    if command -v kicad-cli >/dev/null; then
        kicad-cli version
    else
        echo "This KiCad package lacks kicad-cli. Use a project-pinned runtime for CLI checks." >&2
    fi
}

step_pcb_3d() {
    apt_install kicad-packages3d
    if apt-cache policy freecad | grep -Eq "Candidate: [0-9]"; then
        apt_install freecad
    else
        echo "FreeCAD unavailable from configured apt sources. Skipping viewer." >&2
    fi
}

step_pcb_review() {
    apt_install libgl1 libglu1-mesa libxrender1 libxext6 libsm6
    install_group_python pcb-review PyMuPDF xlrd matplotlib scikit-rf cadquery-ocp-novtk
}

step_completion() {
    if should_run "$INSTALL_COMPLETION_TOOLS" "Install completion and language-server tools?" yes; then
        apt_install_available clangd clang-format clang-tidy
        install_zuban
    fi
}

step_locale() {
    ensure_en_us_utf8_locale
}

step_wsl() {
    configure_wsl
}

step_extra_tools() {
    if should_run "$INSTALL_EXTRA_TOOLS" "Install extra command-line tools?" yes; then
        echo "Installing extra command-line tools..."
        apt_install_available \
            bat \
            htop \
            jq \
            lsof \
            ranger \
            silversearcher-ag \
            sl \
            tree
    fi
}

step_docker() {
    if should_run "$INSTALL_DOCKER" "Install Docker and add $INSTALL_USER to the docker group?" yes; then
        if command -v docker >/dev/null 2>&1; then
            echo "Docker already installed"
        else
            echo "Installing Docker..."
            apt_install_available docker.io docker-compose-v2
            if command -v systemctl >/dev/null 2>&1; then
                $SUDO systemctl enable --now docker >/dev/null 2>&1 || true
            else
                $SUDO service docker start >/dev/null 2>&1 || true
            fi
        fi
        add_user_to_group "$INSTALL_USER" docker
    fi
}

step_groups() {
    add_user_to_group "$INSTALL_USER" dialout
    add_user_to_group "$INSTALL_USER" plugdev
    if is_wsl; then
        echo "WSL detected: use usbipd attach from Windows before accessing USB serial devices here."
    fi
}

step_nerd_font() {
    if should_run "$INSTALL_NERD_FONT" "Install the configured Nerd Font?" yes; then
        install_nerd_font
    fi
}

step_terminal_font() {
    if should_run "$CONFIGURE_TERMINAL_FONT" "Set GNOME Terminal to $NERD_FONT_FAMILY $NERD_FONT_SIZE?" no; then
        if is_wsl; then
            echo "WSL detected; skipping GNOME Terminal font configuration. Set the font in Windows Terminal instead."
        else
            configure_terminal_font
        fi
    fi
}

step_zsh() {
    if should_run "$INSTALL_ZSH" "Install zsh and zsh helper packages?" yes; then
        apt_install zsh cowsay fortune-mod fortunes
    fi
}

step_vim() {
    if [ "$VIM_FROM_SOURCE" = true ]; then
        lua_version=
        for candidate in 5.4 5.3; do
            if apt-cache show "lua$candidate" >/dev/null 2>&1 &&
                apt-cache show "liblua$candidate-dev" >/dev/null 2>&1; then
                lua_version="$candidate"
                break
            fi
        done
        if [ -z "$lua_version" ]; then
            echo "No supported Lua interpreter and development package found." >&2
            exit 1
        fi

        vim_head_before="$(git -C "$VIM_SRC_DIR" rev-parse HEAD 2>/dev/null || true)"
        echo "Installing Vim build dependencies..."
        apt_install \
            autoconf \
            libncurses-dev \
            python3-dev \
            perl \
            libperl-dev \
            ruby \
            ruby-dev \
            libruby \
            "liblua$lua_version-dev" \
            "lua$lua_version" \
            libacl1-dev \
            libgpm-dev

        lua_command="$(command -v lua || command -v "lua$lua_version" || true)"
        if [ -z "$lua_command" ]; then
            echo "Lua $lua_version was installed without a usable interpreter." >&2
            exit 1
        fi
        perl_command="$(command -v perl || true)"
        ruby_command="$(command -v ruby || true)"
        if [ -z "$perl_command" ] || [ -z "$ruby_command" ]; then
            echo "Perl and Ruby interpreters are required to build Vim." >&2
            exit 1
        fi

        echo "Building Vim from source..."
        mkdir -p "$SRC_ROOT"
        clone_or_update https://github.com/vim/vim.git "$VIM_SRC_DIR" "$VIM_REF"
        vim_head_after="$(git -C "$VIM_SRC_DIR" rev-parse HEAD)"
        vim_configure_state="$SRC_ROOT/.vim-configure"
        vim_configure_options="$(
            printf '%s\n' \
                "--enable-fail-if-missing" \
                "--with-features=huge" \
                "--enable-multibyte" \
                "--with-python3-command=$(command -v python3)" \
                "--with-lua-command=$lua_command" \
                "--with-perl-command=$perl_command" \
                "--with-ruby-command=$ruby_command" \
                "--enable-rubyinterp=yes" \
                "--enable-python3interp=yes" \
                "--enable-perlinterp=yes" \
                "--enable-luainterp=yes" \
                "--with-lua-prefix=/usr" \
                "--enable-cscope" \
                "--disable-gui" \
                "--prefix=$VIM_PREFIX"
        )"
        vim_reconfigure=false
        if [ ! -f "$VIM_SRC_DIR/src/auto/config.mk" ] ||
            [ "$vim_head_before" != "$vim_head_after" ] ||
            [ ! -f "$vim_configure_state" ] ||
            [ "$(cat "$vim_configure_state")" != "$vim_configure_options" ]; then
            vim_reconfigure=true
        fi
        (
            cd "$VIM_SRC_DIR"
            if [ "$vim_reconfigure" = true ]; then
                rm -f src/auto/config.cache
                vi_cv_path_plain_lua="$lua_command" \
                    vi_cv_path_perl="$perl_command" \
                    ./configure \
                    --enable-fail-if-missing \
                    --with-features=huge \
                    --enable-multibyte \
                    --with-python3-command="$(command -v python3)" \
                    --with-ruby-command="$ruby_command" \
                    --enable-rubyinterp=yes \
                    --enable-python3interp=yes \
                    --enable-perlinterp=yes \
                    --enable-luainterp=yes \
                    --with-lua-prefix=/usr \
                    --enable-cscope \
                    --disable-gui \
                    --prefix="$VIM_PREFIX"
                printf '%s\n' "$vim_configure_options" > "$vim_configure_state"
            else
                echo "Reusing existing Vim configuration"
            fi
            make -j"$(nproc)"
            $SUDO make install
        )
        vim_bin="$VIM_PREFIX/bin/vim"
        hash -r
        if [ ! -x "$vim_bin" ]; then
            echo "Vim was not installed at $vim_bin" >&2
            exit 1
        fi
    else
        echo "Installing Vim with language support from apt..."
        apt_install vim-nox
        vim_bin="$(command -v vim)"
    fi

    verify_vim_features "$vim_bin"
}

step_tmux() {
    if [ "$TMUX_FROM_SOURCE" = true ]; then
        tmux_head_before="$(git -C "$TMUX_SRC_DIR" rev-parse HEAD 2>/dev/null || true)"
        echo "Installing tmux build dependencies..."
        apt_install \
            autoconf \
            automake \
            bison \
            flex \
            libevent-dev \
            libncurses-dev

        echo "Building tmux from source..."
        mkdir -p "$SRC_ROOT"
        clone_or_update https://github.com/tmux/tmux.git "$TMUX_SRC_DIR" "$TMUX_REF"
        tmux_head_after="$(git -C "$TMUX_SRC_DIR" rev-parse HEAD)"
        tmux_configure_state="$SRC_ROOT/.tmux-configure"
        tmux_configure_options="--prefix=$TMUX_PREFIX"
        tmux_reconfigure=false
        if [ ! -f "$TMUX_SRC_DIR/Makefile" ] ||
            [ "$tmux_head_before" != "$tmux_head_after" ] ||
            [ ! -f "$tmux_configure_state" ] ||
            [ "$(cat "$tmux_configure_state")" != "$tmux_configure_options" ]; then
            tmux_reconfigure=true
        fi
        (
            cd "$TMUX_SRC_DIR"
            if [ "$tmux_reconfigure" = true ]; then
                rm -f config.cache
                sh autogen.sh
                ./configure --prefix="$TMUX_PREFIX"
                printf '%s\n' "$tmux_configure_options" > "$tmux_configure_state"
            else
                echo "Reusing existing tmux configuration"
            fi
            make -j"$(nproc)"
            $SUDO make install
        )
    else
        echo "Installing tmux from apt..."
        apt_install tmux
    fi
}

step_fzf() {
    install_fzf
}

install_anavim() {
    local repo="https://github.com/yossizap/anavim.git"
    local existing_remote backup_dir upstream_plugins local_commits=false

    if [ -d "$NVIM_CONFIG_DIR/.git" ]; then
        existing_remote="$(git -C "$NVIM_CONFIG_DIR" remote get-url origin 2>/dev/null || true)"
        if [ "$(normalize_repo_url "$existing_remote")" != "$(normalize_repo_url "$repo")" ]; then
            echo "Neovim config at $NVIM_CONFIG_DIR is a different Git checkout; move it before installing Anavim." >&2
            return 1
        fi
        if git -C "$NVIM_CONFIG_DIR" rev-parse --verify "origin/$ANAVIM_REF" >/dev/null 2>&1 &&
            [ "$(git -C "$NVIM_CONFIG_DIR" rev-list --count "origin/$ANAVIM_REF"..HEAD)" -gt 0 ]; then
            local_commits=true
        fi
        # Revert only the compatibility edit we own so the checkout can update.
        if [ "$(git -C "$NVIM_CONFIG_DIR" status --porcelain)" = ' M lua/plugins.lua' ]; then
            upstream_plugins="$(mktemp)"
            git -C "$NVIM_CONFIG_DIR" show HEAD:lua/plugins.lua > "$upstream_plugins"
            python3 "$REPO_DIR/bin/patch-anavim.py" "$upstream_plugins"
            if cmp -s "$upstream_plugins" "$NVIM_CONFIG_DIR/lua/plugins.lua"; then
                git -C "$NVIM_CONFIG_DIR" restore -- lua/plugins.lua
            fi
            rm -f "$upstream_plugins"
        fi
    elif [ -e "$NVIM_CONFIG_DIR" ] || [ -L "$NVIM_CONFIG_DIR" ]; then
        backup_dir="$NVIM_CONFIG_DIR.bak"
        if [ -e "$backup_dir" ] || [ -L "$backup_dir" ]; then
            backup_dir="$NVIM_CONFIG_DIR.bak.$(date +%Y%m%d-%H%M%S)"
            if [ -e "$backup_dir" ] || [ -L "$backup_dir" ]; then
                echo "Cannot back up Neovim config: $backup_dir already exists." >&2
                return 1
            fi
        fi
        mv -- "$NVIM_CONFIG_DIR" "$backup_dir"
        echo "Backed up Neovim config to $backup_dir"
    fi
    if [ "$local_commits" = true ]; then
        echo "Preserving local Anavim commits at $NVIM_CONFIG_DIR"
    else
        clone_or_update "$repo" "$NVIM_CONFIG_DIR" "$ANAVIM_REF"
    fi
    python3 "$REPO_DIR/bin/patch-anavim.py" "$NVIM_CONFIG_DIR/lua/plugins.lua"
    bootstrap_anavim_plugins
}

bootstrap_anavim_plugins() {
    local data_dir packer_dir parser_dir startup_output parser_output parser
    local missing_parsers=()

    if ! command -v nvim >/dev/null 2>&1; then
        echo "Neovim is not installed; Anavim plugins will install after Neovim is installed."
        return
    fi
    if [ "$OFFLINE_MODE" = true ]; then
        echo "Offline mode: skipping Anavim plugin sync. Run :PackerSync when online."
        return
    fi

    install_tree_sitter_cli
    data_dir="${XDG_DATA_HOME:-$HOME/.local/share}/nvim"
    packer_dir="$data_dir/site/pack/packer/start/packer.nvim"
    clone_or_update https://github.com/wbthomason/packer.nvim.git "$packer_dir" master

    echo "Installing Anavim plugins with Packer..."
    ANAVIM_CONFIG_DIR="$NVIM_CONFIG_DIR" timeout 180s \
        nvim --headless -u "$REPO_DIR/bin/bootstrap-anavim.lua" '+PackerSync'

    parser_dir="$data_dir/site/pack/packer/start/nvim-treesitter/parser"
    for parser in bash c cpp json lua python swift; do
        if [ ! -f "$parser_dir/$parser.so" ]; then
            missing_parsers+=("$parser")
        fi
    done
    if [ "${#missing_parsers[@]}" -gt 0 ]; then
        echo "Installing Anavim Treesitter parsers: ${missing_parsers[*]}"
        parser_output="$(timeout 180s nvim --headless -u "$NVIM_CONFIG_DIR/init.lua" \
            "+TSInstallSync! ${missing_parsers[*]}" +qa 2>&1)" || {
            printf '%s\n' "$parser_output" >&2
            return 1
        }
        if grep -Eq 'Error in |Error detected|E[0-9]{3,}|^error:' <<< "$parser_output"; then
            printf '%s\n' "$parser_output" >&2
            echo "Anavim Treesitter parser installation failed." >&2
            return 1
        fi
        for parser in "${missing_parsers[@]}"; do
            if [ ! -f "$parser_dir/$parser.so" ]; then
                echo "Anavim Treesitter parser was not installed: $parser" >&2
                return 1
            fi
        done
    fi

    # Neovim can report Lua startup errors while still exiting successfully.
    startup_output="$(nvim --headless -u "$NVIM_CONFIG_DIR/init.lua" +qa 2>&1)" || {
        printf '%s\n' "$startup_output" >&2
        return 1
    }
    if grep -Eq 'Error in |Error detected|E[0-9]{3,}' <<< "$startup_output"; then
        printf '%s\n' "$startup_output" >&2
        echo "Anavim startup still has plugin errors; inspect the output above." >&2
        return 1
    fi
}

install_tree_sitter_cli() {
    local cli_root="$HOME/.local/share/configs/tree-sitter-cli"
    local version="${TREE_SITTER_CLI_VERSION:-0.25.10}"

    if command -v tree-sitter >/dev/null 2>&1 &&
        [ "$(tree-sitter --version 2>/dev/null)" = "tree-sitter $version" ]; then
        return
    fi
    mkdir -p "$HOME/.local/bin"
    if command -v npm >/dev/null 2>&1; then
        echo "Installing tree-sitter CLI with npm..."
        if npm install --prefix "$cli_root" --no-audit --no-fund \
            "tree-sitter-cli@$version"; then
            ln -sfn "$cli_root/node_modules/.bin/tree-sitter" "$HOME/.local/bin/tree-sitter"
            export PATH="$HOME/.local/bin:$PATH"
            if [ "$(tree-sitter --version 2>/dev/null)" = "tree-sitter $version" ]; then
                return
            fi
        fi
    fi
    if command -v cargo >/dev/null 2>&1; then
        echo "Building tree-sitter CLI with Cargo..."
        if [ -L "$HOME/.local/bin/tree-sitter" ]; then
            unlink "$HOME/.local/bin/tree-sitter"
        fi
        cargo install --locked --force --version "$version" --root "$HOME/.local" tree-sitter-cli
        export PATH="$HOME/.local/bin:$PATH"
        [ "$(tree-sitter --version 2>/dev/null)" = "tree-sitter $version" ] && return
    fi
    echo "A working tree-sitter CLI is required by Anavim's Swift parser." >&2
    return 1
}

step_config_files() {
    echo "Copying configuration files..."
    install_config_file "$REPO_DIR/.bashrc" "$HOME/.bashrc"
    install_config_file "$REPO_DIR/.vimrc" "$HOME/.vimrc"
    install_config_file "$REPO_DIR/.zshrc" "$HOME/.zshrc"
    install_config_file "$REPO_DIR/.tmux.conf" "$TMUX_CONFIG_ROOT/.tmux.conf"
    mkdir -p "$HOME/.local/bin"
    rsync -ah "$REPO_DIR/bin/select-config" "$HOME/.local/bin/"
    rsync -ah "$REPO_DIR/bin/configure-vim-project" "$HOME/.local/bin/"
    rsync -ah "$REPO_DIR/bin/picker_ui.py" "$HOME/.local/bin/"
    ln -sfn "$VIM_CONFIG_DIR/bin/select-vim-theme" "$HOME/.local/bin/select-vim-theme"
    ln -sfn "$HOME/.tmux/bin/select-tmux-theme" "$HOME/.local/bin/select-tmux-theme"
    mkdir -p "$HOME/.tmux/bin" "$HOME/.tmux/themes"
    rsync -ah "$REPO_DIR/bin/select-tmux-theme" "$HOME/.tmux/bin/"
    rsync -ah "$REPO_DIR/bin/picker_ui.py" "$HOME/.tmux/bin/"
    rsync -ah "$REPO_DIR/themes/tmux/"*.conf "$HOME/.tmux/themes/"
    clone_or_update https://github.com/tmux-plugins/tpm.git "$HOME/.tmux/plugins/tpm" master
    install_tmux_plugins_from_config
    install_tmux_theme_plugins

    mkdir -p "$VIM_CONFIG_DIR/colors" "$VIM_CONFIG_DIR/bin"
    mkdir -p "$VIM_CONFIG_DIR/autoload"
    rsync -ah "$REPO_DIR/autoload/configs_project.vim" "$VIM_CONFIG_DIR/autoload/"
    rsync -ah "$REPO_DIR/themes/"*.vim "$VIM_CONFIG_DIR/colors/"
    rsync -ah "$REPO_DIR/bin/select-vim-theme" "$VIM_CONFIG_DIR/bin/"
    rsync -ah "$REPO_DIR/bin/picker_ui.py" "$VIM_CONFIG_DIR/bin/"

    local vim_dir_literal vim_rc_tmp
    vim_dir_literal="$(python3 -c 'import json,sys; print(json.dumps(sys.argv[1]))' "$VIM_CONFIG_DIR")"
    vim_rc_tmp="$(mktemp)"
    printf 'let g:configs_vim_dir = %s\n' "$vim_dir_literal" > "$vim_rc_tmp"
    cat "$HOME/.vimrc" >> "$vim_rc_tmp"
    chmod --reference="$HOME/.vimrc" "$vim_rc_tmp"
    mv "$vim_rc_tmp" "$HOME/.vimrc"

    echo "Installing vim-plug..."
    mkdir -p "$VIM_CONFIG_DIR/autoload"
    clone_or_update https://github.com/junegunn/vim-plug.git "$VIM_PLUG_SRC_DIR" master
    rsync -ah "$VIM_PLUG_SRC_DIR/plug.vim" "$VIM_CONFIG_DIR/autoload/plug.vim"
}

step_anavim() {
    install_anavim
}

step_herdr() {
    python3 "$REPO_DIR/herdr/merge-config.py" "$REPO_DIR/herdr/config.toml" "$HOME/.config/herdr/config.toml"
    install -Dm755 "$REPO_DIR/herdr/herdr-paste" "$HOME/.local/bin/herdr-paste"
    if command -v herdr >/dev/null 2>&1; then
        return
    fi
    if [ "$OFFLINE_MODE" = true ]; then
        echo "Offline mode: install Herdr when online."
        return
    fi
    curl -fsSL https://herdr.dev/install.sh | sh
}

step_vim_plugins() {
    vim_bin="${vim_bin:-$(command -v vim)}"
    if should_run "$INSTALL_VIM_PLUGINS" "Install Vim plugins with vim-plug?" yes; then
        install_vim_plugins_from_config
        echo "Installing Vim plugins..."
        "$vim_bin" -Nu "$HOME/.vimrc" -n -es +'PlugInstall --sync' +qa
    fi
}

step_oh_my_zsh() {
    if command -v zsh >/dev/null 2>&1 && should_run "$INSTALL_OH_MY_ZSH" "Install or update oh-my-zsh?" yes; then
        echo "Installing oh-my-zsh..."
        clone_or_update https://github.com/ohmyzsh/ohmyzsh.git "$HOME/.oh-my-zsh" master
        install_zsh_plugins
    fi
}

step_nvm() {
    if should_run "$INSTALL_NVM" "Install nvm and Node 22?" yes; then
        install_nvm
    fi
}

step_language_server() {
    if should_run "$INSTALL_COMPLETION_TOOLS" "Install completion and language-server tools?" yes; then
        install_json_language_server
    fi
}

step_shell() {
    configure_shell_startup
    ensure_default_zsh
}

step_git() {
    echo "Configuring Git..."
    git config --global diff.tool vimdiff
}

step_conda() {
    echo "Checking conda setup..."
    maybe_install_conda
}

step_skills() (
    local dir="$ENGINEERING_SKILLS_DIR" url="$ENGINEERING_SKILLS_URL"
    local ref="$ENGINEERING_SKILLS_REF" target="" current source
    if [ "$OFFLINE_MODE" = true ]; then
        export GIT_ALLOW_PROTOCOL=file
        if [ ! -d "$url" ]; then
            source="$(find_source_checkout "$url" || true)"
            if [ -n "$source" ]; then url="$source"; fi
        fi
    fi
    if [ ! -e "$dir/.git" ]; then
        if [ "$OFFLINE_MODE" = true ] && [ ! -d "$url" ] && [[ "$url" != file://* ]]; then
            echo "Missing offline skills checkout or mirror: $dir" >&2
            exit 1
        fi
        if [ -e "$dir" ]; then
            echo "Expected a Git checkout at $dir" >&2
            exit 1
        fi
        git init -q "$dir"
        git -C "$dir" remote add origin "$url"
    fi
    current=$(git -C "$dir" rev-parse -q --verify HEAD || true)
    if [[ "$ref" =~ ^[0-9a-f]{40}$ || "$ref" == v[0-9]* || "$OFFLINE_MODE" == true ]]; then
        target=$(git -C "$dir" rev-parse -q --verify "$ref^{commit}" || true)
    fi
    if [ -z "$target" ]; then
        if [ "$OFFLINE_MODE" = true ] && [ ! -d "$url" ] && [[ "$url" != file://* ]]; then
            echo "Missing offline skills revision $ref in $dir or local mirror" >&2
            exit 1
        fi
        git -C "$dir" fetch --depth 1 "$url" "$ref"
        target=$(git -C "$dir" rev-parse --verify 'FETCH_HEAD^{commit}')
    fi
    if [ "$current" != "$target" ]; then
        if [ -n "$(git -C "$dir" status --porcelain)" ]; then
            echo "Refusing to switch modified skills checkout: $dir" >&2
            exit 1
        fi
        git -C "$dir" checkout --detach "$target"
    fi
    sh "$dir/install.sh" --checkout "$dir" --workstation
)

step_code_search() (
    if [ "$INSTALL_CODE_SEARCH" = false ]; then return; fi
    if [[ $(uname -sm) != 'Linux x86_64' ]]; then
        echo 'Skipping x86_64-only code search bundle on this architecture.'
        return
    fi
    local mode=install
    if [ "$OFFLINE_MODE" = true ]; then mode=offline; fi
    if [ ! -f "$ENGINEERING_SKILLS_DIR/scripts/install-code-search.sh" ]; then
        echo 'Run install.sh --step skills first to install the current skills checkout.' >&2
        return 1
    fi
    if [ -x "$CONDA_DIR/bin/conda" ]; then export CONDA_EXE="$CONDA_DIR/bin/conda"; fi
    sh "$ENGINEERING_SKILLS_DIR/install.sh" --checkout "$ENGINEERING_SKILLS_DIR" --code-search "$mode"
)

step_verify() {
    echo "Verifying installs..."
    vim --version | head -n 1
    tmux -V
}

step_user_hook() {
    if [ -f "$REPO_DIR/user-install.sh" ]; then
        echo "Running user-install.sh..."
        bash "$REPO_DIR/user-install.sh"
    fi
}

step_refresh_shell() {
    refresh_default_shell
}

finish_installation() {
    cat <<'EOF'

Setup finished. To use your updated configuration:
  - Open a new terminal or start a fresh login shell. The default full install
    starts a fresh zsh session automatically when run in a terminal.
  - Select the Nerd Font in terminal preferences (Windows Terminal on WSL).
    Close and reopen the terminal if the font is not listed.
  - Restart Vim/Neovim to load updated plugins and themes.
  - Reload tmux with: tmux source-file ~/.tmux.conf
  - Log out and back in for Docker/serial-device group membership changes.

Run select-config for terminal font and Zsh, Vim, or tmux themes.
Run ~/.tmux/bin/select-tmux-theme for tmux themes, or
    ~/.local/bin/select-vim-theme for Vim themes.
EOF
    if [ -t 0 ] && [ -t 1 ] &&
        should_run "${LAUNCH_THEME_SELECTORS:-prompt}" "Open the theme selectors now?" no; then
        python3 "$REPO_DIR/bin/select-config"
    fi
}

INSTALL_STEPS=(common yocto build-tools diagnostics gef kcachegrind hardware pcb pcb-3d locale wsl extra-tools docker groups nerd-font terminal-font zsh vim tmux herdr fzf config-files vim-plugins oh-my-zsh nvm anavim language-server shell git conda completion quality pcb-review skills code-search verify user-hook refresh-shell)
validate_step_prerequisites() {
    local selected=" $* "
    if [[ "$selected" == *" language-server "* ]] && [ "$INSTALL_COMPLETION_TOOLS" != false ] &&
        { [[ "$selected" != *" nvm "* ]] || [ "$INSTALL_NVM" = false ]; } &&
        ! command -v npm >/dev/null 2>&1 && ! command -v vscode-json-language-server >/dev/null 2>&1; then
        echo "language-server requires npm: select nvm or install npm first." >&2
        return 2
    fi
    if [[ "$selected" == *" shell "* || "$selected" == *" refresh-shell "* ]] &&
        { [[ "$selected" != *" zsh "* ]] || [ "$INSTALL_ZSH" = false ]; } &&
        ! command -v zsh >/dev/null 2>&1; then
        echo "shell and refresh-shell require zsh: select zsh or install it first." >&2
        return 2
    fi
    if [[ "$selected" == *" verify "* ]]; then
        if [[ "$selected" != *" vim "* ]] && ! command -v vim >/dev/null 2>&1; then
            echo "verify requires Vim: select vim or install it first." >&2
            return 2
        fi
        if [[ "$selected" != *" tmux "* ]] && ! command -v tmux >/dev/null 2>&1; then
            echo "verify requires tmux: select tmux or install it first." >&2
            return 2
        fi
    fi
}
step_exists() {
    local step="$1"
    case " ${INSTALL_STEPS[*]} " in
        *" $step "*) return 0 ;;
        *) return 1 ;;
    esac
}
run_step() {
    local step="$1"
    if ! step_exists "$step"; then
        echo "Unknown install step: $step" >&2
        return 2
    fi
    "step_${step//-/_}"
}

if [ "$INSTALL_MODE" = list ]; then
    printf '%s\n' "${INSTALL_STEPS[@]}"
    exit 0
fi
if [ "$INSTALL_MODE" = step ]; then
    run_step "$SELECTED_STEP"
    exit
fi
python3 "$REPO_DIR/bin/install-config.py" steps "$CONFIG_FILE" "$REPO_DIR" > "$CONFIG_VALUES"
mapfile -t CONFIGURED_STEPS < "$CONFIG_VALUES"
for step in "${CONFIGURED_STEPS[@]}"; do
    step_exists "$step" || { echo "Unknown configured step: $step" >&2; exit 2; }
done
validate_step_prerequisites "${CONFIGURED_STEPS[@]}"
for step in "${INSTALL_STEPS[@]}"; do
    case " ${CONFIGURED_STEPS[*]} " in *" $step "*) ;; *) continue ;; esac
    if [ "$INSTALL_MODE" = dry-run ]; then
        printf '%s\n' "$step"
    elif [ "$step" != refresh-shell ]; then
        run_step "$step"
    fi
done
if [ "$INSTALL_MODE" != dry-run ]; then
    finish_installation
    case " ${CONFIGURED_STEPS[*]} " in *" refresh-shell "*) run_step refresh-shell ;; esac
fi
