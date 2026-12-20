"""Packages / deps group behavior in the installer TUI."""

import importlib.util
from pathlib import Path
import sys
import unittest
from unittest import mock


ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT / 'bin'))
spec = importlib.util.spec_from_file_location('install_tui', ROOT / 'bin/install-tui.py')
tui = importlib.util.module_from_spec(spec)
spec.loader.exec_module(tui)


class FakeScreen:
    def __init__(self, keys):
        self.keys = iter(keys)
        self.labels = []

    def getmaxyx(self):
        return 20, 100

    def keypad(self, enabled):
        pass

    def erase(self):
        pass

    def addnstr(self, row, column, text, width, attr=0):
        self.labels.append(text[:width])

    def refresh(self):
        pass

    def getch(self):
        return next(self.keys)


class InstallTuiTests(unittest.TestCase):
    def test_group_contains_requested_steps_without_changing_values(self):
        steps = {
            'locale': True,
            'common': False,
            'yocto': True,
            'build-tools': True,
            'quality': False,
            'hardware': False,
            'diagnostics': True,
            'gef': False,
            'kcachegrind': False,
            'completion': True,
            'extra-tools': False,
            'code-search': True,
            'pcb': False,
            'pcb-3d': False,
            'pcb-review': False,
            'verify': True,
        }
        original = steps.copy()
        collapsed = tui.step_entries(steps, False)
        self.assertEqual([name for name, _, _ in collapsed],
                         ['locale', tui.PACKAGE_GROUP, 'verify'])
        expanded = tui.step_entries(steps, True)
        self.assertEqual([name for name, _, _ in expanded],
                         ['locale', tui.PACKAGE_GROUP, *list(steps)[1:-1], 'verify'])
        self.assertEqual(steps, original)
        self.assertEqual(expanded[1][2], 'group')
        self.assertEqual(len(expanded[1][1]), 14)

    def test_group_expands_and_child_toggles_independently(self):
        config = {'steps': {'common': False, 'quality': True, 'verify': False},
                  'settings': {'OFFLINE_MODE': 'true'}}
        screen = FakeScreen([10, ord('j'), ord(' '), ord('k'), 10, ord('q')])
        with mock.patch.object(tui.curses, 'curs_set'):
            with mock.patch.object(tui, 'draw_panel_border'):
                self.assertFalse(tui.run(screen, Path('unused.json'), config))
        self.assertTrue(config['steps']['common'])
        self.assertTrue(config['steps']['quality'])
        self.assertFalse(config['steps']['verify'])
        self.assertTrue(any('[+] Packages / deps' in label for label in screen.labels))
        self.assertTrue(any('[-] Packages / deps' in label for label in screen.labels))


if __name__ == '__main__':
    unittest.main()
