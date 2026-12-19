"""Exercise the real personal install path and TTY setup without a desktop."""
import os
from pathlib import Path
import subprocess
import sys
import tempfile

with tempfile.TemporaryDirectory() as tmp:
    home = Path(tmp)
    config = home / '.config'
    prefix = home / '.local'
    hypr = config / 'hypr/hyprland.lua'
    hypr.parent.mkdir(parents=True)
    hypr.write_text('-- personal\n')
    stock = home / 'stock'
    layout = stock / 'config/omarchy/shell.json'
    layout.parent.mkdir(parents=True)
    layout.write_text('{"bar":{"layout":{"left":["omarchy.workspaces"]}}}')
    env = dict(HOME=tmp, PATH='/usr/bin', OMARCHY_PATH=str(stock))
    # Keep CMake's normal install manifest intact during a test run.
    install = ['cmake', '-DCMAKE_INSTALL_LOCAL_ONLY=ON', f'-DCMAKE_INSTALL_PREFIX={prefix}',
               '-P', str(Path(sys.argv[1]) / 'cmake_install.cmake')]
    helper = [sys.executable, '-B', str(prefix / 'share/ricestudio/setup_desktop.py')]
    def inventory():
        return {p.relative_to(config): (p.read_bytes(), p.stat().st_mode)
                for p in config.rglob('*') if p.is_file()}
    before = inventory()
    subprocess.run(install, check=True, env=env)
    assert inventory() == before
    subprocess.run(helper, check=True, env=env)
    connected = inventory()
    hooks = list((config / 'omarchy/hooks/theme-set.d').glob('*'))
    assert len(hooks) == 2 and all(os.access(p, os.X_OK) for p in hooks)
    subprocess.run(install, check=True, env=env)
    assert inventory() == connected
    subprocess.run(helper, check=True, env=env)
    assert inventory() == connected
    journal = config / 'ricestudio/desktop-preview.json'
    journal.write_bytes(b'pending')
    subprocess.run(helper + ['--disable-loader'], check=True, env=env)
    assert hypr.read_bytes() == b'-- personal\n'
    assert journal.read_bytes() == b'pending'
    journal.unlink()
    subprocess.run(helper + ['--remove'], check=True, env=env)
    assert {p:v for p,v in inventory().items() if p.parts[0] != 'ricestudio'} == before
