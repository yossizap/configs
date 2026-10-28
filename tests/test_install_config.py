"""Check that config selection and shell loading remain safe for automation."""
import json
import os
from pathlib import Path
import subprocess
import tempfile
import unittest


ROOT = Path(__file__).resolve().parents[1]


class InstallConfigTests(unittest.TestCase):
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


if __name__ == '__main__':
    unittest.main()
