# Table of Contents

- [Introduction](#introduction)
- [Vim Configuration](#vim-configuration)
  - [Custom Shortcuts](#custom-shortcuts)
  - [Plugin-Specific Shortcuts](#plugin-specific-shortcuts)
  - [Project Completion](#project-completion)
  - [Important Vim Options](#important-vim-options)
  - [Useful Commands](#useful-commands)
  - [Theme](#theme)
- [Tmux Configuration](#tmux-configuration)
  - [Important Tmux Options](#important-tmux-options)
  - [Tmux Shortcuts and Plugin Usage](#tmux-shortcuts-and-plugin-usage)
- [Contributing](#contributing)
- [License](#license)

# Introduction

## Packages and dependencies

Run `bash tests/install-in-docker.sh 24.04 --all-packages` for a clean test of every package group. Manual Installer workflow runs include this check. Allow extra space for the 3D libraries.

Run `bash install.sh --tui`, expand **Packages / deps** with Enter and toggle individual groups with Space. Use `s` to save or `r` to save and run. Preview the selected steps with `bash install.sh --dry-run`. To install one group after updating apt metadata, run e.g. `bash install.sh --step pcb`. Disabling a step leaves existing installations intact.

The [package group lists](packages/groups) supply the apt packages for each toggle. During the Conda step, the installer generates `~/.local/state/configs/requirements-selected.txt` from the enabled Python groups. Its [base specification and per-group requirements](conda/README.md) cover the Python layer.

| Step | Default | Contents |
| --- | --- | --- |
| common | on | Base build tools, CMake, Python, ripgrep, fd and Universal Ctags |
| yocto | on | Additional [Yocto host dependencies](https://docs.yoctoproject.org/ref-manual/system-requirements.html) for Ubuntu. Requires common. Includes chrpath, cpio, diffstat, libcrypt-dev, texinfo and Python build helpers. |
| build-tools | on | Ninja, Bear, ccache and Clang |
| quality | on | cppcheck, ShellCheck, lcov, shfmt where available, Ruff, mypy, yamllint and gcovr |
| diagnostics | on | GDB, patchelf, elfutils, abidiff, strace, ltrace, Valgrind with Cachegrind and Callgrind, perf when the running kernel has matching packages |
| completion | on | clangd, clang-format, clang-tidy and Zuban |
| extra-tools | on | Terminal utilities including jq, bat, htop and tree |
| code-search | on | Zoekt, SCIP and CodeGraph via the skills checkout below |
| gef | off | Launch GDB with GEF via `gdb-gef`. Your normal GDB initialization stays intact. |
| kcachegrind | off | Graphical profile viewer and Graphviz |
| hardware | off | Icarus Verilog, Verilator, Yosys, GTKWave, device tree compiler, minicom and picocom |
| pcb | off | Distribution KiCad, symbols, footprints, templates, Gerbv, ngspice and Poppler utilities |
| pcb-3d | off | KiCad 3D models and FreeCAD where available. Check download and disk space first. |
| pcb-review | off | PyMuPDF, xlrd, Matplotlib, scikit-rf and Open CASCADE via cadquery-ocp-novtk in Conda base when available |

PCB review uses Conda base Python when Conda is installed. Without Conda it creates a compatible virtual environment. Use `python` in an activated base shell or the absolute Conda Python path for review scripts. Keep native `pcbnew` with its matching KiCad Python runtime. Check `kicad-cli version` before using a project's export or DRC workflow. Ubuntu 24.04 ships KiCad 7, which lacks `kicad-cli pcb drc`. The smoke test uses `pcbnew.WriteDRCReport` there. Use the project's pinned runtime when versions differ. Keep conflicting geometry bindings in separate project environments.

Interactive Bash and Zsh activate Conda base. Completion, quality and PCB review Python packages install into base when Conda is available. Each package toggle installs its own pinned requirement file. BitBake inherits the active Conda PATH, so deactivate with `conda deactivate` before sourcing a Yocto build environment if its host checks or builds are affected. The quality tools link into `~/.local/bin` without replacing existing commands. For offline installs stage the apt dependencies in your local package cache or mirror and the pinned `gef.py` from [the GEF installer](bin/install-gef.sh) under `SRC_ROOT`. Prepare Python wheels with the target Python version and platform, omitting unused groups.

Conda base blocks ordinary pip installs through its managed-environment marker. The installer updates pinned Python groups with an explicit pip override. Named Conda environments retain normal pip behavior. Native utilities and host packages continue to use apt. See [Conda base recovery](conda/README.md) for the spec and local snapshot command.

Run the installer as your normal user. It invokes `sudo` for the few package and system operations that need it. `sudo` starts a root command with its own environment, so use an absolute executable path for a specific Conda or virtual environment command, such as `sudo -- "$HOME/.local/share/configs/venvs/quality/bin/ruff" --version`. For editing a protected file with your usual editor, use `sudoedit /path/to/file`. Keep tmux and shell sessions under your user account and elevate the individual command that requires root. Do not copy user shell configuration or Conda base into root's home.

```sh
python3 -m pip download --only-binary=:all: -d sources/wheels ruff mypy yamllint gcovr
python3 -m pip download --only-binary=:all: -d sources/wheels PyMuPDF xlrd matplotlib scikit-rf cadquery-ocp-novtk
```

## Engineering agent skills

The default installation includes two selectable steps, in this order.

| Step | What it does |
| --- | --- |
| `skills` | Fetches the pinned [Engineering Skills](https://github.com/yossizap/skills) checkout and runs its workstation installer for Codex, OpenCode, Oh My Pi and Claude Code, including profiles and routing. |
| `code-search` | Calls the checkout's [search installer](https://github.com/yossizap/skills/blob/main/docs/code-search-tools.md) for Zoekt, SCIP, its C++/Python/TypeScript indexers and CodeGraph. No server starts and no repository is indexed. |

```sh
bash install.sh --step skills
bash install.sh --step code-search
```

Keep `~/.local/share/engineering-skills` in place because installed skills link to it. Override `ENGINEERING_SKILLS_DIR`, `ENGINEERING_SKILLS_URL` or `ENGINEERING_SKILLS_REF` for another checkout, mirror or revision. The installer refuses to switch a modified checkout. For offline setup use `OFFLINE_MODE=true` with the pinned checkout or a local Git mirror and an already staged tool store.

The search bundle targets Linux x86_64 and needs Node 22.13+ and npm. The default NVM step provides them. Set `INSTALL_CODE_SEARCH=false` to skip its downloads. The installer prefers conda-forge for CodeGraph and uses upstream source, locked npm dependencies and verified release binaries for tools unavailable from the matching package channels. On older libc versions use the [SCIP container](https://github.com/yossizap/skills/blob/main/docs/code-search-tools.md) for C++. The common and completion steps provide ripgrep, Universal Ctags and clangd.

---
This repository contains Vim, tmux, zsh, and fzf configuration. Run `install.sh` to install the configuration and its dependencies.

Installer defaults and step selections live in [`install-config.json`](install-config.json). Run `bash install.sh` in a terminal to open the ncurses setup screen. It asks for sudo through `sudo`, installs Python 3 if needed for the screen, then lets you toggle steps and edit settings. Press `r` to save the JSON and run the selected steps under Bash, `s` to save without running, or `q` to exit. The sudo password is handled by sudo and is never written to the config.

After a successful installation, the script explains how to refresh terminals, editors, tmux, and group membership, and offers to open `select-config` before starting the fresh shell. Set `LAUNCH_THEME_SELECTORS=false` to skip that prompt. All selectors use the same bordered panels and highlighted selection style.

For automation, run `bash install.sh --all --config /path/to/install-config.json`. Use `--dry-run` to list selected steps, `--list-steps` to see all step names, or `--step nvm` to run one step. A noninteractive `bash install.sh` runs the configured steps. Environment variables still override matching JSON settings; for example, `CONDA_CHANNEL=https://mirror.example/pkgs/main bash install.sh --step conda`. A custom config file can be copied and edited independently of this repository.

The supported Ubuntu releases are the LTS versions under standard Canonical maintenance: 22.04, 24.04, and 26.04. A Docker smoke test runs the installer on each release in GitHub Actions.

Vim keeps this repository's `.vimrc` and vim-plug plugins. Neovim can use [Anavim](https://github.com/yossizap/anavim) at `~/.config/nvim`. Run `bash install.sh --step anavim` to install it. The step is optional and installs its plugins and Treesitter parsers when online.

### Herdr shortcuts

Herdr installs by default; run `bash install.sh --step herdr` to install only Herdr. Inside tmux, tmux keeps `Ctrl+b` and Herdr uses `Ctrl+a`. Press the prefix, release it, then press the action key: `Ctrl+a`, then `h`, for example. `Ctrl+a`, then `d` detaches the Herdr client while its server and panes keep running. `Ctrl+a ?` shows all active Herdr shortcuts.

| Keys after `Ctrl+a` | Action |
| --- | --- |
| `h` / `j` / `k` / `l` | Focus the pane left / down / up / right |
| `b` | Show or hide the sidebar |
| `w` | Navigate workspaces; use Up/Down and Enter, or Esc to leave |
| `g` | Pick a workspace, tab, agent, or terminal; `/` searches |
| `t` or `n` / `p` | Next / previous tab |
| `c` / `1`–`9` | New tab / jump to a tab |
| `s` or `-` / `v` | Split below / split right |
| `x` / `z` | Close / zoom the focused pane |
| `r` | Enter resize mode; use unmodified Arrow keys or `h/j/k/l` to resize, then Esc to leave |
| `[` | Enter Herdr copy mode; use PageUp/PageDown, `v` to select, `y` to copy, `q` to leave |
| `]` | Paste the system clipboard into the focused pane (requires `wl-paste`, `xclip`, or `xsel` with clipboard access) |
| `Shift+s` / `Shift+r` | Open settings / reload configuration |
| `q` | Detach from Herdr; panes keep running |

`Ctrl+b [` opens outer tmux copy mode. Herdr and tmux copy mode can only scroll history that the terminal application has emitted; they cannot reach a full-screen agent's internal transcript. For Codex, choose **Scrollback** in `/tui` and restart it, or launch once with `codex --no-alt-screen`. For OpenCode, use `opencode mini` (or `opencode mini --continue` to resume the last session) for terminal scrollback. Otherwise use PageUp/PageDown or the mouse wheel inside the agent's own view.

Run `select-config` to select terminal fonts and zsh, Vim, or tmux themes. Inside tmux, theme pickers open in a popup and preview the selected theme as you move in temporary tmux, Vim, or zsh windows behind the picker. Press Enter to save or `q` to leave without saving. Outside tmux, use `p` to open the existing preview and Right or Enter to save.

Optional machine-specific settings can be added to `~/.vimrc.local`, `~/.tmux.conf.local`, and `~/.zshrc.local`. They load after the repository configuration and are not overwritten by the installer.

The optional `user-install.sh` hook runs after verification. Reserve it for machine-specific commands.

Docker, Conda, and Nerd Font installation run by default and skip software that is already installed. Set `INSTALL_DOCKER=false`, `INSTALL_CONDA=false`, or `INSTALL_NERD_FONT=false` to skip an installation. Terminal font configuration is the only default prompt; it defaults to no and can be set explicitly with `CONFIGURE_TERMINAL_FONT=true` or `false`.
When enabled, Nerd Font installation downloads the configured `.zip` archive from the latest [Nerd Fonts GitHub release](https://github.com/ryanoasis/nerd-fonts/releases/latest). Set `NERD_FONT_REFRESH=true` to replace an already installed font. Offline installs use a matching `.zip` or `.tar.xz` archive in `sources/`.

The installer uses the pinned fzf 0.74.1 GitHub release artifact rather than the older Ubuntu package. Override it with `FZF_VERSION`. It installs the binary under `~/.local/bin` and enables the native `fzf --zsh` and `fzf --bash` integrations. In zsh, `Ctrl+t` uses fzf to insert a directory.

The installer tracks nvm's `master` branch in `sources/nvm`, installs Node 22, and makes it the default in new interactive Bash and Zsh sessions, including Bash login sessions. Custom `NVM_DIR` values are saved for future sessions. If `source/node-dist/index.tab` exists (or `sources/node-dist/index.tab` under the configured `SRC_ROOT`), the installer serves that distribution cache over loopback HTTP for nvm; otherwise nvm uses its usual mirror. Set `NVM_NODEJS_ORG_MIRROR` when Node releases must come from an internal mirror.

The [base environment spec](conda/environment-base.yml), [direct Python requirements](conda/requirements-base.txt), and [snapshot instructions](conda/README.md) document how to rebuild or inspect Conda base. Run `bash conda/snapshot-base.sh` to capture exact local package versions before changing base. Set `CONDA_CHANNEL` to a base channel URL to install Conda from a mirror. The installer checks both `current_repodata.json` and `repodata.json` for `conda-standalone`.

The installer verifies the account’s configured login shell using `getent`, changes it to Zsh when allowed, and fails if that change fails or the default is still not Zsh. `CHANGE_DEFAULT_SHELL=false` is valid only when Zsh is already the default. After successful installation in a terminal, it starts a fresh interactive Zsh login session. Batch runs verify the default and exit without opening an interactive shell; an installer subprocess cannot replace its parent shell.

# Vim Configuration

This configuration uses [vim-plug](https://github.com/junegunn/vim-plug) as the plugin manager. To install plugins, use:

- `:PlugInstall` – Install new plugins
- `:PlugUpdate` – Update installed plugins

## Custom Shortcuts

### General Key Mappings
- `jj` – Exit insert mode
- `<C-W>z` – Toggle zoom for the current pane
- `<F8>` – Toggle spell check
- `<Leader>s` – Start a search-and-replace with confirmation (ZZWrap function)
- `:w!!` – Save the file with sudo privileges
- `:Man` – Open Unix man pages in Vim
- `cs[char][char]` – Easily change surrounding characters (requires vim-surround plugin)
- `\cs` and `\c<space>` – Comments and uncomments selected code (requires NERD Commenter plugin)

### Pane and Window Management
- `<F4>` – Toggle NERDTree
- `<F3>` – Toggle Tagbar (provides a file structure view)
- `<A-h>`, `<A-j>`, `<A-k>`, `<A-l>` – Switch between Vim splits and tmux panes
- `<A-Left>`, `<A-Down>`, `<A-Up>`, `<A-Right>` – Arrow-key equivalents for Vim/tmux pane navigation

### Terminal Management
- `<C-t>` – Toggle floating terminal window (requires vim-floaterm plugin)
- `Ctrl+b [` – Open tmux copy mode from a regular Vim buffer or Terminal-Normal mode from a Vim terminal
- `Esc` / `Ctrl+c` – Return from Terminal-Normal mode to terminal input
- `v`, then `y` – Select terminal history, copy it to the tmux buffer, and return to terminal input
- Mouse wheel – Scroll Vim terminal history in either direction

## Plugin-Specific Shortcuts

### EasyMotion
- `<Leader>h`, `<Leader>j`, `<Leader>k`, `<Leader>l` – EasyMotion mappings for linewise navigation
- `<Leader><Leader>` – EasyMotion prefix key for jump navigation

### FZF
- `<C-p>` – Open FZF file navigator
- `<C-f>` – Search file content via FZF with ripgrep (`Rg` command)

### ALE (Asynchronous Linting)
- `let g:ale_echo_cursor = 1` – Show errors when hovering over highlighted text
- Custom error formatting:
  - Error: `>>`
  - Warning: `--`

### vim-fugitive
- `<C-g>` – Open Git interface (type `g?` for help)

### Autoformatting
- `<Leader>f` – Autoformat code in visual mode (requires vim-autoformat plugin)
- `:ClangFormatFix` – Format the current C or C++ buffer with clang-format
- `:ClangTidyFix` – Apply clang-tidy fixes using the project compilation database

## Project Completion

Projects opt in by placing `.vim-project.json` at their root. Run `configure-vim-project` there to generate a profile. Python completion, signatures, and diagnostics use Zuban through vim-lsp. C and C++ use clangd through ALE when a compilation database is configured, and Gutentags provides tag completion.

JSON and JSONC files use `vscode-json-language-server`, the language server behind VS Code's built-in JSON support. It provides completion, precise syntax diagnostics, and JSON Schema validation without requiring an editor-specific schema plugin. Errors and warnings appear as signs and are echoed with their full message when the cursor rests on the affected location. Add a `$schema` property containing a schema URL or local path to validate a document against a specific schema; use `:LspDocumentDiagnostics` to list every diagnostic in the current document.

The optional command-line tools include `bat`, a syntax-highlighting `cat` alternative. On Ubuntu the executable is named `batcat`; the shell configuration also exposes it as `bat`.

- `Tab` / `Shift+Tab` – Complete forward/backward; Tab indents after whitespace
- `:ProjectInfo` – Show the active project profile
- `:ProjectCompletionToggle` – Toggle completion for the current buffer
- `:GutentagsToggleEnabled` – Toggle tag generation
- `K` – Show documentation for the symbol under the cursor
- `gd` / `gr` – Go to a definition or list references

## Important Vim Options

### Interface Settings
- `set number` – Show line numbers
- `set relativenumber` – Show relative line numbers
- `set ruler` – Display cursor position
- `set cmdheight=1` – Set command line height to one line

### Indentation and Tabs
- `set expandtab` – Convert tabs to spaces
- `set shiftwidth=4` – Indentation width
- `set softtabstop=4` – Set tab spacing

### Search
- `set ignorecase` – Ignore case in search patterns
- `set smartcase` – Override ignorecase if search pattern has uppercase letters

### Miscellaneous
- `set hidden` – Keep buffers open in the background
- `set lazyredraw` – Optimize screen redraws during macros
- `set scrolloff=1` – Keep 1 line of context around the cursor when scrolling

## Useful Commands

- `:ContextToggle` – Show/hide function context (requires context.vim plugin)
- `:Goyo` – Enter distraction-free mode (requires goyo.vim plugin)
- `:Limelight` – Dim surrounding text to focus on the current line (requires limelight.vim plugin)
- `:AutoFormat` – Run autoformat on current selection or entire file
- `:ClangFormat` – Apply clang-format to current selection or entire file

## Theme

- `set background=dark`
- Default fallback: `colorscheme molokai`
- Run `~/.vim/bin/select-vim-theme` after install to preview and save a theme.
- The selected theme is written to `~/.vim/theme.vim`.
- Bundled theme: `molokai`.
- Popular colorschemes are managed through vim-plug; run `:PlugInstall` if they are not listed.
- Inside tmux, the picker floats over a temporary Vim window and updates it as you move. Use `/` to search, `Right` or `Enter` to save, and `i` to run `PlugInstall --sync` when curated themes are missing. Outside tmux, use `p` to open a preview in Vim.

# WSL Configuration

- `install.sh` enables systemd and OpenSSH inside WSL. SSH, SCP, and rsync-over-SSH become available after restarting WSL.
- Windows drives use DrvFS metadata and per-directory case sensitivity. `%USERPROFILE%\workspace` is available as `~/windows-workspace`.
- Run `windows/setup-wsl-usbip.ps1` from elevated PowerShell to install or update WSL, enable mirrored networking and Windows DNS/proxy integration, allow inbound SSH on port 22, and configure USB/IP.
- Mirrored networking requires Windows 11 22H2 or newer. Restart WSL once with `wsl --shutdown` after configuration changes.
- Linux builds are faster under the WSL filesystem. Use `~/windows-workspace` only when the repository must live on the Windows filesystem.
- `-InstallDockerDesktop` installs Docker Desktop and makes the selected distro the default. Confirm its integration in Docker Desktop settings.
- Git for Windows and Credential Manager integration are configured by default.
- A Windows Ed25519 key is created or reused, authorized in WSL, and SSH password authentication is disabled by default.
- Windows elevation uses native `sudo.exe` inline on Windows 11 24H2 or newer. Windows 10 and older Windows 11 releases use `gsudo.exe` in the current terminal.
- `-WslMemory 8GB -WslProcessors 4 -WslSwap 4GB` sets optional WSL resource limits.
- Windows commands can be launched directly from WSL, for example `explorer.exe .`, `notepad.exe file.txt`, or `powershell.exe -NoProfile -Command Get-Date`.
- Linux `sudo` only elevates Linux processes. Elevate a Windows process with `sudo.exe <command>` on Windows 11 24H2 or `gsudo.exe <command>` on earlier releases.
- Imported distributions, including a Yocto root filesystem, can launch Windows executables when WSL interop, Windows PATH appending, and drive mounting are enabled. Git integration also requires Git in the distribution; SSH setup requires a POSIX shell and OpenSSH server. The Ubuntu `install.sh` package setup does not apply to Yocto images.

# Tmux Configuration

## Important Tmux Options
- `set-window-option -g mode-keys vi` - Enables Vi key bindings in Tmux copy mode
- `set-window-option -g automatic-rename` - Automatically renames windows based on the running command
- `bind {c|v|s} new-window {-c|-h -c|-v -c} "#{pane_current_path}"` - Opens new windows and panes in the current working directory
- `set -g history-limit 50000` - Expands the scrollback buffer size.
- `setw -g mouse on` - Allows mouse interactions for pane selection and resizing
- `setw -g monitor-activity on` and `set -g visual-activity on` - Provides visual cues for activity within panes

## Tmux Theme

- Run `~/.tmux/bin/select-tmux-theme` after install to open the ranger-style theme picker.
- The selected theme is written to `~/.tmux/theme.conf`.
- When Herdr is installed, selecting either Yossi variant applies Vim's truecolor Molokai palette to Herdr; the tmux theme uses its existing 256-color approximation. Exact matches for other tmux variants select the matching Herdr built-in theme and remove the managed Molokai colors. Unmatched variants leave Herdr's theme as selected.
- Inside tmux, the picker opens in a popup over a temporary isolated tmux session. Moving through themes changes only that session; quitting leaves your tmux server untouched. Outside tmux, `p` opens an isolated preview session.
- The picker uses columns for theme family, variant, and details. Use arrows or `h/j/k/l` to move, Enter to save, and `q` to quit.
- Yossi's theme is the bundled Molokai-based theme with `Plain` and `Powerline` variants.
- Upstream TPM theme families: `Catppuccin`, `Tokyo Night`, `Dracula`, `Gruvbox`, `Nord`, `OneDark`, `Rose Pine`, and `Solarized`.
- Catppuccin variants: `Latte`, `Frappe`, `Macchiato`, `Mocha`.
- Tokyo Night variants: `Night`, `Storm`, `Moon`, `Day`.
- Yossi's Powerline variant keeps the centered status layout. Upstream themes use their plugin defaults.
- Powerline and upstream icon widgets require the terminal emulator profile to use a Nerd Font, such as `JetBrainsMono Nerd Font Mono`.
- Truecolor is enabled for new tmux clients. Open a new terminal tab/window or detach and reattach tmux after changing terminal/font settings.
- Tmux themes only control tmux UI colors. The main terminal pane background still comes from the terminal emulator profile unless the theme uses transparent/default backgrounds.
- `install.sh` installs `JetBrainsMono Nerd Font Mono` by default and can configure GNOME Terminal when `gsettings` is available. Set `INSTALL_NERD_FONT=false` to skip the font, or `CONFIGURE_TERMINAL_FONT=true` to configure the terminal without a prompt.
- The first interactive zsh session after setup opens the compact Zsh theme picker once; run `select-config --zsh-theme` to reopen it. Oh My Zsh's `theme` command can change themes, but it does not provide this live popup picker.
- Herdr opens its own onboarding on first launch when `onboarding` is unset. Its settings screen includes the theme selector; use `Ctrl+A`, then `Shift+S` to reopen settings with this configuration.

## Tmux Shortcuts and Plugin Usage

### Prefix Key
- **Default Prefix**: `Ctrl+b`

### Key Bindings
- **Navigation**:
  - `M-Left`, `M-Down`, `M-Up`, `M-Right`: Navigate between panes using Alt + arrow keys. If in Vim, sends the corresponding Vim navigation command.
  - `M-h`, `M-j`, `M-k`, `M-l`: Navigate between panes using Alt + Vim direction keys. If in Vim, sends the corresponding Vim navigation command.
  - `Prefix + h/j/k/l` and `Prefix + arrows`: Navigate between panes after the tmux prefix.
  - `Shift + Left` / `Shift + Right`: Switch to the previous or next tmux window.

- **Window and Pane Management**:
  - `c`: Create a new window in the current directory.
  - `v`: Split the current pane horizontally in the same directory.
  - `s`: Split the current pane vertically in the same directory.
  - `r`: Reload the Tmux configuration file.

- **Copy Mode**:
  - `Prefix + [`: Start tmux copy mode, or Vim Terminal-Normal mode when a Vim terminal owns the scrollback.
  - `v`: Begin selection in copy mode.
  - `y`: Copy the selected text and exit copy mode.
  - `Prefix + ]`: Paste from copy mode clipboard

### Plugins
- **Tmux Plugin Manager (TPM)**:
  - `Prefix + I`: Install plugins defined in the configuration.
  
- **Tmux Resurrect**:
  - Automatically saves and restores sessions. Use `Prefix + Ctrl + s` to save and `Prefix + Ctrl + r` to restore.

- **Fuzzy Search**:
  - `Prefix + f`: Open a fuzzy search for commands in Tmux history.

- **Tmux Jump**:
  - `Prefix + j`: Use Easymotion-style jumps to quickly move between panes.

- **Tmux Logging**:
  - `Prefix + Alt + Shift + p`: Save complete history in the current pane.
  - `Prefix + Shift + p`: Toggle logging in the current pane.

- **Tmux FZF**
  - `Prefix + F`: Open a menu to manage your tmux environment and sessions

- **Extrakto**
  - `Prefix + TAB` - Opens a menu that allows you to use command completions from your window history
  
### Miscellaneous
- **Show list of shortcuts**: `Prefix + ?` – Display a list of key bindings.
- **Reload configuration**: `Prefix + :` followed by `source ~/.tmux.conf` – Reload the tmux configuration file.

# Contributing

Feel free to submit issues or pull requests for further improvements to this configuration.

# License

This configuration is open source and available under the MIT License.
