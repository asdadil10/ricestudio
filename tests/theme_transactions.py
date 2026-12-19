"""Exercise real Omarchy staging with an isolated HOME and no session hooks."""
from pathlib import Path
import base64
import os
import runpy
import shutil
import subprocess
import tempfile
import tomllib

root = Path(__file__).resolve().parents[1]
worker = runpy.run_path(root / 'src/theme_worker.py')
real = Path.home()
omarchy = Path(os.environ.get('OMARCHY_PATH') or '/usr/share/omarchy')
command = omarchy / 'bin/omarchy'
with tempfile.TemporaryDirectory() as home:
    home = Path(home)
    config = home / '.config'
    current = home / '.local/state/omarchy/current'
    current.mkdir(parents=True)
    runtime = home / 'run'
    runtime.mkdir(mode=0o700)
    os.environ.clear()
    os.environ.update(HOME=str(home), PATH=f'{omarchy}/bin:/usr/bin',
                      OMARCHY_PATH=str(omarchy), OMARCHY_THEME_HEADLESS='1',
                      XDG_RUNTIME_DIR=str(runtime), LANG='C.UTF-8')
    hook = config / 'omarchy/hooks/theme-set.d/90-ricestudio-colors'
    hook.parent.mkdir(parents=True)
    shutil.copyfile(root / 'cmake' / hook.name,hook)
    # Exercise Omarchy's generated VS Code extension in the throwaway home.
    fake = home / 'bin/code'
    fake.parent.mkdir()
    fake.write_text('#!/bin/sh\nexit 1\n')
    fake.chmod(0o700)
    os.environ['PATH'] = str(fake.parent) + ':' + os.environ['PATH']
    for slug in ('after-hours','rice-studio'):
        personal = real / '.config/omarchy/themes' / slug
        if personal.is_dir():
            shutil.copytree(personal, config / 'omarchy/themes' / slug, symlinks=True)
    slugs = sorted(p.parent.name for p in (omarchy / 'themes').glob('*/colors.toml'))
    slugs += sorted(p.parent.name for p in (config / 'omarchy/themes').glob('*/colors.toml'))
    for slug in slugs:
        def change(action):
            return worker['run'](config,current,command,dict(slug=slug, action=action,
                                 colors=colors, inputs={'baseAccent':'#67aabe'}))
        colors = {}
        change('switch')
        path = current / 'theme/colors.toml'
        original = path.read_bytes()
        wallpaper = (current / 'background').resolve()
        colors = {k:v for k,v in tomllib.loads(original.decode()).items()
                  if isinstance(v,str) and (v.startswith('#') or k=='mode')}
        colors['accent'] = '#67aabe'
        user = config / 'omarchy/themes' / slug / 'colors.toml'
        if slug in ('nord','rice-studio','after-hours','catppuccin'):
            change('preview')
            assert not user.exists() or user.read_bytes() == original
            assert b'#67aabe' in path.read_bytes()
            change('recover')
            assert original == path.read_bytes()
        change('save')
        assert user.exists() and user.read_bytes() == path.read_bytes()
        assert tomllib.loads(path.read_text())['accent'] == '#67aabe'
        assert (current / 'theme.name').read_text().strip() == slug
        assert (current / 'background').resolve() == wallpaper and wallpaper.is_file()
        for file in ('shell.toml','kitty.conf','hyprland.lua','neovim.lua'):
            assert '67aabe' in (current / 'theme' / file).read_text().lower(), (slug,file)
        if (omarchy / 'themes' / slug / 'vscode.json').exists():
            # Headless theme set deliberately skips interactive app hooks.
            subprocess.run(['bash',hook,slug],check=True)
            assert not (current / 'theme/vscode.json').exists()
            extension = home / '.vscode/extensions/omarchy-theme/themes/omarchy-color-theme.json'
            assert extension.read_bytes() == (current / 'theme/vscode-theme.json').read_bytes()
        if slug == 'nord':
            # Simulate interruption after the save record was written but
            # before the transaction journal was removed.
            state = config / 'ricestudio'
            saved = state / 'themes/nord.json'
            journal = state / 'preview.json'
            record = worker['read'](saved)
            worker['store'](journal, dict(slug=slug, pending=True,
                                        before=record['before'], intended=record['written'],
                                        record_after=record, changes_record=True,
                                        record_before={}, palette=base64.b64encode(path.read_bytes()).decode()))
            change('recover')
            assert not saved.exists() and not user.exists() and not journal.exists()
            change('save')
        change('reset')
        assert original == path.read_bytes()
        print(slug, 'OK', flush=True)
    print(len(slugs), 'themes passed')
