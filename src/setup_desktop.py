"""Opt-in first-run integration for an Omarchy desktop with Hyprland Lua."""
import argparse
import base64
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


HOOKS = ('20-ricestudio-wallpapers', '90-ricestudio-colors')
WIDGET_FILES = ('Strip.qml', 'BarWidget.qml', 'manifest.json')
ZONES = ('left', 'centerBegin', 'center', 'centerEnd', 'right', 'tray')


def contents(path):
    return path.read_bytes() if path.exists() else None


def check_path(config, path):
    if any(p.is_symlink() for p in (path, *path.parents) if p.is_relative_to(config)):
        raise ValueError(f'Refusing to change a symlink at {path}')


def assets(config):
    return {**{config / 'omarchy/plugins' / WIDGET / k: k for k in WIDGET_FILES},
            **{config / 'omarchy/hooks/theme-set.d' / k: k for k in HOOKS}}


def encode(data):
    return None if data is None else base64.b64encode(data).decode()


def apply_changes(config, changes, originals):
    for path in changes:
        check_path(config, path)
    backups = config / 'ricestudio/backups'
    check_path(config, backups)
    backups.mkdir(parents=True, exist_ok=True)
    backup = Path(tempfile.mkdtemp(prefix='setup-', dir=backups))
    for path in changes:
        if originals[path] is not None:
            put(backup / path.relative_to(config), originals[path])
    print(f'Backed up existing files in {backup}')
    written = []
    try:
        for path, data in changes.items():
            check_path(config, path)
            if contents(path) != originals[path]:
                raise ValueError(f'{path} changed during setup')
            put(path, data)
            written.append(path)
            if path.name in HOOKS and data is not None:
                path.chmod(0o755)
    except Exception:
        for path in reversed(written):
            if contents(path) == changes[path]:
                put(path, originals[path])
                if originals[path] is not None and path.name in HOOKS:
                    path.chmod(0o755)
        raise


def inventory(config):
    manifest = config / 'ricestudio/integration.json'
    hypr = config / 'hypr/hyprland.lua'
    shell = config / 'omarchy/shell.json'
    files = {}
    for path in [manifest, hypr, shell, *assets(config)]:
        check_path(config, path)
        files[path] = contents(path)
    for name in ('editor.lock', 'desktop-preview.json', 'preview.json'):
        if (manifest.parent / name).exists():
            raise ValueError(f'Close Rice Studio and resolve pending recovery first ({name}).')
    return manifest, hypr, shell, files


def setup(config, stock, source):
    manifest, hypr, shell, originals = inventory(config)
    overrides = config / 'hypr/rice-studio.lua'
    lua = originals[hypr]
    if not lua or (b'rice-studio.lua' in lua and LOADER not in lua):
        raise ValueError(f'Missing or ambiguous Lua configuration at {hypr}. Review before setup.')
    if overrides.is_symlink() or (overrides.exists() and not overrides.read_bytes().startswith(b'-- Managed by Rice Studio')):
        raise ValueError(f'Unrecognized desktop overrides at {overrides}')
    record = read(manifest)
    changes = {}
    for target, name in assets(config).items():
        folder = source if name in WIDGET_FILES else (
            source.parent / 'cmake' if source.name == 'integration' else source.parent)
        data = (folder / name).read_bytes()
        previous = originals[target]
        if previous != data:
            if previous is not None and record.get(name, {}).get('after') != encode(previous):
                raise ValueError(f'Existing integration differs at {target}. Review before upgrading.')
            changes[target] = data

    root = read(shell)
    bar = root.setdefault('bar', {})
    if 'layout' not in bar:
        bar['layout'] = read(stock / 'config/omarchy/shell.json')['bar']['layout']
    layout = bar['layout']
    if not isinstance(layout, dict) or not any(k in layout for k in ZONES):
        raise ValueError('Unsupported shell layout')
    entries = []
    for zone in ZONES:
        items = layout.get(zone, [])
        if not isinstance(items, list):
            raise ValueError(f'Unsupported shell zone {zone}')
        for i, entry in enumerate(items):
            key = entry if isinstance(entry, str) else entry.get('id') if isinstance(entry, dict) else None
            if not isinstance(key, str):
                raise ValueError(f'Unsupported widget in {zone}')
            entries.append((items, i, key))
    if not any(key == WIDGET for _, _, key in entries):
        for items, i, key in entries:
            if key == 'omarchy.workspaces':
                record['workspace'] = items[i]
                items[i] = dict(items[i], id=WIDGET) if isinstance(items[i], dict) else {'id': WIDGET}
                break
        else:
            layout.setdefault('left', []).append({'id': WIDGET})
        if WIDGET in root.get('disabledPlugins', []):
            root['disabledPlugins'].remove(WIDGET)
            record['disabled'] = True
        changes[shell] = (json.dumps(root, indent=2) + '\n').encode()
    if LOADER not in lua:
        changes[hypr] = lua + LOADER
    if not changes:
        return
    for path, data in changes.items():
        entry = record.setdefault(path.name, {'before': encode(originals[path])})
        entry['after'] = encode(data)
    changes = {manifest: json.dumps(record).encode(), **changes}
    apply_changes(config, changes, originals)


def remove(config):
    manifest, hypr, shell, originals = inventory(config)
    record = read(manifest)
    if not record:
        print('No recorded setup. Pre-existing integration left untouched.')
        return
    changes = {}
    for path in [hypr, shell, *assets(config)]:
        entry = record.get(path.name)
        data = originals[path]
        if not entry or data is None:
            continue
        if encode(data) == entry['after']:
            changes[path] = None if entry['before'] is None else base64.b64decode(entry['before'], validate=True)
        elif path == hypr:
            if LOADER not in data and b'rice-studio.lua' in data:
                raise ValueError(f'Loader edited at {path}. Review before removal.')
            changes[path] = data.replace(LOADER, b'', 1)
        elif path == shell:
            root = json.loads(data)
            layout = root['bar']['layout']
            for zone in ZONES:
                items = layout.get(zone, [])
                for i in reversed(range(len(items))):
                    item = items[i]
                    if (item if isinstance(item, str) else item.get('id')) != WIDGET:
                        continue
                    if 'workspace' in record:
                        items[i] = dict(item, id='omarchy.workspaces') if isinstance(item, dict) else 'omarchy.workspaces'
                    else:
                        items.pop(i)
            if record.get('disabled') and WIDGET not in root.setdefault('disabledPlugins', []):
                root['disabledPlugins'].append(WIDGET)
            changes[path] = (json.dumps(root, indent=2) + '\n').encode()
        else:
            print(f'Preserved modified file at {path}')
    changes[manifest] = None
    apply_changes(config, changes, originals)


def disable_loader(config):
    # Emergency escape from a bad override even with pending journal files.
    path = config / 'hypr/hyprland.lua'
    check_path(config, path)
    lua = path.read_bytes()
    if LOADER not in lua:
        if b'rice-studio.lua' in lua:
            raise ValueError('Unrecognized loader. Review hyprland.lua manually.')
        return
    apply_changes(config, {path: lua.replace(LOADER, b'', 1)}, {path: lua})


if __name__ == '__main__':
    parser = argparse.ArgumentParser()
    actions = parser.add_mutually_exclusive_group()
    actions.add_argument('--disable-loader', action='store_true', help='Disconnect the exact Hyprland loader only')
    actions.add_argument('--remove', action='store_true', help='Disconnect recorded desktop integration')
    args = parser.parse_args()
    try:
        config = Path.home() / '.config'
        if args.disable_loader:
            disable_loader(config)
        elif args.remove:
            remove(config)
        else:
            setup(config, Path(os.environ.get('OMARCHY_PATH') or '/usr/share/omarchy'),
                  Path(__file__).resolve().parent / 'widget')
        print('Sign out and back in to reload desktop integration.')
    except Exception as error:
        sys.exit(str(error))
