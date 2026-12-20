"""Exercise installer helpers with local fixtures and no account changes."""
import os
from pathlib import Path
import subprocess
import tarfile
import tempfile
import unittest
import zipfile


INSTALL = (Path(__file__).resolve().parents[1] / 'install.sh').read_text()


def function(name, next_name):
    start = INSTALL.index(name + '() {')
    end = INSTALL.index('\n' + next_name + '() {', start)
    return INSTALL[start:end]


class InstallerHelperTests(unittest.TestCase):
    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory()
        self.addCleanup(self.tmp.cleanup)
        self.root = Path(self.tmp.name)

    def run_bash(self, script, env):
        return subprocess.run(['bash', '-c', script], env={**os.environ, **env},
                              text=True, capture_output=True, timeout=15)

    def test_pcb_python_skips_incompatible_candidates(self):
        old = self.root / 'old'
        new = self.root / 'new'
        for path, status in ((old, 1), (new, 0)):
            path.write_text(f'#!/bin/sh\nexit {status}\n')
            path.chmod(0o755)
        helper = function('pcb_review_python', 'install_group_python')
        result = self.run_bash(helper + '\npcb_review_python "$OLD" "$NEW"',
                               dict(OLD=str(old), NEW=str(new)))
        self.assertEqual(result.stdout.strip(), str(new))
        result = self.run_bash(helper + '\npcb_review_python "$OLD"', dict(OLD=str(old)))
        self.assertNotEqual(result.returncode, 0)
        self.assertIn('PCB_REVIEW_PYTHON', result.stderr)

    def test_nvm_on_bash_with_and_without_local_mirror(self):
        nvm_dir = self.root / 'nvm'
        nvm_dir.mkdir()
        (nvm_dir / 'nvm.sh').write_text('''nvm() {
    case "$1" in
        install)
            [ "$2" = 22 ] || return 11
            case $- in *u*) return 12 ;; esac
            if [ "$LOCAL_MIRROR" = true ]; then
                [ "$(curl -fsS "$NVM_NODEJS_ORG_MIRROR/index.tab")" = fixture ] || return 13
            else
                [ "$NVM_NODEJS_ORG_MIRROR" = 'http://example.invalid' ] || return 14
            fi
            [ "$FAIL_INSTALL" != true ] || return 15 ;;
        alias) [ "$2" = default ] && [ "$3" = 22 ] || return 16 ;;
        use) NVM_BIN="$NVM_DIR/versions/node/v22/bin" ;;
        version) printf 'v22.0.0\\n' ;;
        *) return 17 ;;
    esac
}
''')
        script = ('set -euo pipefail\nclone_or_update() { :; }\nrsync() { :; }\n'
                  + function('install_nvm', 'configure_shell_startup')
                  + '\ninstall_nvm\nprintf "PATH_HEAD=%s\\n" "${PATH%%:*}"\n')
        for local_mirror, fail in ((False, False), (True, False), (True, True)):
            with self.subTest(local_mirror=local_mirror, fail=fail):
                repo = self.root / ('local' if local_mirror else 'remote')
                repo.mkdir(exist_ok=True)
                if local_mirror:
                    cache = repo / 'source' / 'node-dist'
                    cache.mkdir(parents=True, exist_ok=True)
                    (cache / 'index.tab').write_text('fixture\n')
                env = dict(REPO_DIR=str(repo), SRC_ROOT=str(repo / 'sources'),
                           NVM_DIR=str(nvm_dir), NVM_SRC_DIR=str(nvm_dir), NVM_REF='master',
                           OFFLINE_MODE='false', LOCAL_MIRROR=str(local_mirror).lower(),
                           FAIL_INSTALL=str(fail).lower(),
                           NVM_NODEJS_ORG_MIRROR='http://example.invalid')
                result = self.run_bash(script, env)
                self.assertEqual(result.returncode != 0, fail, result.stderr)
                if not fail:
                    self.assertIn(f'PATH_HEAD={nvm_dir}/versions/node/v22/bin', result.stdout)

    def test_conda_seed_retries_full_repodata(self):
        script = '''set -euo pipefail
curl() {
    local url='' output=''
    while [ "$#" -gt 0 ]; do
        case "$1" in
            -o) output="$2"; shift 2 ;;
            -*) shift ;;
            *) url="$1"; shift ;;
        esac
    done
    case "$url" in
        */current_repodata.json) printf '{"packages":{}}\\n' > "$output" ;;
        */repodata.json) printf '{"packages.conda":{"conda-standalone-1_single_0.conda":{"name":"conda-standalone","build":"_single_0","timestamp":1}}}\\n' > "$output" ;;
        */conda-standalone-1_single_0.conda) printf 'archive\\n' > "$output" ;;
        *) return 8 ;;
    esac
}
''' + function('seed_conda_standalone', 'install_conda') + '''
archive="$(seed_conda_standalone linux-64 "$TMP_DIR")"
[ "$archive" = "$TMP_DIR/conda-standalone-1_single_0.conda" ]
[ "$(cat "$archive")" = archive ]
'''
        result = self.run_bash(script, dict(CONDA_CHANNEL='http://example.invalid/pkgs/main',
                                             TMP_DIR=str(self.root)))
        self.assertEqual(result.returncode, 0, result.stderr)

    def test_conda_bootstrap_uses_channel_and_ca_bundle(self):
        executable = self.root / 'standalone_conda' / 'conda.exe'
        executable.parent.mkdir()
        executable.write_text('#!/bin/sh\nprintf "%s\\n" "$REQUESTS_CA_BUNDLE" "$@" > "$CAPTURE"\n')
        executable.chmod(0o755)
        archive = self.root / 'conda-standalone-1_single_0.tar.bz2'
        with tarfile.open(archive, 'w:bz2') as tar:
            tar.add(executable, arcname='standalone_conda/conda.exe')
        script = '''set -euo pipefail
find_source_file() { printf '%s\\n' "$ARCHIVE"; }
install_conda_shortcuts() { :; }
lock_base_pip() { :; }
''' + function('install_conda', 'maybe_install_conda') + '\ninstall_conda\n'
        capture = self.root / 'conda-args'
        ca_bundle = self.root / 'fronting-ca.pem'
        result = self.run_bash(script, dict(ARCHIVE=str(archive), CAPTURE=str(capture),
                                             CONDA_DIR=str(self.root / 'conda'),
                                             CONDA_CHANNEL='https://mirror.example/pkgs/main',
                                             REQUESTS_CA_BUNDLE=str(ca_bundle),
                                             INSTALL_MAMBA='false', OFFLINE_MODE='true'))
        self.assertEqual(result.returncode, 0, result.stderr)
        args = capture.read_text().splitlines()
        self.assertEqual(args[0], str(ca_bundle))
        self.assertIn('https://mirror.example/pkgs/main', args)
        self.assertIn('--repodata-fn', args)
        self.assertIn('repodata.json', args)

    def test_existing_conda_installs_missing_mamba(self):
        conda_dir = self.root / 'conda'
        (conda_dir / 'bin').mkdir(parents=True)
        conda = conda_dir / 'bin/conda'
        conda.write_text('#!/bin/sh\nprintf "%s\\n" "$@" > "$CAPTURE"\n')
        conda.chmod(0o755)
        script = ('set -euo pipefail\ninstall_conda_shortcuts() { :; }\nlock_base_pip() { :; }\n'
                  + function('install_conda', 'maybe_install_conda') + '\ninstall_conda\n')
        capture = self.root / 'mamba-args'
        result = self.run_bash(script, dict(CONDA_DIR=str(conda_dir), CAPTURE=str(capture),
                                             INSTALL_MAMBA='true', OFFLINE_MODE='false',
                                             MAMBA_CHANNEL='conda-forge'))
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertIn('mamba', capture.read_text().splitlines())

    def test_existing_docker_adds_user_to_group(self):
        script = '''set -euo pipefail
should_run() { return 0; }
docker() { :; }
add_user_to_group() { printf '%s:%s\\n' "$1" "$2"; }
''' + function('step_docker', 'step_groups') + '\nstep_docker\n'
        result = self.run_bash(script, dict(INSTALL_DOCKER='true', INSTALL_USER='tester'))
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertIn('tester:docker', result.stdout)

    def test_anavim_replaces_only_legacy_neovim_config(self):
        neovim_dir = self.root / 'nvim'
        neovim_dir.mkdir()
        (neovim_dir / 'init.vim').write_text('legacy vim config\n')
        script = '''set -euo pipefail
normalize_repo_url() { local value="$1"; value="${value#https://github.com/}"; printf '%s\\n' "${value%.git}"; }
clone_or_update() {
    printf '%s\\n' "$1" "$3" > "$CAPTURE"
    mkdir -p "$2/lua"
    printf 'anavim\\n' > "$2/init.lua"
    printf "use {'nvim-treesitter/nvim-treesitter', run = ':TSUpdate'}\\n" > "$2/lua/plugins.lua"
}
bootstrap_anavim_plugins() { :; }
''' + function('install_anavim', 'bootstrap_anavim_plugins') + '\ninstall_anavim\n'
        capture = self.root / 'anavim-args'
        env = dict(NVIM_CONFIG_DIR=str(neovim_dir), ANAVIM_REF='main', CAPTURE=str(capture),
                   REPO_DIR=str(Path(__file__).resolve().parents[1]))
        result = self.run_bash(script, env)
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertEqual((self.root / 'nvim.bak/init.vim').read_text(), 'legacy vim config\n')
        self.assertEqual((neovim_dir / 'init.lua').read_text(), 'anavim\n')
        self.assertEqual(capture.read_text().splitlines(),
                         ['https://github.com/yossizap/anavim.git', 'main'])

    def test_anavim_preserves_unrelated_git_checkout(self):
        neovim_dir = self.root / 'nvim'
        neovim_dir.mkdir()
        subprocess.run(['git', 'init', '-q', str(neovim_dir)], check=True)
        subprocess.run(['git', '-C', str(neovim_dir), 'remote', 'add', 'origin',
                        'https://github.com/example/other.nvim.git'], check=True)
        script = '''set -euo pipefail
normalize_repo_url() { local value="$1"; value="${value#https://github.com/}"; printf '%s\\n' "${value%.git}"; }
clone_or_update() { return 99; }
bootstrap_anavim_plugins() { :; }
''' + function('install_anavim', 'bootstrap_anavim_plugins') + '\ninstall_anavim\n'
        result = self.run_bash(script, dict(NVIM_CONFIG_DIR=str(neovim_dir), ANAVIM_REF='main'))
        self.assertEqual(result.returncode, 1)
        self.assertIn('different Git checkout', result.stderr)
        self.assertTrue((neovim_dir / '.git').exists())

    def test_anavim_preserves_local_commits(self):
        neovim_dir = self.root / 'nvim'
        neovim_dir.mkdir()
        subprocess.run(['git', 'init', '-q', str(neovim_dir)], check=True)
        subprocess.run(['git', '-C', str(neovim_dir), 'config', 'user.name', 'Test'], check=True)
        subprocess.run(['git', '-C', str(neovim_dir), 'config', 'user.email', 'test@example.com'], check=True)
        (neovim_dir / 'lua').mkdir()
        plugins = neovim_dir / 'lua/plugins.lua'
        plugins.write_text("use {'nvim-treesitter/nvim-treesitter', branch = 'master', run = ':TSUpdate'}\n")
        subprocess.run(['git', '-C', str(neovim_dir), 'add', '.'], check=True)
        subprocess.run(['git', '-C', str(neovim_dir), 'commit', '-qm', 'base'], check=True)
        subprocess.run(['git', '-C', str(neovim_dir), 'branch', '-m', 'main'], check=True)
        subprocess.run(['git', '-C', str(neovim_dir), 'update-ref', 'refs/remotes/origin/main', 'HEAD'], check=True)
        subprocess.run(['git', '-C', str(neovim_dir), 'remote', 'add', 'origin',
                        'https://github.com/yossizap/anavim.git'], check=True)
        (neovim_dir / 'init.lua').write_text('local change\n')
        subprocess.run(['git', '-C', str(neovim_dir), 'add', '.'], check=True)
        subprocess.run(['git', '-C', str(neovim_dir), 'commit', '-qm', 'local'], check=True)
        head = subprocess.check_output(['git', '-C', str(neovim_dir), 'rev-parse', 'HEAD'], text=True)
        script = '''set -euo pipefail
normalize_repo_url() { local value="$1"; value="${value#https://github.com/}"; printf '%s\n' "${value%.git}"; }
clone_or_update() { return 99; }
bootstrap_anavim_plugins() { :; }
''' + function('install_anavim', 'bootstrap_anavim_plugins') + '\ninstall_anavim\n'
        result = self.run_bash(script, dict(NVIM_CONFIG_DIR=str(neovim_dir), ANAVIM_REF='main',
                                            REPO_DIR=str(Path(__file__).resolve().parents[1])))
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertEqual(subprocess.check_output(['git', '-C', str(neovim_dir), 'rev-parse', 'HEAD'],
                                                 text=True), head)

    def test_anavim_preserves_existing_backup(self):
        neovim_dir = self.root / 'nvim'
        neovim_dir.mkdir()
        (neovim_dir / 'init.lua').write_text('old config\n')
        old_backup = self.root / 'nvim.bak'
        old_backup.mkdir()
        (old_backup / 'marker').write_text('keep\n')
        script = '''set -euo pipefail
clone_or_update() {
    mkdir -p "$2/lua"
    printf "use {'nvim-treesitter/nvim-treesitter', run = ':TSUpdate'}\\n" > "$2/lua/plugins.lua"
}
bootstrap_anavim_plugins() { :; }
''' + function('install_anavim', 'bootstrap_anavim_plugins') + '\ninstall_anavim\n'
        result = self.run_bash(script, dict(NVIM_CONFIG_DIR=str(neovim_dir), ANAVIM_REF='main',
                                            REPO_DIR=str(Path(__file__).resolve().parents[1])))
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertEqual((old_backup / 'marker').read_text(), 'keep\n')
        backups = list(self.root.glob('nvim.bak.*'))
        self.assertEqual(len(backups), 1)
        self.assertEqual((backups[0] / 'init.lua').read_text(), 'old config\n')

    def test_anavim_bootstrap_installs_only_missing_parsers(self):
        tools = self.root / 'bin'
        tools.mkdir()
        parser_dir = self.root / 'share/nvim/site/pack/packer/start/nvim-treesitter/parser'
        parser_dir.mkdir(parents=True)
        (parser_dir / 'bash.so').write_text('installed')
        nvim = tools / 'nvim'
        nvim.write_text('''#!/usr/bin/env bash
printf '%s\\n' "$@" >> "$CAPTURE"
for argument in "$@"; do
    case "$argument" in
        '+TSInstallSync! '*)
            for parser in ${argument#'+TSInstallSync! '}; do
                touch "$PARSER_DIR/$parser.so"
            done ;;
    esac
done
''')
        nvim.chmod(0o755)
        script = '''set -euo pipefail
clone_or_update() { :; }
install_tree_sitter_cli() { :; }
''' + function('bootstrap_anavim_plugins', 'install_tree_sitter_cli') + '\nbootstrap_anavim_plugins\n'
        capture = self.root / 'nvim-args'
        result = self.run_bash(script, dict(PATH=str(tools) + ':' + os.environ['PATH'],
                                            XDG_DATA_HOME=str(self.root / 'share'),
                                            HOME=str(self.root), REPO_DIR=str(self.root),
                                            NVIM_CONFIG_DIR=str(self.root / 'config'),
                                            PARSER_DIR=str(parser_dir), CAPTURE=str(capture),
                                            OFFLINE_MODE='false'))
        self.assertEqual(result.returncode, 0, result.stderr)
        args = capture.read_text()
        self.assertIn('+TSInstallSync! c cpp json lua python swift', args)
        self.assertNotIn('+TSInstallSync! bash', args)
        self.assertTrue((parser_dir / 'swift.so').exists())

    def test_nerd_font_uses_latest_zip_release(self):
        archive = self.root / 'JetBrainsMono.zip'
        with zipfile.ZipFile(archive, 'w') as bundle:
            bundle.writestr('JetBrainsMonoNerdFontMono-Regular.ttf', b'font')
        start = INSTALL.index('install_nerd_font() (')
        end = INSTALL.index('\nconfigure_terminal_font() {', start)
        script = '''set -euo pipefail
find_source_file() { printf '%s\\n' "$ARCHIVE"; }
fc-cache() { :; }
curl() {
    [ "$4" = 'https://github.com/ryanoasis/nerd-fonts/releases/latest/download/JetBrainsMono.zip' ] || return 7
    cp "$ARCHIVE" "$6"
}
''' + INSTALL[start:end] + '''
install_nerd_font
test -f "$USER_FONT_DIR/JetBrainsMonoNerdFontMono-Regular.ttf"
'''
        for offline in ('false', 'true'):
            with self.subTest(offline=offline):
                env = dict(ARCHIVE=str(archive), OFFLINE_MODE=offline,
                           NERD_FONT_NAME='JetBrainsMono', NERD_FONT_REFRESH='true',
                           NERD_FONT_FAMILY='JetBrainsMono Nerd Font Mono',
                           USER_FONT_DIR=str(self.root / offline))
                result = self.run_bash(script, env)
                self.assertEqual(result.returncode, 0, result.stderr)


if __name__ == '__main__':
    unittest.main()
