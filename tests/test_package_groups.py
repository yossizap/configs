"""Check that installer package groups and generated requirements stay aligned."""
import importlib.util
import json
from pathlib import Path
import sys
import unittest


ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT / 'bin'))
spec = importlib.util.spec_from_file_location(
    'render_base_requirements', ROOT / 'bin/render-base-requirements.py')
renderer = importlib.util.module_from_spec(spec)
spec.loader.exec_module(renderer)
spec = importlib.util.spec_from_file_location('install_tui', ROOT / 'bin/install-tui.py')
tui = importlib.util.module_from_spec(spec)
spec.loader.exec_module(tui)


class PackageGroupTests(unittest.TestCase):
    def test_every_package_toggle_has_an_apt_manifest(self):
        names = {p.stem for p in (ROOT / 'packages/groups').glob('*.apt')}
        self.assertEqual(names, set(tui.PACKAGE_STEPS))
        self.assertTrue((ROOT / 'packages/groups/completion.optional-apt').is_file())
        self.assertTrue((ROOT / 'packages/groups/extra-tools.optional-apt').is_file())

    def test_selected_python_requirements_follow_toggles(self):
        config = json.loads((ROOT / 'install-config.json').read_text())
        config['steps'] = {name: False for name in config['steps']}
        config['steps']['quality'] = True
        config['steps']['completion'] = True
        selected = renderer.render(config, ROOT / 'conda')
        self.assertIn('ruff==', selected)
        self.assertIn('zuban==', selected)
        self.assertNotIn('PyMuPDF==', selected)
        config['steps']['quality'] = False
        config['settings']['INSTALL_COMPLETION_TOOLS'] = 'false'
        self.assertNotIn('zuban==', renderer.render(config, ROOT / 'conda'))
        self.assertNotIn('ruff==', renderer.render(config, ROOT / 'conda'))


if __name__ == '__main__':
    unittest.main()
