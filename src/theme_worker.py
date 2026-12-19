"""One short-lived transaction per Omarchy theme change. No background service."""
import base64
import fcntl
import json
import os
from pathlib import Path
import re
import shutil
import signal
import subprocess
import sys
import tempfile
import tomllib


class RefreshInterrupted(RuntimeError):
    pass


def cancel_refresh(*_):
    # A second click must not interrupt the rollback.
    signal.signal(signal.SIGTERM, signal.SIG_IGN)
    raise RefreshInterrupted("Theme refresh canceled")


def run_refresh(args, *, timeout, check=False, **options):
    with subprocess.Popen(args, start_new_session=True, **options) as process:
        try:
            stdout, stderr = process.communicate(timeout=timeout)
        except (RefreshInterrupted, subprocess.TimeoutExpired) as error:
            try:
                os.killpg(process.pid, signal.SIGKILL)
            except ProcessLookupError:
                pass
            process.wait()
            if isinstance(error, subprocess.TimeoutExpired):
                raise RefreshInterrupted("Theme refresh timed out") from error
            raise
        result = subprocess.CompletedProcess(args, process.returncode, stdout, stderr)
        if check:
            result.check_returncode()
        return result


def put(path, data):
    path.parent.mkdir(parents=True, exist_ok=True)
    if path.is_symlink():
        raise ValueError(f"Refusing to replace a symlink at {path}")
    if data is None:
        path.unlink(missing_ok=True)
        return
    with tempfile.NamedTemporaryFile(dir=path.parent, delete=False) as stream:
        stream.write(data)
        stream.flush()
        os.fsync(stream.fileno())
    try:
        if path.exists():
            shutil.copymode(path, stream.name)
        os.replace(stream.name, path)
    finally:
        Path(stream.name).unlink(missing_ok=True)


def store(path, data):
    put(path, json.dumps(data).encode())


def read(path):
    return json.loads(path.read_bytes()) if path.exists() else {}


def migrate(config):
    backup = config / 'ricestudio/backups/pre-0.6'
    if (backup / 'complete').exists():
        return
    shell = config / 'omarchy/shell.toml'
    hypr = config / 'hypr/hyprland.lua'
    studio = config / 'hypr/rice-studio.lua'
    # A fresh desktop can have its own shell colors. Only migrate installations
    # with evidence of Rice Studio's old managed settings.
    if not ((studio.is_file() and studio.read_bytes().startswith(b'-- Managed by Rice Studio'))
            or any((config / f'ricestudio/{key}.json').is_file() for key in ('live', 'saved'))):
        put(backup / 'complete', b'1')
        return
    for path in [shell, hypr, studio, *(config / 'ricestudio').glob('*.json')]:
        dest = backup / path.relative_to(config)
        if path.is_file() and not dest.exists():
            put(dest, path.read_bytes())
    if shell.exists():
        roles = {
            'bar': 'background text active',
            'controls': 'hover-cursor-color hover-cursor-border focus-color focus-border selected-color',
            'popups': 'background border', 'tooltip': 'background border text',
            'notifications': 'background border countdown',
            'launcher': 'background scrim selected-background selected-text selected-border',
            'image-picker': 'selected-border'
        }
        roles['menu'] = roles['launcher']
        section, keep = '', []
        for line in shell.read_text().splitlines(True):
            if line.strip().startswith('['):
                section = line.strip().split(']')[0][1:]
            m = re.fullmatch(r'\s*([\w-]+)\s*=\s*"#[\da-fA-F]{6}"\s*', line)
            if not m or m[1] not in roles.get(section, '').split():
                keep.append(line)
        tomllib.loads(''.join(keep))
        put(shell, ''.join(keep).encode())
    if studio.exists() and studio.read_text().startswith('-- Managed by Rice Studio'):
        put(studio, ''.join(line for line in studio.read_text().splitlines(True)
                            if not line.startswith('hl.config({general={col={')).encode())
    if hypr.exists():
        lua = hypr.read_text()
        if '-- After Hours runs last' in lua and '-- Event-driven motion.' in lua:
            guard = (r'  (?:local activeTheme = themeName:read\("\*l"\)\n  )?'
                     r'local afterHours = (?:activeTheme|themeName:read\("\*l"\)) == "after-hours"'
                     r'(?: or activeTheme == "rice-studio")?\n  themeName:close\(\)\n  if afterHours then\n'
                     r'    dofile\(themeDir \.\. "theme/hyprland.lua"\)')
            lua = re.sub(guard, '  themeName:close()\n  do  -- Rice Studio layout and motion follow every theme\n'
                                '    local colors = loadfile(themeDir .. "theme/hyprland.lua")\n'
                                '    if colors then colors() end', lua)
            put(hypr, lua.encode())
    for name in ('live', 'saved'):
        path = config / f'ricestudio/{name}.json'
        if not path.exists():
            continue
        data = read(path)
        removed = {'accent', 'muted', 'lineColor', 'focusColor', 'edgeColor', 'busyColor',
                   'bar.background', 'bar.text', 'bar.active'}
        for key in removed | {'appearance','baseSurface','baseText','baseAccent','baseMuted','baseBorder','baseAlert'}:
            data.pop(key, None)
        data['_pins'] = ','.join(k for k in data.get('_pins', '').split(',') if k not in removed)
        store(path, data)
    put(backup / 'complete', b'1')


def name(value):
    if not value or value.startswith(('.', '-')) or '/' in value or any(ord(c) < 32 for c in value):
        raise ValueError('Invalid theme name')
    return value


def serialize(source, colors):
    values = dict(colors)
    if values.pop('mode', '') not in ('dark', 'light') or not all(
            re.fullmatch(r'[a-z_0-9]+', k) and re.fullmatch('#[0-9a-fA-F]{6}', v)
            for k, v in values.items()):
        raise ValueError('Invalid palette')
    values['mode'] = colors['mode']
    for role, key in [('active', 'accent'), ('inactive', 'muted')]:
        values[f'hyprland_{role}_border'] = 'rgb(' + colors[key][1:] + ')'
    # Preserve comments and extension roles from the original theme.
    lines = []
    for line in source.splitlines():
        key = line.partition('=')[0].strip()
        if key in values:
            lines.append(f'{key} = "{values.pop(key)}"')
        else:
            lines.append(line)
    lines = [f'{k} = "{v}"' for k, v in values.items()] + lines
    return ('\n'.join(lines) + '\n').encode()


def rendered(config, stock, folder, palette):
    # Omarchy skips templates for files already supplied by the stock theme.
    # Render just those conflicts in a private staging tree for same-name overlays.
    root = stock.parent
    conflicts = [p.stem for p in (root / 'default/themed').glob('*.tpl')
                 if (stock / folder.name / p.stem).is_file() or (folder / p.stem).is_file()]
    result = {'colors.toml': palette}
    # A same-name descriptor suppresses automatic installation of a stock
    # extension. Our theme-set hook then asks Omarchy for its generated theme.
    hook = config / 'omarchy/hooks/theme-set.d/90-ricestudio-colors'
    if hook.is_file() and any((p / 'vscode.json').is_file() for p in (stock / folder.name, folder)):
        result['vscode.json'] = b'{"name":"Omarchy","riceStudioGenerated":true}\n'
    if not conflicts:
        return result
    with tempfile.TemporaryDirectory() as home:
        stage = Path(home) / '.local/state/omarchy/current/next-theme'
        put(stage / 'colors.toml', palette)
        templates = config / 'omarchy/themed'
        if templates.is_dir():
            dest = Path(home) / '.config/omarchy/themed'
            dest.parent.mkdir(parents=True, exist_ok=True)
            dest.symlink_to(templates)
        run_refresh([root / 'bin/omarchy-theme-set-templates'], timeout=15, check=True,
                       env=dict(os.environ, HOME=home, OMARCHY_PATH=str(root)),
                       stdout=subprocess.DEVNULL)
        for key in conflicts:
            if (stage / key).is_file():
                result[key] = (stage / key).read_bytes()
    return result


def capture(folder, keys):
    result = {}
    for key in keys:
        p = folder / name(key)
        if p.is_symlink():
            raise ValueError(f'Cannot edit linked file {key}')
        result[key] = base64.b64encode(p.read_bytes()).decode() if p.exists() else None
    return result


def check_restore(folder, tx):
    # A crash may leave any mix of original and staged files.
    intended = tx.get('intended', {'colors.toml': tx.get('palette')})
    for key, value in capture(folder, tx['before']).items():
        if value != tx['before'][key] and (key not in intended or value != intended[key]):
            raise ValueError(f'Theme changed outside Rice Studio at {folder / key}. '
                             'Review the file and preview.json before retrying recovery.')


def restore(folder, files):
    for key, value in files.items():
        put(folder / name(key), None if value is None else base64.b64decode(value))
    if folder.is_dir() and not any(folder.iterdir()):
        folder.rmdir()


def run(config, current, command, request):
    state = config / 'ricestudio'
    themes = config / 'omarchy/themes'
    stock = Path(os.environ.get('OMARCHY_PATH') or '/usr/share/omarchy') / 'themes'
    journal = state / 'preview.json'
    action = request['action']
    slug = name(request['slug'])
    folder = themes / slug
    record = state / 'themes' / (slug + '.json')

    def active():
        path = current / 'theme.name'
        return path.read_text().strip() if path.exists() else ''

    def apply(target, wallpaper=False):
        env = dict(os.environ, OMARCHY_THEME_WAIT='1')
        if not wallpaper:
            env.update(OMARCHY_THEME_SKIP_BACKGROUND='1', OMARCHY_THEME_SYNC_FROM='rice-studio')
        result = run_refresh([command, 'theme', 'set', target], timeout=25, env=env,
                             stdin=subprocess.DEVNULL, stdout=subprocess.PIPE,
                             stderr=subprocess.PIPE, text=True)
        if result.returncode:
            raise RuntimeError('Omarchy could not apply the theme. ' + result.stderr.strip()[-300:])
        return ' '.join(line for line in result.stderr.splitlines() if 'retint failed' in line.lower())

    old = read(journal)
    if old:
        previous = themes / name(old['slug'])
        if previous.is_symlink():
            raise ValueError('Preview folder is now a symlink')
        if old.get('pending'):
            check_restore(previous, old)
            if old.get('changes_record'):
                prior = state / 'themes' / (old['slug'] + '.json')
                if read(prior) not in (old['record_before'], old.get('record_after', {})):
                    raise ValueError(f'Theme settings changed outside Rice Studio at {prior}')
            restore(previous, old['before'])
            if old.get('changes_record'):
                previous_record = state / 'themes' / (old['slug'] + '.json')
                if old['record_before']:
                    store(previous_record, old['record_before'])
                else:
                    previous_record.unlink(missing_ok=True)
        if old['slug'] != active():
            journal.unlink()
            old = {}
    if action in ('recover', 'revert'):
        if old:
            if old['slug'] == active() and (old.get('pending') or
                    (current / 'theme/colors.toml').read_bytes() == base64.b64decode(old['palette'])):
                apply(old['slug'])
            journal.unlink(missing_ok=True)
        return ''
    if action == 'switch':
        if not any((base / slug).is_dir() for base in (themes, stock)):
            raise ValueError('Theme no longer installed')
        message = apply(slug, True)
        journal.unlink(missing_ok=True)
        return message
    if active() != slug or folder.is_symlink():
        raise ValueError('Theme changed or is linked. Reload before editing.')
    if action not in ('reset', 'preview', 'save'):
        raise ValueError('Unknown theme operation')
    original = read(record)
    if action == 'reset':
        if not original:
            raise ValueError('No original to restore')
        files = original['before']
    else:
        source = next(p for p in (folder / 'colors.toml', stock / slug / 'colors.toml',
                                   current / 'theme/colors.toml') if p.is_file())
        palette = serialize(source.read_text(), request['colors'])
        files = rendered(config, stock, folder, palette)
    before = capture(folder, files)
    if original and any(before.get(k) != v for k, v in original['written'].items() if k in before):
        raise ValueError('Theme files changed outside Rice Studio. Review them before overwriting.')
    if active() != slug:
        raise ValueError('Theme changed during preparation')
    tx = dict(slug=slug, pending=True, before=before,
              palette=base64.b64encode(files.get('colors.toml') or b'').decode() if action != 'reset' else '')
    tx['intended'] = files if action == 'reset' else {
        key: base64.b64encode(value).decode() for key, value in files.items()}
    if action in ('preview', 'save'):
        tx['draft'] = request.get('inputs', {})
    if action in ('save', 'reset'):
        after = {} if action == 'reset' else dict(
            before={**before, **original.get('before', {})},
            written=tx['intended'], inputs=request['inputs'])
        tx.update(changes_record=True, record_before=original, record_after=after)
    store(journal, tx)
    try:
        if action == 'reset':
            restore(folder, files)
        else:
            for key, data in files.items():
                put(folder / key, data)
        # A settled preview already refreshed every application. Committing
        # the identical palette only needs to persist the overlay.
        settled = (action == 'save' and old and not old.get('pending')
                   and old.get('palette') == tx['palette']
                   and (current / 'theme/colors.toml').read_bytes() == files['colors.toml'])
        message = old.get('details', '') if settled else apply(slug)
        if (current / 'theme/vscode.json').exists() and 'VS Code uses the bundled theme.' not in message:
            message = (message + ' VS Code uses the bundled theme.').strip()
        if active() != slug:
            raise ValueError('Another theme was selected')
        check_restore(folder, tx)
        if action == 'preview':
            restore(folder, before)
            store(journal, dict(tx, pending=False, details=message))
        else:
            if action == 'save':
                store(record, after)
            else:
                record.unlink()
            journal.unlink(missing_ok=True)
        return message
    except Exception as error:
        check_restore(folder, tx)
        restore(folder, before)
        if tx.get('changes_record'):
            if original:
                store(record, original)
            else:
                record.unlink(missing_ok=True)
        if isinstance(error, RefreshInterrupted):
            # Omarchy may already have published a palette. Recover the saved
            # theme on retry or next launch, even if the new palette is partial.
            store(journal, tx)
        elif old:
            store(journal, old)
        else:
            journal.unlink(missing_ok=True)
        raise


if __name__ == '__main__':
    try:
        if sys.argv[1] == '--migrate':
            migrate(Path.home() / '.config')
        else:
            signal.signal(signal.SIGTERM, cancel_refresh)
            config, current = map(Path, sys.argv[1:3])
            (config / 'ricestudio').mkdir(parents=True, exist_ok=True)
            with (config / 'ricestudio/theme.lock').open('w') as lock:
                try:
                    fcntl.flock(lock, fcntl.LOCK_EX | fcntl.LOCK_NB)
                except BlockingIOError as error:
                    raise RuntimeError("Another theme change is still in progress") from error
                print(run(config, current, sys.argv[3], json.load(sys.stdin)))
    except Exception as error:
        sys.exit(str(error))
