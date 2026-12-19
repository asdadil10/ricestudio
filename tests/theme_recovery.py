"""Crash states in the theme half of combined desktop recovery."""
import base64
from pathlib import Path
import sys
import tempfile
import unittest
from unittest.mock import patch

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / 'src'))
import theme_worker as worker


def encoded(value):
    return base64.b64encode(value).decode()


class Recovery(unittest.TestCase):
    def setUp(self):
        tmp = tempfile.TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        self.config = Path(tmp.name)
        self.current = self.config / 'current'
        self.folder = self.config / 'omarchy/themes/demo'
        self.journal = self.config / 'ricestudio/preview.json'
        self.palette = self.folder / 'colors.toml'
        self.extra = self.folder / 'kitty.conf'
        self.record = self.config / 'ricestudio/themes/demo.json'
        worker.put(self.current / 'theme.name', b'demo')
        worker.put(self.palette, b'new')
        worker.put(self.extra, b'overlay')
        worker.store(self.journal, dict(slug='demo', pending=True,
            before={'colors.toml': encoded(b'old'), 'kitty.conf': None},
            intended={'colors.toml': encoded(b'new'), 'kitty.conf': encoded(b'overlay')},
            changes_record=True, record_before={}, record_after={'inputs': {}}))

    def recover(self, cmd='/usr/bin/true'):
        worker.run(self.config, self.current, cmd, dict(action='recover', slug='demo'))

    def test_interrupted_between_restores(self):
        original = worker.put
        def interrupt(path, data):
            if path == self.extra:
                raise InterruptedError()
            original(path, data)
        with patch.object(worker, 'put', interrupt), self.assertRaises(InterruptedError):
            self.recover()
        self.assertEqual(self.palette.read_bytes(), b'old')
        self.assertTrue(self.journal.exists())
        self.recover()
        self.assertFalse(self.extra.exists())
        self.assertFalse(self.journal.exists())

    def test_refresh_failed_after_restoring_files(self):
        with self.assertRaises(RuntimeError):
            self.recover('/usr/bin/false')
        self.assertTrue(self.journal.exists())
        self.assertEqual(self.palette.read_bytes(), b'old')
        self.recover()
        self.assertFalse(self.journal.exists())

    def test_secondary_file_conflict_prevents_partial_restore(self):
        worker.put(self.extra, b'personal')
        with self.assertRaises(ValueError):
            self.recover()
        self.assertEqual(self.extra.read_bytes(), b'personal')
        self.assertEqual(self.palette.read_bytes(), b'new')
        self.assertTrue(self.journal.exists())

    def test_record_conflict_blocks_restore(self):
        worker.store(self.record, {'external': True})
        with self.assertRaises(ValueError):
            self.recover()
        self.assertEqual(worker.read(self.record), {'external': True})
        self.assertEqual(self.palette.read_bytes(), b'new')
        self.assertTrue(self.journal.exists())


if __name__ == '__main__':
    unittest.main()
