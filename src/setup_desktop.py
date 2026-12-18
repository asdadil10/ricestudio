"""Opt-in first-run integration for an Omarchy desktop with Hyprland Lua."""
import json
import os
from pathlib import Path
import sys
import tempfile

from theme_worker import put, read

WIDGET = 'adil.ricestudio'
LOADER = b'''
-- Rice Studio desktop overrides
do
  local studio = loadfile(os.getenv("HOME") .. "/.config/hypr/rice-studio.lua")
  if studio then studio() end
end
'''


def setup(config, stock, source):
    hypr = config / 'hypr/hyprland.lua'
    overrides = config / 'hypr/rice-studio.lua'
    shell = config / 'omarchy/shell.json'
    plugin = config / 'omarchy/plugins' / WIDGET
    lua = hypr.read_bytes()
    if overrides.is_symlink() or (overrides.exists() and not overrides.read_bytes().startswith(b'-- Managed by Rice Studio')):
        raise ValueError(f'Unrecognized desktop overrides at {overrides}')
    changes = {}
    for name in ('Strip.qml', 'BarWidget.qml', 'manifest.json'):
        target = plugin / name
        data = (source / name).read_bytes()
        if target.exists():
            if target.read_bytes() != data:
                raise ValueError(f'Existing widget differs at {target}. Use the upgrade instructions.')
        else:
            changes[target] = data

    root = read(shell)
    bar = root.setdefault('bar', {})
    if 'layout' not in bar:
        bar['layout'] = read(stock / 'config/omarchy/shell.json')['bar']['layout']
    layout = bar['layout']
    zones = ('left', 'centerBegin', 'center', 'centerEnd', 'right', 'tray')
    entries = [(items, i, entry if isinstance(entry, str) else entry.get('id'))
               for zone in zones for items in [layout.get(zone, [])]
               for i, entry in enumerate(items)]
    if not any(key == WIDGET for _, _, key in entries):
        for items, i, key in entries:
            if key == 'omarchy.workspaces':
                items[i] = dict(items[i], id=WIDGET) if isinstance(items[i], dict) else {'id': WIDGET}
                break
        else:
            layout.setdefault('left', []).append({'id': WIDGET})
        if WIDGET in root.get('disabledPlugins', []):
            root['disabledPlugins'].remove(WIDGET)
        changes[shell] = (json.dumps(root, indent=2) + '\n').encode()
    if b'rice-studio.lua' not in lua:
        changes[hypr] = lua.rstrip(b'\n') + b'\n' + LOADER
    if not changes:
        return
    for path in changes:
        if any(part.is_symlink() for part in (path, *path.parents) if part.is_relative_to(config)):
            raise ValueError(f'Refusing to change a symlink at {path}')
    originals = {path: path.read_bytes() if path.exists() else None for path in changes}
    backups = config / 'ricestudio/backups'
    backups.mkdir(parents=True, exist_ok=True)
    backup = Path(tempfile.mkdtemp(prefix='setup-', dir=backups))
    for path, data in originals.items():
        if data is not None:
            put(backup / path.relative_to(config), data)
    print(f'Backed up existing files in {backup}')
    written = []
    try:
        for path, data in changes.items():
            if (path.read_bytes() if path.exists() else None) != originals[path]:
                raise ValueError(f'{path} changed during setup')
            put(path, data)
            written.append(path)
    except Exception:
        for path in reversed(written):
            put(path, originals[path])
        raise


if __name__ == '__main__':
    try:
        setup(Path.home() / '.config', Path(os.environ.get('OMARCHY_PATH') or '/usr/share/omarchy'),
              Path(__file__).resolve().parent / 'widget')
        print('Rice Studio is configured. Sign out and back in to load the desktop integration.')
    except Exception as error:
        sys.exit(str(error))
