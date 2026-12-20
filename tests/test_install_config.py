"""Check that config selection and shell loading remain safe for automation."""
import json
import os
from pathlib import Path
import shutil
import subprocess
import tempfile
import unittest


ROOT = Path(__file__).resolve().parents[1]


class InstallConfigTests(unittest.TestCase):
    def test_hardware_and_pcb_require_explicit_selection(self):
        optional = {'hardware', 'pcb', 'pcb-3d', 'pcb-review', 'gef', 'kcachegrind'}
        available = subprocess.check_output(
            ['bash', str(ROOT / 'install.sh'), '--list-steps'], text=True)
        default = subprocess.check_output(
            ['bash', str(ROOT / 'install.sh'), '--dry-run'], text=True)
        self.assertTrue(optional.issubset(available.splitlines()))
        self.assertTrue(optional.isdisjoint(default.splitlines()))
        self.assertTrue({'build-tools', 'quality', 'diagnostics', 'code-search'}
                        .issubset(default.splitlines()))

    def test_yocto_can_be_disabled_independently(self):
        config = json.loads((ROOT / 'install-config.json').read_text())
        self.assertTrue(config['steps']['yocto'])
        config['steps']['yocto'] = False
        with tempfile.TemporaryDirectory() as directory:
            path = Path(directory) / 'config.json'
            path.write_text(json.dumps(config))
            steps = subprocess.check_output(
                ['bash', str(ROOT / 'install.sh'), '--config', str(path), '--dry-run'],
                text=True).splitlines()
        self.assertNotIn('yocto', steps)
        self.assertIn('common', steps)
        self.assertIn('build-tools', steps)

    def test_batch_completion_prints_restart_and_selector_instructions(self):
        with tempfile.TemporaryDirectory() as directory:
            config_path = Path(directory) / 'install.json'
            config = json.loads((ROOT / 'install-config.json').read_text())
            config['steps'] = {name: False for name in config['steps']}
            config_path.write_text(json.dumps(config))
            result = subprocess.run(
                ['bash', str(ROOT / 'install.sh'), '--config', str(config_path), '--all'],
                text=True, capture_output=True, timeout=10, check=True,
            )
            self.assertIn('Windows Terminal on WSL', result.stdout)
            self.assertIn('Log out and back in', result.stdout)
            self.assertIn('select-config', result.stdout)
            self.assertNotIn('Open the theme selectors now?', result.stdout)

    def test_config_selection_and_environment_override(self):
        with tempfile.TemporaryDirectory() as directory:
            config_path = Path(directory) / 'install.json'
            config = json.loads((ROOT / 'install-config.json').read_text())
            config['steps'] = {name: name == 'nvm' for name in config['steps']}
            config['settings']['CONDA_CHANNEL'] = 'https://configured.example/pkgs/main/'
            config_path.write_text(json.dumps(config, sort_keys=True))
            selected = subprocess.run(
                ['bash', str(ROOT / 'install.sh'), '--config', str(config_path), '--dry-run'],
                text=True, capture_output=True, check=True,
            )
            self.assertEqual(selected.stdout.splitlines(), ['nvm'])
            settings = subprocess.run(
                ['python3', str(ROOT / 'bin/install-config.py'), 'shell', str(config_path), str(ROOT)],
                text=True, capture_output=True, check=True,
                env={**os.environ, 'CONDA_CHANNEL': 'https://override.example/pkgs/main'},
            )
            self.assertIn('CONDA_CHANNEL=https://override.example/pkgs/main', settings.stdout)

    def test_config_value_cannot_run_shell_code(self):
        with tempfile.TemporaryDirectory() as directory:
            marker = Path(directory) / 'unexpected'
            config_path = Path(directory) / 'install.json'
            config = json.loads((ROOT / 'install-config.json').read_text())
            config['settings']['NERD_FONT_NAME'] = '$(touch ' + str(marker) + ')'
            config_path.write_text(json.dumps(config))
            result = subprocess.run(
                ['bash', str(ROOT / 'install.sh'), '--config', str(config_path), '--dry-run'],
                text=True, capture_output=True,
            )
            self.assertEqual(result.returncode, 0, result.stderr)
            self.assertFalse(marker.exists())

    def test_sorted_config_runs_in_canonical_order(self):
        with tempfile.TemporaryDirectory() as directory:
            path = Path(directory) / 'install.json'
            config = json.loads((ROOT / 'install-config.json').read_text())
            path.write_text(json.dumps(config, sort_keys=True))
            result = subprocess.run(
                ['bash', str(ROOT / 'install.sh'), '--config', str(path), '--dry-run'],
                text=True, capture_output=True, check=True,
            )
            steps = result.stdout.splitlines()
            self.assertLess(steps.index('nvm'), steps.index('language-server'))
            self.assertLess(steps.index('zsh'), steps.index('shell'))
            self.assertLess(steps.index('vim'), steps.index('verify'))
            self.assertLess(steps.index('skills'), steps.index('code-search'))
            self.assertLess(steps.index('conda'), steps.index('code-search'))
            self.assertLess(steps.index('code-search'), steps.index('verify'))
            self.assertLess(steps.index('verify'), steps.index('user-hook'))
            self.assertEqual(steps[-1], 'refresh-shell')

    def test_disabled_prerequisite_fails_before_running_steps(self):
        with tempfile.TemporaryDirectory() as directory:
            path = Path(directory) / 'install.json'
            config = json.loads((ROOT / 'install-config.json').read_text())
            config['steps'] = {name: name in ('language-server', 'nvm') for name in config['steps']}
            config['steps']['nvm'] = False
            path.write_text(json.dumps(config))
            tool_dir = Path(directory) / 'tools'
            tool_dir.mkdir()
            for name in ('bash', 'python3', 'dirname', 'mktemp', 'rm', 'id'):
                (tool_dir / name).symlink_to(shutil.which(name))
            env = {**os.environ, 'PATH': str(tool_dir)}
            result = subprocess.run(
                ['bash', str(ROOT / 'install.sh'), '--config', str(path), '--dry-run'],
                text=True, capture_output=True, env=env,
            )
            self.assertEqual(result.returncode, 2)
            self.assertIn('requires npm', result.stderr)
            self.assertEqual(result.stdout, '')

    def test_custom_vim_runtime_and_theme_picker_paths(self):
        with tempfile.TemporaryDirectory() as directory:
            home = Path(directory)
            vim_dir = home / 'alternate-vim'
            (vim_dir / 'autoload').mkdir(parents=True)
            (vim_dir / 'colors').mkdir()
            (vim_dir / 'bin').mkdir()
            shutil.copy(ROOT / 'autoload/configs_project.vim', vim_dir / 'autoload')
            shutil.copy(ROOT / 'themes/molokai.vim', vim_dir / 'colors')
            shutil.copy(ROOT / 'bin/select-vim-theme', vim_dir / 'bin')
            shutil.copy(ROOT / 'bin/picker_ui.py', vim_dir / 'bin')
            rc = home / 'vimrc'
            rc.write_text('let g:configs_vim_dir = ' + json.dumps(str(vim_dir)) + '\n'
                          + (ROOT / '.vimrc').read_text())
            output = home / 'runtime'
            result = subprocess.run(
                ['vim', '-Nu', str(rc), '-n', '-es', '-c',
                 f"call writefile([g:configs_vim_dir, &undodir, &runtimepath], '{output}')", '+qa'],
                env={**os.environ, 'HOME': str(home)}, text=True, capture_output=True,
            )
            self.assertEqual(result.returncode, 0, result.stderr)
            values = output.read_text().splitlines()
            self.assertEqual(values[0], str(vim_dir))
            self.assertEqual(values[1], str(vim_dir / 'undo'))
            self.assertTrue(values[2].startswith(str(vim_dir) + ','))
            script = f'''
import runpy
namespace = runpy.run_path({str(vim_dir / 'bin/select-vim-theme')!r})
print(namespace['THEME_FILE'])
print(namespace['REPO_THEME_DIR'])
'''
            picker = subprocess.run(['python3', '-c', script],
                                    env={**os.environ, 'HOME': str(home), 'PYTHONPATH': str(vim_dir / 'bin')},
                                    text=True, capture_output=True, check=True)
            self.assertEqual(picker.stdout.splitlines(),
                             [str(vim_dir / 'theme.vim'), str(vim_dir / 'colors')])

    def test_installed_menu_finds_both_theme_pickers(self):
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory)
            local_bin = root / '.local/bin'
            vim_bin = root / '.vim/bin'
            tmux_bin = root / '.tmux/bin'
            for path in (local_bin, vim_bin, tmux_bin):
                path.mkdir(parents=True)
            for name in ('select-config', 'picker_ui.py'):
                shutil.copy(ROOT / 'bin' / name, local_bin)
            shutil.copy(ROOT / 'bin/select-vim-theme', vim_bin)
            shutil.copy(ROOT / 'bin/select-tmux-theme', tmux_bin)
            (local_bin / 'select-vim-theme').symlink_to(vim_bin / 'select-vim-theme')
            (local_bin / 'select-tmux-theme').symlink_to(tmux_bin / 'select-tmux-theme')
            script = '''import sys, types
sys.path.insert(0, sys.argv[1])
scope = {'__name__': 'test', '__file__': sys.argv[1] + '/select-config'}
exec(compile(open(scope['__file__']).read(), scope['__file__'], 'exec'), scope)
scope['curses'] = types.SimpleNamespace(curs_set=lambda _: None, noecho=lambda: None, cbreak=lambda: None)
choices = iter(['Vim theme', 'Tmux theme', 'Quit'])
scope['choose'] = lambda *args: next(choices)
paths = []
scope['leave_curses_run'] = lambda _screen, argv: paths.append(argv[0])
scope['main'](types.SimpleNamespace(keypad=lambda _: None))
for path in paths:
    print(path)
'''
            result = subprocess.run(['python3', '-c', script, str(local_bin)],
                                    text=True, capture_output=True, check=True)
            self.assertEqual(result.stdout.splitlines(),
                             [str(local_bin / 'select-vim-theme'),
                              str(local_bin / 'select-tmux-theme')])
            self.assertTrue(all(Path(path).resolve().is_file() for path in result.stdout.splitlines()))

    def test_anavim_bootstrap_loads_declarations_before_plugin_config(self):
        if not shutil.which('nvim'):
            self.skipTest('Neovim is not installed')
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory)
            config = root / '.config/nvim'
            (config / 'lua').mkdir(parents=True)
            (config / 'lua/plugins.lua').write_text('''local packer = require('packer').startup(function(use)
  use 'EdenEast/nightfox.nvim'
  use {'nvim-treesitter/nvim-treesitter', run = ':TSUpdate'}
end)
-- plugin specific configs go here
require('missing-plugin-config')
return packer
''')
            packer_dir = root / '.local/share/nvim/site/pack/packer/start/packer.nvim/lua'
            packer_dir.mkdir(parents=True)
            (packer_dir / 'packer.lua').write_text('''local module = {}
function module.startup(declare)
  declare(function(name)
    if type(name) == 'string' then
      local file = assert(io.open(os.getenv('BOOTSTRAP_CAPTURE'), 'w'))
      file:write(name)
      file:close()
    else
      assert(name.branch == 'master')
      assert(name.run == ':TSUpdate')
    end
  end)
  vim.api.nvim_create_user_command('PackerSync', function()
    vim.api.nvim_exec_autocmds('User', { pattern = 'PackerComplete' })
  end, {})
  return module
end
return module
''')
            capture = root / 'declaration'
            env = {**os.environ, 'HOME': str(root),
                   'XDG_CONFIG_HOME': str(root / '.config'),
                   'XDG_DATA_HOME': str(root / '.local/share'),
                   'XDG_CACHE_HOME': str(root / '.cache'),
                   'ANAVIM_CONFIG_DIR': str(config), 'BOOTSTRAP_CAPTURE': str(capture)}
            result = subprocess.run(
                ['nvim', '--headless', '-u', str(ROOT / 'bin/bootstrap-anavim.lua'), '+PackerSync'],
                env=env, text=True, capture_output=True, timeout=10,
            )
            self.assertEqual(result.returncode, 0, result.stderr)
            self.assertEqual(capture.read_text(), 'EdenEast/nightfox.nvim')

    def test_anavim_patch_is_repeatable(self):
        with tempfile.TemporaryDirectory() as directory:
            path = Path(directory) / 'plugins.lua'
            path.write_text("use {'nvim-treesitter/nvim-treesitter', run = ':TSUpdate'}\n")
            for _ in range(2):
                subprocess.run(['python3', str(ROOT / 'bin/patch-anavim.py'), str(path)],
                               check=True, capture_output=True, text=True)
            self.assertEqual(path.read_text(),
                             "use {'nvim-treesitter/nvim-treesitter', branch = 'master', run = ':TSUpdate'}\n")


if __name__ == '__main__':
    unittest.main()
