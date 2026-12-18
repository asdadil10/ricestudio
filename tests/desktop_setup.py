"""Exercise first-run setup without a running shell or a real user profile."""
from pathlib import Path
import sys
import tempfile
import unittest
from unittest.mock import patch

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT / 'src'))
from setup_desktop import setup, WIDGET
from theme_worker import migrate, put, read, store


class DesktopSetup(unittest.TestCase):
    def setUp(self):
        temp = tempfile.TemporaryDirectory()
        self.addCleanup(temp.cleanup)
        self.stock = Path(temp.name) / 'stock'
        self.config = Path(temp.name) / 'new user/.config'
        self.hypr = self.config / 'hypr/hyprland.lua'
        self.shell = self.config / 'omarchy/shell.json'
        self.plugin = self.config / 'omarchy/plugins' / WIDGET
        put(self.hypr, b'-- Personal configuration\n')
        store(self.stock / 'config/omarchy/shell.json', {
            'bar': {'layout': {'left': [{'id': 'omarchy.menu'}, {'id': 'omarchy.workspaces'}]}}})

    def install(self):
        setup(self.config, self.stock, ROOT / 'integration')

    def test_fresh_and_repeat(self):
        colors = self.config / 'omarchy/shell.toml'
        put(colors, b'[bar]\ntext = "#abcdef"\n')
        migrate(self.config)
        self.install()
        self.install()
        self.assertEqual(colors.read_bytes(), b'[bar]\ntext = "#abcdef"\n')
        self.assertEqual(self.hypr.read_text().count('rice-studio.lua'), 1)
        self.assertEqual(read(self.shell)['bar']['layout']['left'], [{'id': 'omarchy.menu'}, {'id': WIDGET}])
        self.assertEqual(read(self.plugin / 'manifest.json')['id'], WIDGET)
        self.assertEqual(len(list((self.config / 'ricestudio/backups').glob('setup-*'))), 1)

    def test_custom_layout_and_backup(self):
        data = {'dock': {'pinned': ['app']}, 'bar': {'layout': {
            'right': [{'id': 'omarchy.workspaces', 'size': 10}], 'tray': [{'id': 'custom'}]}}}
        store(self.shell, data)
        self.install()
        backup = next((self.config / 'ricestudio/backups').glob('setup-*'))
        self.assertEqual(read(backup / 'omarchy/shell.json'), data)
        data['bar']['layout']['right'][0]['id'] = WIDGET
        self.assertEqual(read(self.shell), data)

    def test_rollback(self):
        def fail_on_loader(path, data):
            if path == self.hypr:
                raise OSError('write failed')
            put(path, data)
        with patch('setup_desktop.put', fail_on_loader), self.assertRaises(OSError):
            self.install()
        self.assertFalse(self.shell.exists())
        self.assertFalse((self.plugin / 'manifest.json').exists())
        self.assertEqual(self.hypr.read_bytes(), b'-- Personal configuration\n')

    def test_conflict(self):
        put(self.plugin / 'Strip.qml', b'custom widget')
        with self.assertRaises(ValueError):
            self.install()
        self.assertFalse(self.shell.exists())
        self.assertEqual((self.plugin / 'Strip.qml').read_bytes(), b'custom widget')


if __name__ == '__main__':
    unittest.main()
