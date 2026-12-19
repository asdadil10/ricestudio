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

    def test_unsupported_and_ambiguous(self):
        for content in (b'-- disabled rice-studio.lua', b''):
            with self.subTest(content=content):
                put(self.hypr, content)
                with self.assertRaises(ValueError):
                    self.install()
                self.assertFalse(self.shell.exists())
                self.assertFalse(self.plugin.exists())

    def test_symlinked_hook_and_unknown_hook(self):
        hook = self.config / 'omarchy/hooks/theme-set.d/90-ricestudio-colors'
        hook.parent.mkdir(parents=True)
        hook.symlink_to(self.hypr)
        with self.assertRaises(ValueError):
            self.install()
        hook.unlink()
        put(hook, b'personal')
        with self.assertRaises(ValueError):
            self.install()
        self.assertEqual(hook.read_bytes(), b'personal')
        self.assertFalse(self.shell.exists())

    def test_no_widget_and_invalid_layout(self):
        store(self.shell, {'bar': {'layout': {'left': 'invalid'}}})
        with self.assertRaises(ValueError):
            self.install()
        store(self.shell, {'bar': {'layout': {'left': ['personal']}}})
        self.install()
        self.assertEqual(read(self.shell)['bar']['layout']['left'], ['personal', {'id': WIDGET}])

    def test_remove_after_personal_edits(self):
        from setup_desktop import remove
        self.install()
        put(self.hypr, self.hypr.read_bytes() + b'-- later edit\n')
        data = read(self.shell)
        data['dock'] = {'pinned': ['keep']}
        store(self.shell, data)
        remove(self.config)
        remove(self.config)
        self.assertEqual(self.hypr.read_bytes(), b'-- Personal configuration\n-- later edit\n')
        self.assertEqual(read(self.shell)['dock'], data['dock'])
        self.assertEqual(read(self.shell)['bar']['layout']['left'][-1]['id'], 'omarchy.workspaces')
        self.assertFalse((self.plugin / 'manifest.json').exists())

    def test_modified_widget_survives_removal(self):
        from setup_desktop import remove
        self.install()
        put(self.plugin / 'Strip.qml', b'personal')
        remove(self.config)
        self.assertEqual((self.plugin / 'Strip.qml').read_bytes(), b'personal')
        self.assertFalse(self.shell.exists())
        self.assertNotIn(b'rice-studio.lua', self.hypr.read_bytes())

    def test_upgrade_and_newer_user_edit(self):
        from shutil import copytree
        source = self.stock / 'widget'
        copytree(ROOT / 'integration', source)
        for hook in ('20-ricestudio-wallpapers', '90-ricestudio-colors'):
            put(self.stock / hook, (ROOT / 'cmake' / hook).read_bytes())
        self.install()
        put(source / 'Strip.qml', b'new version')
        setup(self.config, self.stock, source)
        self.assertEqual((self.plugin / 'Strip.qml').read_bytes(), b'new version')
        put(self.plugin / 'Strip.qml', b'user change')
        with self.assertRaises(ValueError):
            setup(self.config, self.stock, source)
        self.assertEqual((self.plugin / 'Strip.qml').read_bytes(), b'user change')

    def test_pending_preview_blocks_setup_and_removal(self):
        from setup_desktop import remove
        self.install()
        journal = self.config / 'ricestudio/desktop-preview.json'
        put(journal, b'pending')
        for operation in (self.install, lambda: remove(self.config)):
            with self.assertRaises(ValueError):
                operation()
        self.assertIn(b'rice-studio.lua', self.hypr.read_bytes())
        self.assertEqual(journal.read_bytes(), b'pending')

    def test_conflict(self):
        put(self.plugin / 'Strip.qml', b'custom widget')
        with self.assertRaises(ValueError):
            self.install()
        self.assertFalse(self.shell.exists())
        self.assertEqual((self.plugin / 'Strip.qml').read_bytes(), b'custom widget')


if __name__ == '__main__':
    unittest.main()
