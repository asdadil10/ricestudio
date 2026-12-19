"""One isolated Workshop operation. JSON in/out, never evaluate project code."""
import colorsys
import filecmp
import fcntl
import time
from contextlib import contextmanager
import hashlib
import json
import os
from pathlib import Path
import re
import shlex
import shutil
import stat
import subprocess
import sys
import tempfile
import unicodedata
from urllib.parse import unquote, urlsplit
from uuid import uuid4

from PIL import Image, ImageColor, ImageOps

HOME = Path.home()
CONFIG = HOME / ".config"
CURRENT = HOME / ".local/state/omarchy/current/background"
ROOT = Path(os.environ.get("XDG_DATA_HOME") or HOME / ".local/share") / "ricestudio/workshop"
PROJECTS = ROOT / "projects"
LIBRARY = ROOT / "gallery"
BACKUPS = ROOT / "backups"
WIDTH = {"screensaver": 80, "about": 54}
KINDS = {"wallpaper", "font", *WIDTH}
VIDEO = {".mp4": "mov", ".mov": "mov", ".m4v": "mov", ".webm": "matroska", ".mkv": "matroska", ".avi": "avi"}
FONT_FILES = ["alacritty/alacritty.toml", "kitty/kitty.conf", "ghostty/config",
              "foot/foot.ini", "fontconfig/fonts.conf"]
Image.MAX_IMAGE_PIXELS = 40000000


def check(ok, message):
    if not ok:
        raise ValueError(message)


def run(*args, timeout=45):
    result = subprocess.run(args, stdin=subprocess.DEVNULL, capture_output=True, timeout=timeout)
    if result.returncode:
        raise ValueError(result.stderr.decode(errors="replace")[:300] or "Command failed: " + " ".join(map(str, args[:3])))
    return result.stdout.decode().strip()


def query(*args):
    try:
        return run("omarchy", *args)
    except (OSError, ValueError, subprocess.SubprocessError):
        return ""


def agent():
    name = query("default", "agent")
    if re.fullmatch("[a-z0-9-]+", name):
        try:
            run("omarchy", "default", "agent", "--installed", name)
            return name
        except (OSError, ValueError, subprocess.SubprocessError):
            pass
    return ""


def atomic(path, data):
    path.parent.mkdir(parents=True, exist_ok=True)
    with tempfile.NamedTemporaryFile(dir=path.parent, delete=False) as tmp:
        tmp.write(data)
    os.replace(tmp.name, path)


def write(path, obj):
    atomic(path, json.dumps(obj, ensure_ascii=False, indent=2).encode())


def local(url):
    parts = urlsplit(url)
    check(parts.scheme == "file" and not parts.netloc, "Choose a local file")
    path = Path(unquote(parts.path))
    check(path.is_absolute() and path.is_file(), "File unavailable")
    return path


def branding(kind):
    return CONFIG / "omarchy/branding" / (kind + ".txt")


def wallpaper_info(source, extract=False):
    stamp = str(source.stat().st_mtime_ns)
    result = {"wallpaper": source.as_uri(), "revision": stamp}
    intro = intro_for(source)
    if intro:
        result["intro"] = intro.as_uri()
    if source.suffix.lower() in VIDEO and shutil.which("ffmpeg"):
        key = hashlib.sha256(f"{source}:{source.stat().st_mtime_ns}".encode()).hexdigest()
        cache = ROOT / "covers"
        cache.mkdir(exist_ok=True)
        poster = cache / (key + ".png")
        try:
            if not poster.exists() and extract:
                with tempfile.TemporaryDirectory(dir=cache) as tmp:
                    frame = Path(tmp) / "frame.png"
                    media(source, frame)
                    frame.replace(poster)
            if poster.exists():
                result["still"] = poster.as_uri()
        except (ValueError, OSError, subprocess.SubprocessError):
            pass  # A missing decoder must not block other workspaces.
    return result


def wallpaper_dirs(slug):
    folders = [CURRENT.parent / "theme/backgrounds"]
    if slug:
        folders.append(CONFIG / "omarchy/backgrounds" / slug)
    return folders


def theme_wallpapers(slug):
    items = {}
    for directory in wallpaper_dirs(slug):
        if not directory.is_dir():
            continue
        for path in sorted(directory.iterdir(), key=lambda p: p.name.casefold()):
            if path.name.startswith(".") or path.suffix.lower() not in (*VIDEO, ".jpg", ".jpeg", ".png", ".gif", ".bmp", ".webp"):
                continue
            try:
                if path.is_file():
                    source = path.resolve()
                    label = re.sub(r"^\d+[-_ ]+", "", path.stem)
                    label = re.sub(r"-palette-[a-f0-9]{8}$", "", label)
                    items[source] = dict(wallpaper_info(source), native=True, name=re.sub("[-_]+", " ", label).capitalize())
            except OSError:
                continue  # A theme switch can replace the directory mid-scan.
    return list(items.values())


def current():
    result = {"font": query("font", "current")}
    if CURRENT.is_file():
        result.update(wallpaper_info(CURRENT.resolve(), extract=True))
    for kind, default in [("screensaver", "logo.txt"), ("about", "icon.txt")]:
        path = branding(kind)
        if not path.exists():
            path = Path(os.environ.get("OMARCHY_PATH", "/usr/share/omarchy")) / default
        result[kind] = path.read_text(errors="replace")[:8192] if path.is_file() else ""
    return result


def cells(line):
    return sum(0 if unicodedata.combining(c) else 2 if unicodedata.east_asian_width(c) in "WF" else 1 for c in line)


def artwork(text, kind):
    check(isinstance(text, str) and text.strip() and len(text) <= 8192, "Enter artwork first")
    check(all(c == "\n" or c.isprintable() for c in text), "Remove control characters from artwork")
    lines = text.rstrip("\n").split("\n")
    check(len(lines) <= 26 and max(map(cells, lines)) <= WIDTH[kind],
          f"{kind} would clip. Fit within {WIDTH[kind]} × 26.")
    return text.rstrip("\n")


def fit(text, kind, alignment):
    lines = text.rstrip("\n").split("\n")
    width = max(map(cells, lines))
    if width > WIDTH[kind]:
        # Resample the entire grid, preserving the silhouette on the smaller canvas.
        check(width <= 80 and all(cells(c) == 1 for c in text if c != "\n"),
              "Resize wide characters manually before fitting both")
        lines = ["".join(line.ljust(width)[round(i*(width-1)/(WIDTH[kind]-1))]
                         for i in range(WIDTH[kind])).rstrip() for line in lines]
        width = WIDTH[kind]
    space = WIDTH[kind] - width
    pad = {"Left": 0, "Center": space // 2, "Right": space}[alignment]
    return artwork("\n".join(" " * pad + line for line in lines), kind)


def media(path, poster):
    ext = path.suffix.lower()
    if ext in VIDEO:
        check(shutil.which("ffmpeg"), "Video validation needs FFmpeg. Choose a still image instead.")
        run("ffmpeg", "-v", "error", "-nostdin", "-protocol_whitelist", "file",
            "-f", VIDEO[ext], "-i", str(path), "-frames:v", "1", "-vf",
            "scale='min(iw,3840)':'min(ih,2160)':force_original_aspect_ratio=decrease:force_divisible_by=2",
            "-y", str(poster))
        check(poster.is_file(), "No playable video frame")
        return
    formats = {".png": "PNG", ".jpg": "JPEG", ".jpeg": "JPEG", ".webp": "WEBP", ".bmp": "BMP", ".gif": "GIF"}
    check(ext in formats, "Unsupported wallpaper format")
    with Image.open(path, formats=[formats[ext]]) as image:
        check(image.width * image.height <= Image.MAX_IMAGE_PIXELS, "Image too large")
        image.load()
        if getattr(image, "is_animated", False):
            image.convert("RGB").save(poster)


def project_file(directory, name, limit):
    # Flat names and descriptor-relative opens exclude traversal and link swaps.
    check(isinstance(name, str) and re.fullmatch(r"[A-Za-z0-9_-][A-Za-z0-9_.-]{0,119}", name),
          "Invalid project filename")
    folder = os.open(directory, os.O_DIRECTORY | os.O_NOFOLLOW)
    try:
        fd = os.open(name, os.O_RDONLY | os.O_NOFOLLOW | os.O_NONBLOCK, dir_fd=folder)
    finally:
        os.close(folder)
    with os.fdopen(fd, "rb") as stream:
        info = os.fstat(fd)
        check(stat.S_ISREG(info.st_mode) and info.st_nlink == 1 and info.st_size <= limit, "Unsafe or oversized file")
        data = stream.read(limit + 1)
        check(len(data) <= limit, "File too large")
        return data


def active_theme():
    name = CURRENT.with_name("theme.name")
    if not name.is_file():
        return ""
    slug = name.read_text().strip()
    check(re.fullmatch(r"[A-Za-z0-9_-][A-Za-z0-9_.-]*", slug), "Invalid active theme name")
    return slug


def intro_for(source):
    # Match Omarchy's --resolve-only behavior even when playback is disabled.
    path = source.resolve()
    if path.suffix.lower() in {".jpg", ".jpeg", ".png", ".bmp", ".webp"}:
        for extension in VIDEO:
            clip = path.parent / "intros" / (path.stem + extension)
            if clip.is_file():
                return clip
    return None


def recolor_video(source, output, dark, light):
    check(shutil.which("ffmpeg"), "Install FFmpeg to recolor video.")
    # PIL's convert("L") uses BT.601 RGB weights. Apply the same grayscale
    # conversion and endpoint interpolation to every frame, preserving timestamps.
    low, high = ImageColor.getrgb(dark), ImageColor.getrgb(light)
    channels = ":".join(f"{c}='floor({a}+val*({b}-{a})/255)'"
                        for c, a, b in zip("rgb", low, high))
    filters = ("format=gbrp,colorchannelmixer=" +
               ":".join(["0.299:0.587:0.114:0"] * 3) +
               ",lutrgb=" + channels +
               ",pad=ceil(iw/2)*2:ceil(ih/2)*2,scale=out_color_matrix=bt709:out_range=tv,format=yuv420p")
    run("ffmpeg", "-nostdin", "-v", "error", "-xerror", "-protocol_whitelist", "file",
        "-f", VIDEO[source.suffix.lower()], "-i", str(source), "-map", "0:v:0",
        "-map", "0:a?", "-vf", filters, "-fps_mode", "passthrough",
        "-c:v", "libx264", "-preset", "veryfast", "-crf", "16", "-threads", "6",
        "-colorspace", "bt709", "-color_range", "tv", "-c:a", "aac",
        "-movflags", "+faststart", str(output), timeout=600)
    check(output.is_file() and output.stat().st_size, "Could not render the video")


def install_asset(source, target):
    # Publish complete files without overwriting anything in the user's theme.
    target.parent.mkdir(parents=True, exist_ok=True)
    check(not target.parent.is_symlink() and not target.is_symlink(), "Unsafe wallpaper destination")
    if target.exists():
        check(target.is_file() and filecmp.cmp(source, target, shallow=False),
              f"Wallpaper file already exists: {target.name}")
        return False
    with tempfile.TemporaryDirectory(dir=target.parent) as temp:
        staged = Path(temp) / "asset"
        shutil.copyfile(source, staged)
        os.link(staged, target)
    return True


def theme_target(folder, slug, metadata):
    check(re.fullmatch(r"[A-Za-z0-9_-][A-Za-z0-9_.-]*", slug), "Invalid theme name")
    check(re.fullmatch("[0-9a-f]{32}", folder.name), "Invalid creation")
    directory = CONFIG / "omarchy/backgrounds" / slug
    check(not directory.is_symlink(), "Unsafe theme background directory")
    label = metadata.get("label", "wallpaper")
    check(re.fullmatch("[a-z0-9-]{1,60}", label), "Invalid wallpaper label")
    suffix = ".mp4" if metadata.get("wallpaper", "").endswith(".mp4") else ".png"
    return directory / f"{label}-palette-{folder.name[:8]}{suffix}"


def exclusions_path(slug):
    return CONFIG / "ricestudio/wallpapers" / (slug + ".json")


def exclusions(slug):
    path = exclusions_path(slug)
    if not slug or not path.exists():
        return {}
    mapping = json.loads(path.read_text())
    check(isinstance(mapping, dict) and all(Path(name).name == name and
          re.fullmatch("[0-9a-f]{32}", ident) for name, ident in mapping.items()), "Invalid wallpaper history")
    return mapping


def save_exclusions(slug, mapping):
    if mapping:
        write(exclusions_path(slug), mapping)
    else:
        exclusions_path(slug).unlink(missing_ok=True)


@contextmanager
def theme_lock(slug):
    # Omarchy's background setter takes this same lock. Never invoke it inside.
    lock = Path(os.environ.get("XDG_RUNTIME_DIR") or "/tmp") / "omarchy-theme-set.lock"
    with os.fdopen(os.open(lock, os.O_CREAT | os.O_WRONLY | os.O_NOFOLLOW, 0o600), "w") as stream:
        fcntl.flock(stream, fcntl.LOCK_EX)
        check(slug and active_theme() == slug, "The theme changed. Refresh Workshop.")
        yield


def remaining_wallpaper(slug, removed):
    remaining = [local(item["wallpaper"]) for item in theme_wallpapers(slug)
                 if local(item["wallpaper"]) not in removed]
    check(remaining, "Keep at least one wallpaper. Apply another wallpaper first.")
    return remaining[0]


def switch_away(slug, removed):
    check(active_theme() == slug, "The theme changed. Refresh Workshop.")
    fallback = remaining_wallpaper(slug, removed)
    if CURRENT.resolve() in removed:
        run("omarchy", "theme", "bg", "set", str(fallback))
        # The shell may return before the transition has repointed the link.
        for _ in range(100):
            if CURRENT.resolve() == fallback:
                break
            time.sleep(0.05)
        check(CURRENT.resolve() == fallback, "Could not switch wallpapers. Nothing was deleted.")


def guard_removal(slug, removed):
    fallback = remaining_wallpaper(slug, removed)
    check(CURRENT.resolve() not in removed, "The wallpaper is still active. Try again.")
    remembered = CURRENT.parent.parent / "theme-backgrounds" / slug
    if not remembered.is_symlink() and remembered.is_file() and Path(remembered.read_text().strip()) in removed:
        atomic(remembered, (str(fallback) + chr(10)).encode())


def sync_wallpapers(slug):
    if slug != active_theme() or not slug:
        return
    def targets():
        directory = wallpaper_dirs(slug)[0]
        check(not directory.is_symlink() and not directory.parent.is_symlink(), "Unsafe theme directory")
        hidden = exclusions(slug)
        return {path for path in directory.glob("*") if path.name in hidden and
                path.is_file() and not path.is_symlink() and path.suffix.lower() in
                (*VIDEO, ".jpg", ".jpeg", ".png", ".gif", ".bmp", ".webp")}
    removed = targets()
    if not removed:
        return
    switch_away(slug, removed)
    with theme_lock(slug):
        removed &= targets()
        guard_removal(slug, removed)
        for path in removed:
            path.unlink()


def archive_wallpaper(args):
    slug = active_theme()
    check(slug == args["slug"], "The theme changed. Refresh Workshop.")
    source = local(args["url"])
    dirs = wallpaper_dirs(slug)
    check(source.parent in dirs and not source.parent.is_symlink() and not source.is_symlink()
          and any(item["wallpaper"] == args["url"] and item["revision"] == args["revision"]
                  for item in theme_wallpapers(slug)), "The wallpaper changed. Refresh Workshop.")
    switch_away(slug, {source})
    folder = ROOT / "wallpaper-trash" / uuid4().hex
    folder.mkdir(parents=True)
    copy = folder / source.name
    shutil.copy2(source, copy)
    intro = intro_for(source)
    # Other formats with the same stem may share this intro. Keep it in place.
    if intro:
        (folder / "intros").mkdir()
        shutil.copy2(intro, folder / "intros" / intro.name)
    write(folder / "record.json", dict(slug=slug, directory=dirs.index(source.parent), name=source.name))
    check(source.is_file() and not source.is_symlink() and filecmp.cmp(source, copy, shallow=False)
          and active_theme() == slug, "Wallpaper changed while deleting. Refresh Workshop.")
    with theme_lock(slug):
        guard_removal(slug, {source})
        check(not source.is_symlink() and filecmp.cmp(source, copy, shallow=False), "Wallpaper changed")
        previous = exclusions(slug)
        if source.parent == dirs[0]:
            save_exclusions(slug, {**previous, source.name:folder.name})
        try:
            source.unlink()
        except OSError:
            save_exclusions(slug, previous)
            raise
    return folder.name


def recover_wallpaper(ident):
    check(re.fullmatch("[0-9a-f]{32}", ident), "Invalid wallpaper backup")
    folder = ROOT / "wallpaper-trash" / ident
    check(not folder.is_symlink(), "Invalid wallpaper backup")
    record = json.loads(project_file(folder, "record.json", 4096))
    name, slug = record["name"], record["slug"]
    check(slug == active_theme(), "Switch back to the original theme before undoing this deletion.")
    check(Path(name).name == name and name not in (".", ".."), "Invalid wallpaper name")
    source = folder / name
    check(source.is_file() and not source.is_symlink(), "Missing wallpaper backup")
    target = wallpaper_dirs(slug)[record["directory"]] / name
    with theme_lock(slug):
        hidden = exclusions(slug)
        if record["directory"] == 0:
            check(hidden.get(name) == ident, "This original was already restored.")
        install_asset(source, target)
        clip = intro_for(source)
        if clip and not intro_for(target):
            install_asset(clip, target.parent / "intros" / clip.name)
        if record["directory"] == 0:
            del hidden[name]
            save_exclusions(slug, hidden)
    shutil.rmtree(folder)


def restore_originals(slug):
    check(slug and active_theme() == slug, "The theme changed. Refresh Workshop.")
    hidden = exclusions(slug)
    for ident in hidden.values():
        recover_wallpaper(ident)
    return len(hidden)


def unpublish_recolor(folder, metadata):
    target = theme_target(folder, metadata["theme"], metadata)
    pairs = [(target, folder / ("wallpaper" + target.suffix))]
    if target.suffix == ".png":
        pairs.append((target.parent / "intros" / (target.stem + ".mp4"), folder / "intros/wallpaper.mp4"))
    # Check the complete pair before removing either file. Never follow a
    # replacement symlink or remove a file edited outside Workshop.
    owned = []
    for path, original in pairs:
        check(not path.parent.is_symlink() and not path.is_symlink(), "Unsafe wallpaper destination")
        if path.exists():
            check(not original.parent.is_symlink() and not original.is_symlink() and
                  original.is_file() and path.is_file() and filecmp.cmp(path, original, shallow=False),
                  f"Theme file has changed. Kept {path.name} and its creation.")
            owned.append(path)
    if not owned:
        return
    slug = metadata["theme"]
    switch_away(slug, {target})
    with theme_lock(slug), tempfile.TemporaryDirectory(dir=target.parent) as temp:
        guard_removal(slug, {target})
        moved = []
        try:
            for path in owned:
                moved.append((path.rename(Path(temp) / path.name), path))
        except OSError:
            for staged, path in reversed(moved):
                staged.rename(path)
            raise


def publish_recolor(folder, slug):
    target = theme_target(folder, slug, json.loads((folder / "assets.json").read_text()))
    return publish_asset(folder / ("wallpaper" + target.suffix), target, [])


def draft_target(slug, ident, source):
    check(re.fullmatch("[0-9a-f]{32}", ident), "Invalid creation")
    return wallpaper_dirs(slug)[1] / ("studio-" + ident + "-" + source.name)


def publish_asset(still, target, created):
    # Publish the intro first so the switcher discovers a complete pair.
    directory = target.parent
    check(not directory.is_symlink(), "Unsafe theme background directory")
    clip = intro_for(still)
    added = False
    if clip:
        paired = directory / "intros" / (target.stem + clip.suffix)
        added = install_asset(clip, paired)
    else:
        check(not intro_for(target), "An unrelated intro already uses this filename")
    try:
        if install_asset(still, target):
            created.append(target)
        if added:
            created.append(paired)
    except Exception:
        if added:
            paired.unlink(missing_ok=True)
        raise
    return target


def creation_name(value):
    check(isinstance(value, str), "Invalid creation name")
    name = value.strip()
    check(name and len(name) <= 60 and name.isprintable(), "Enter a name of 1–60 printable characters")
    return name


def ingest(project, fonts, *, theme="", intro=None, label="wallpaper"):
    assets = json.loads(project_file(project, "result.json", 16384))
    check(type(assets) is dict and assets and assets.keys() <= KINDS, "Invalid result manifest")
    with tempfile.TemporaryDirectory(dir=ROOT) as staging:
        dest = Path(staging)
        result = {}
        for kind, value in assets.items():
            if kind == "font":
                check(value in fonts, "Font unavailable. Choose an installed family.")
                result[kind] = value
            elif kind in WIDTH:
                result[kind] = artwork(project_file(project, value, 32768).decode(), kind)
            else:
                data = project_file(project, value, 256 << 20)
                path = dest / ("wallpaper" + Path(value).suffix.lower())
                path.write_bytes(data)
                media(path, dest / "still.png")
                result[kind] = path.name
        if intro:
            check(intro.stat().st_size <= 256 << 20, "Intro exceeds 256 MiB")
            (dest / "intros").mkdir()
            saved = dest / "intros" / ("wallpaper" + intro.suffix.lower())
            shutil.copyfile(intro, saved)
            with tempfile.TemporaryDirectory() as tmp:
                media(saved, Path(tmp) / "preview.png")
        if (project / "name.txt").is_file():
            result["name"] = creation_name(project_file(project, "name.txt", 512).decode())
        if theme:
            result.update(theme=theme, label=label)
        write(dest / "assets.json", result)
        dest.rename(LIBRARY / project.name)


def entry(folder):
    result = json.loads((folder / "assets.json").read_text())
    for key in ("wallpaper", "still"):
        name = result.get(key) if key == "wallpaper" else "still.png"
        if name:
            path = folder / name
            check(path.parent == folder and not path.is_symlink(), "Invalid gallery file")
            if path.is_file():
                result[key] = path.as_uri()
                if key == "wallpaper":
                    intro = intro_for(path)
                    if intro:
                        result["intro"] = intro.as_uri()
            elif key == "wallpaper":
                raise ValueError("Missing gallery wallpaper")
    return dict(result, id=folder.name, created=(folder / "assets.json").stat().st_mtime_ns // 1000000)


# Each reference pairs a visual tradition with a concrete composition cue.
REFERENCES = {
    "orbit": ("Astronomical plates", "occultation, broken ellipse, rim light, deep negative space",
              "Let a thin tilted arc disappear behind a solid disc and reappear on one side."),
    "city": ("Architectural night photography", "long exposure, window rhythm, vanishing point",
             "Break a run of dark facades with one narrow band of lit windows."),
    "ridge": ("Landscape woodcuts", "overlapping ridges, ink wash, atmospheric depth",
              "Cut a pale gap between two uneven silhouettes. Keep the far ridge faint."),
    "water": ("Marine linocuts", "horizontal cuts, tidal rhythm, broken reflections",
              "Carry one highlight down through progressively shorter interrupted strokes."),
    "botanical": ("Botanical cyanotypes", "branching veins, asymmetric crop, paper grain",
                  "Crop one large frond against an open field. Vary the gaps between leaves."),
    "print": ("Swiss exhibition posters", "offset grid, hard edges, figure and ground",
              "Use an oversized cropped shape and repeat its cutout once at a smaller scale."),
    "light": ("Cut paper illustration", "warm paper, layered silhouettes, soft contact shadows",
              "Build depth with three overlapping shapes and a narrow sliver of exposed paper."),
    "dark": ("Low-key studio photography", "chiaroscuro, grazing light, matte blacks",
             "Reveal one silhouette with a narrow edge of light. Let the far edge dissolve."),
    "signal": ("Oscilloscope traces", "phosphor, tapered strokes, controlled repetition",
               "Sweep a fine curve across empty space and interrupt it with one bright pulse."),
}
MOTIFS = {
    "orbit": "moon eclipse lunar orbit planet saturn stellar galaxy cosmic space nebula",
    "city": "city skyline tokyo street architecture tower urban",
    "ridge": "mountain mountains ridge peaks valley alps hills landscape",
    "water": "ocean coast sea wave waves lake water river beach",
    "botanical": "tree trees leaf leaves forest flowers garden botanical",
}
TASK_CUES = {
    "screensaver": "80×26 max. Draw a wide silhouette with a clear interior gap. Use at most three ink densities.",
    "about": "54×26 max. Reduce the motif to a compact emblem with open counters. Skip captions and frames.",
    "font": "Pick one exact shared family. Match stroke and spacing to the motif. Check 0/O, 1/l/I and box joins.",
    "matching-set": "Repeat one contour across the wallpaper, wide saver and compact mark. Match its weight in the font.",
    "wallpaper": "Keep one focal shape readable at thumbnail size. Avoid text, interface mockups and generic gradients.",
    "wallpaper-animation": "Move one local detail through a seamless cycle. Hold the camera and silhouette still.",
}


def color_word(rgb):
    hue, saturation, value = colorsys.rgb_to_hsv(*[v / 255 for v in rgb])
    if value < .10:
        return "near-black"
    if saturation < .13:
        return "ivory" if value > .90 else "graphite" if value < .42 else "silver"
    return ("red", "amber", "yellow", "lime", "green", "jade", "cyan", "azure",
            "blue", "violet", "magenta", "rose")[round(hue * 12) % 12]


def visual_guide(task, brief, context, reference=None, stem=""):
    palette = context.get("Palette", {}).get("colors", {})
    cues = []
    for role in ("background", "accent"):
        value = palette.get(role, "")
        if re.fullmatch("#[0-9a-fA-F]{6}", value):
            cues.append(f"{color_word(ImageColor.getrgb(value))} {role} {value}")
    corners = context.get("Windows", {}).get("corners")
    if isinstance(corners, (float, int)):
        cues.append("square cuts" if corners == 0 else "rounded contours" if corners >= 8 else "small bevels")
    if context.get("Windows", {}).get("glow.mode") == "On":
        cues.append("a single luminous edge")
    workspaces = context.get("Workspaces", {})
    if workspaces.get("active") == "Fill" and workspaces.get("idle") == "Outline":
        cues.append("one solid shape among fine outlines")
    edge = context.get("Bar", {}).get("bar.position")
    if edge in ("left", "right", "top", "bottom") and task in ("wallpaper", "wallpaper-animation", "matching-set"):
        cues.append(f"keep the {edge} edge quiet")
    guide = {"taskCue": TASK_CUES[task]}
    mode = palette.get("mode")
    style = brief.get("style")
    check(not style or style in REFERENCES, "Unknown visual reference")
    style = style or {"Geometric": "print", "Landscape": "ridge"}.get(brief.get("choice"))
    if reference:
        # A small input for vision models and a tonal map for text-only agents.
        with Image.open(reference) as image:
            image.thumbnail((640, 400))
            thumb = ImageOps.exif_transpose(image).convert("RGB")
        thumb.save(reference.parent / "study.png")
        sample = thumb.resize((64, 40), Image.Resampling.BOX)
        gray = sample.convert("L")
        levels = gray.histogram()
        dark = sum(levels[:64]) / (64 * 40)
        light = sum(levels[192:]) / (64 * 40)
        colors = sample.quantize(colors=5).convert("RGB").getcolors()
        swatches = ["#%02x%02x%02x" % rgb for count, rgb in sorted(colors, reverse=True)[:4]]
        guide["wallpaper"] = {"preview": "study.png", "dominantColors": swatches,
                              "shadows": f"{dark:.0%}", "highlights": f"{light:.0%}"}
        low, high = gray.getextrema()
        if high - low > 20:
            grid = ImageOps.autocontrast(gray).resize((24, 9), Image.Resampling.BOX)
            guide["wallpaper"]["lightMap"] = [
                "".join(" .:-=+*#@"[grid.getpixel((x, y)) * 8 // 255] for x in range(24))
                for y in range(9)]
        words = set(re.findall("[a-z]+", stem.lower()))
        motif = next((key for key, labels in MOTIFS.items() if words.intersection(labels.split())), None)
        style = style or motif or ("signal" if dark > .8 and high - low > 100 else
                                   "dark" if dark > .5 else "light" if light > .5 else None)
    style = style or {"dark": "dark", "light": "light"}.get(mode, "print")
    title, keywords, composition = REFERENCES[style]
    guide.update(reference=title, keywords=keywords, composition=composition)
    if cues:
        guide["desktop"] = cues
    if brief.get("intent") == "Recolor":
        guide["taskCue"] = "Keep the original geometry and detail. Map shadow, midtone and highlight to the shared palette."
    return guide


def request(project, args, skills):
    task = args["task"]
    check(task in KINDS | {"matching-set", "wallpaper-animation"}, "Unknown task")
    names = ["workshop", "fonts" if task == "font" else task]
    if task == "wallpaper" and args["discuss"]:
        names.append("wallpaper-animation")
    paths = [skills / ("ricestudio-" + n) / "SKILL.md" for n in names]
    check(all(p.is_file() for p in paths), "Workshop skills missing. Reinstall Rice Studio.")
    context = args["context"]
    reference, stem = None, ""
    if context.get("Wallpaper"):
        source = local(context["Wallpaper"])
        check(source.stat().st_size <= 256 << 20, "Reference too large")
        ref = project / ("reference" + source.suffix.lower())
        shutil.copyfile(source, ref)
        poster = project / "reference-still.png"
        media(ref, poster)
        reference, stem = (poster if poster.exists() else ref), source.stem
        context["Wallpaper"] = ref.name
    write(project / "context.json", context)
    guide = visual_guide(task, args["brief"], context, reference, stem)
    brief = dict(args["brief"], task=task, discuss=args["discuss"], visualGuide=guide)
    instructions = "Read brief.json, context.json and the listed skills together once."
    if args["discuss"]:
        mode = ("Discuss only. Give two distinct ideas in a few lines each, including feasibility and cost. "
                "Wait for approval before making files.")
    else:
        mode = ("Make one finished draft now. Use one approach, validate once, repair only a concrete failure once, "
                "then deliver result.json or report the blocker and stop. Skip brainstorming and variants.")
        if task in WIDTH:
            # Inline the production instructions so text-only agents need just one read.
            skill = paths[-1].read_text()
            brief["drawing"] = skill.split("## Direct creation")[-1].split("## ")[0].strip()
            helper = paths[0].with_name("draw.py")
            check(helper.is_file(), "Workshop drawing tool missing. Reinstall Rice Studio.")
            brief["command"] = "python3 -I " + shlex.quote(str(helper))
            if context.get("Typography", {}).get("current"):
                brief["font"] = context["Typography"]["current"]
            if context.get("Artwork"):
                brief["existingArtwork"] = context["Artwork"]
            instructions = (
                "Read only brief.json. It includes the drawing instructions and selected cues. "
                "The wallpaper is inspiration only. No system inspection, tool discovery, image conversion, "
                "mockups, preview scripts or other projects. Rice Studio previews and checks glyphs. "
                "Run the command in brief.json once from the project with your drawing as JSON on stdin. "
                "It validates, renders and publishes result.json. Stop on success. Skills for provenance only:")
    write(project / "brief.json", brief)
    prompt = (f"Project: {project}\nTask: {task}. {mode}\n"
              "Use visualGuide as a starting point. Explicit direction, preservation and creative choices take priority. "
              "Use only supplied context. Work inside this project. Never change settings, install or upload anything.\n"
              + instructions + "\n" + "\n".join(map(str, paths)))
    (project / "pending").touch()
    response = {"prompt": prompt, "copy": True, "message": "Brief ready to copy."}
    if args.get("agent") and agent() == args["agent"]:
        response["copy"] = False
        try:
            process = subprocess.Popen(["omarchy", "agent", "prompt", prompt], cwd=project,
                             stdin=subprocess.DEVNULL, stdout=subprocess.DEVNULL,
                             stderr=subprocess.DEVNULL, start_new_session=True)
            try:
                if process.wait(timeout=0.3):
                    response["message"] = "Agent launch failed. Copy the brief to continue."
                    return response
            except subprocess.TimeoutExpired:
                pass
            response["message"] = "Sent to Omarchy. Finished designs appear in Workshop."
        except OSError as error:
            response["message"] = str(error)
    return response


def create(project, args):
    op = args["op"]
    if op == "convert":
        output = project / "converted.txt"
        mode = args["mode"]
        run("omarchy", "transcode", "ascii", str(local(args["url"])), str(output),
            "--width", str(args["width"]), "--height", str(args["height"]),
            "--mode", "block" if mode == "ascii" else mode, "--threshold", str(args["threshold"]),
            *(["--invert"] if args["invert"] else []))
        text = output.read_text()
        if mode == "ascii":
            text = text.translate(str.maketrans("▀▄█", "^_#"))
        return {"converted": text.rstrip("\n")}
    assets = {}
    info = {}
    if op in ("recolor", "import"):
        if op == "import":
            source = local(args["url"])
            check(source.stat().st_size <= 256 << 20, "Wallpaper exceeds 256 MiB")
            name = "source" + source.suffix.lower()
            shutil.copyfile(source, project / name)
            info["intro"] = intro_for(source)
        else:
            name = "design.png"
            source = local(args["url"])
            info["theme"] = active_theme()
            label = re.sub("[^a-z0-9]+", "-", (args.get("name") or source.stem).lower()).strip("-")
            info["label"] = label[:60] or "wallpaper"
            if source.suffix.lower() in VIDEO:
                check(source.stat().st_size <= 256 << 20, "Wallpaper exceeds 256 MiB")
                name = "design.mp4"
                recolor_video(source, project / name, args["dark"], args["light"])
            else:
                clip = intro_for(source)
                if args.get("playback") == "still":
                    clip = None
                elif args.get("playback") == "once" and args.get("intro"):
                    clip = local(args["intro"])
                    check(clip.suffix.lower() in VIDEO and clip.stat().st_size <= 256 << 20, "Invalid startup video")
                if clip:
                    output = project / "intro.mp4"
                    recolor_video(clip, output, args["dark"], args["light"])
                    info["intro"] = output
                with Image.open(source) as original:
                    image = ImageOps.exif_transpose(original).convert("L")
                ImageOps.colorize(image, args["dark"], args["light"]).save(project / name)
        assets["wallpaper"] = name
    else:
        if args.get("collection"):
            check(args["assets"].keys() == KINDS and all(args["assets"].values()),
                  "Choose a wallpaper, both artworks and a font to complete this set.")
        for kind, value in args["assets"].items():
            if kind in WIDTH:
                name = kind + ".txt"
                if len(args["assets"]) == 1:
                    artwork(value, kind)
                (project / name).write_text(fit(value, kind, args.get("alignment", "Left")))
                assets[kind] = name
            elif kind == "font":
                assets[kind] = value
            elif kind == "wallpaper":
                path = local(value)
                check(path.stat().st_size <= 256 << 20, "Wallpaper exceeds 256 MiB")
                assets[kind] = "set" + path.suffix.lower()
                shutil.copyfile(path, project / assets[kind])
                info["intro"] = intro_for(path)
    write(project / "result.json", assets)
    return info


def affected(kinds):
    paths = [branding(k) for k in WIDTH if k in kinds]
    if "font" in kinds:
        paths.extend(CONFIG / name for name in FONT_FILES)
    return paths


def fingerprints(kinds):
    return {str(p.relative_to(CONFIG)): hashlib.sha256(p.read_bytes()).hexdigest()
            if p.exists() else None for p in affected(kinds)}


def snapshot(kinds):
    folder = BACKUPS / uuid4().hex
    folder.mkdir()
    state = {"kinds": list(kinds)}
    for path in affected(kinds):
        if path.is_symlink():
            check(path.exists() and path not in [branding(k) for k in WIDTH],
                  f"Cannot safely replace linked branding or a broken link: {path}")
        if path.exists():
            atomic(folder / path.relative_to(CONFIG), path.read_bytes())
    if "wallpaper" in kinds and CURRENT.is_file():
        state["source"] = str(CURRENT.resolve())
        source = CURRENT.resolve()
        state["wallpaper"] = "original" + source.suffix
        shutil.copyfile(source, folder / state["wallpaper"])
        clip = intro_for(source)
        if clip:
            (folder / "intros").mkdir()
            shutil.copyfile(clip, folder / "intros" / ("original" + clip.suffix))
    if "font" in kinds:
        state["font"] = query("font", "current")
    write(folder / "backup.json", state)
    return folder


def restore(folder):
    state = json.loads((folder / "backup.json").read_text())
    if (folder / "applied.json").exists():
        expected = json.loads((folder / "applied.json").read_text())
        check(expected == fingerprints(state["kinds"]),
              f"Settings changed since Apply. Restore stopped to protect newer edits. Backup: {folder}")
    failures = []
    def attempt(fn, *args, **kwargs):
        try:
            fn(*args, **kwargs)
        except Exception as error:
            failures.append(str(error))
    if state.get("font"):
        attempt(run, "omarchy", "font", "set", state["font"])
    for path in affected(state["kinds"]):
        copy = folder / path.relative_to(CONFIG)
        if copy.exists():
            attempt(atomic, path.resolve(), copy.read_bytes())
        else:
            attempt(path.unlink, missing_ok=True)
    if "wallpaper" in state["kinds"]:
        if state.get("wallpaper"):
            original = Path(state["source"])
            copy = folder / state["wallpaper"]
            original_intro, saved_intro = intro_for(original), intro_for(copy)
            intact = original.is_file() and filecmp.cmp(original, copy, shallow=False)
            if saved_intro and (not original_intro or not filecmp.cmp(original_intro, saved_intro, shallow=False)):
                intact = False
            target = original if intact else copy
            attempt(run, "omarchy", "theme", "bg", "set", str(target))
        else:
            attempt(CURRENT.unlink, missing_ok=True)
    check(not failures, "Partial restoration: " + " / ".join(failures))


def playback_variant(source, mode, created):
    """Publish a separate wallpaper so Omarchy can infer playback from its files."""
    video = source.suffix.lower() in VIDEO
    clip = source if video else intro_for(source)
    default = "loop" if video else "once" if clip else "still"
    if not mode or mode == default:
        return source
    check(clip and mode in ("loop", "once", "still"), "Playback option unavailable")
    slug = active_theme()
    directory = wallpaper_dirs(slug)[1] if slug else ROOT / "playback"
    key = hashlib.sha256(str((source, source.stat().st_mtime_ns, clip, clip.stat().st_mtime_ns)).encode()).hexdigest()[:16]
    stem = f"studio-{mode}-{key}"
    if mode == "loop":
        return publish_asset(clip, directory / (stem + clip.suffix), created)
    with tempfile.TemporaryDirectory() as tmp:
        frame = Path(tmp) / ("frame.png" if video else "frame" + source.suffix)
        if video:
            media(source, frame)
        else:
            shutil.copyfile(source, frame)
        if mode == "once":
            (frame.parent / "intros").mkdir()
            shutil.copyfile(clip, frame.parent / "intros" / ("frame" + clip.suffix))
        return publish_asset(frame, directory / (stem + frame.suffix), created)


def apply(args, fonts):
    kinds = set(args["kinds"])
    if args.get("currentWallpaper"):
        item = current()
        check(kinds == {"wallpaper"} and item.get("wallpaper") == args["currentWallpaper"]
              and item.get("revision") == args.get("revision"), "The current wallpaper changed. Refresh Workshop.")
    elif args.get("native"):
        item = next((i for i in theme_wallpapers(active_theme()) if i["wallpaper"] == args["native"]), None)
        check(kinds == {"wallpaper"} and item and item["revision"] == args.get("revision"),
              "The theme wallpaper changed. Refresh Workshop.")
    else:
        check(re.fullmatch("[0-9a-f]{32}", args["id"]), "Unknown creation")
        item = entry(LIBRARY / args["id"])
    check(kinds and kinds <= KINDS and kinds <= item.keys(), "Select available assets")
    if "font" in kinds:
        check(item["font"] in fonts, "Font no longer installed")
    if "wallpaper" in kinds:
        path = local(item["still" if args.get("static") else "wallpaper"])
        with tempfile.TemporaryDirectory() as tmp:
            media(path, Path(tmp) / "frame.png")
        if item.get("theme") and item["theme"] == active_theme():
            path = publish_recolor(LIBRARY / args["id"], item["theme"])
    for kind in kinds & WIDTH.keys():
        artwork(item[kind], kind)
    backup = snapshot(kinds)
    last = ROOT / "last.json"
    previous = last.read_bytes() if last.exists() else None
    write(last, backup.name)
    created = []
    try:
        for kind in kinds & WIDTH.keys():
            atomic(branding(kind), (item[kind] + "\n").encode())
        if "font" in kinds:
            run("omarchy", "font", "set", item["font"])
        if "wallpaper" in kinds:
            slug = active_theme()
            original = path
            path = playback_variant(original, args.get("playback"), created)
            if path == original and slug and args.get("id") and item.get("theme") != slug:
                path = publish_asset(path, draft_target(slug, args["id"], path), created)
            run("omarchy", "theme", "bg", "set", str(path))
        write(backup / "applied.json", fingerprints(kinds))
    except Exception as error:
        try:
            restore(backup)
            for asset in created:
                asset.unlink(missing_ok=True)
            if previous is None:
                last.unlink()
            else:
                atomic(last, previous)
        except Exception as recovery:
            raise ValueError(f"Apply failed: {error}. {recovery}") from error
        raise ValueError(f"Apply failed and was rolled back: {error}") from error


def main(args, skills):
    os.umask(0o077)
    for folder in PROJECTS, LIBRARY, BACKUPS:
        folder.mkdir(parents=True, exist_ok=True)
    op = args["op"]
    fonts = query("font", "list").splitlines()
    result = {}
    last = ROOT / "last.json"
    if op == "poster":
        source = local(args["url"])
        result.update(posterSource=args["url"], posterMode=args["mode"])
        result["poster"] = wallpaper_info(source, extract=True).get("still")
        check(result["poster"], "Could not extract the first frame. Check FFmpeg.")
    elif op == "deleteWallpaper":
        result.update(archived=archive_wallpaper(args), message="Wallpaper removed from the theme.")
    elif op == "restoreOriginals":
        count = restore_originals(args["slug"])
        result.update(recovered=True, message=f"Restored {count} original wallpaper(s). Current settings preserved.")
    elif op == "recoverWallpaper":
        recover_wallpaper(args["id"])
        result.update(recovered=True, message="Wallpaper restored.")
    elif op == "rename":
        ident = args["id"]
        check(re.fullmatch("[0-9a-f]{32}", ident), "Invalid creation")
        folder = LIBRARY / ident
        index = folder / "assets.json"
        check(not folder.is_symlink() and not index.is_symlink() and index.is_file(), "Unknown creation")
        metadata = json.loads(index.read_text())
        stamp = index.stat()
        metadata["name"] = creation_name(args["name"])
        write(index, metadata)
        os.utime(index, ns=(stamp.st_atime_ns, stamp.st_mtime_ns))
        result.update(renamed=ident, message="Creation renamed.")
    elif op in ("delete", "undelete"):
        ident = args["id"]
        check(re.fullmatch("[0-9a-f]{32}", ident), "Invalid creation")
        folder = LIBRARY / ident
        check(folder.is_dir() and not folder.is_symlink(), "Unknown creation")
        # Retain the media path for the shell and the project directory for
        # provenance. Renaming the index prevents rediscovery after restart.
        live, deleted = folder / "assets.json", folder / "deleted.json"
        source, target = (live, deleted) if op == "delete" else (deleted, live)
        check(source.is_file() and not source.is_symlink() and not target.exists(),
              "This creation has already changed. Refresh Workshop.")
        metadata = json.loads(source.read_text())
        source.rename(target)
        try:
            if metadata.get("theme") and metadata.get("wallpaper") in ("wallpaper.png", "wallpaper.mp4"):
                if op == "delete":
                    unpublish_recolor(folder, metadata)
                else:
                    publish_recolor(folder, metadata["theme"])
        except Exception:
            target.rename(source)
            raise
        result[op] = ident
        result["message"] = "Creation deleted." if op == "delete" else "Creation recovered."
    elif op == "apply":
        apply(args, fonts)
        result["message"] = "Applied. Restore undoes the last application."
    elif op == "restore":
        name = json.loads(last.read_text())
        check(re.fullmatch("[0-9a-f]{32}", name), "Invalid backup")
        restore(BACKUPS / name)
        last.unlink()
        result["message"] = "Previous settings restored."
    elif op != "scan":
        check(op in {"import", "recolor", "save", "convert", "request"}, "Unknown operation")
        name = creation_name(args["name"]) if "name" in args else ""
        project = PROJECTS / uuid4().hex
        project.mkdir()
        if name:
            atomic(project / "name.txt", name.encode())
        if op == "request":
            result = request(project, args, skills)
        else:
            write(project / "context.json", args.get("context", {}))
            write(project / "brief.json", {"operation": op})
            try:
                info = create(project, args)
                if op == "convert":
                    result = info
                else:
                    ingest(project, fonts, **info)
                    result.update(selected=project.name, message="Saved to Workshop.")
                    if op == "recolor":
                        theme = info["theme"]
                        if theme:
                            publish_recolor(LIBRARY / project.name, theme)
                            what = "Wallpaper and startup intro" if info.get("intro") else "Wallpaper"
                            result["message"] = f"{what} added to {theme}. Choose Apply to switch."
                        else:
                            result["message"] = "Saved to Workshop. No active theme was found."
            except Exception:
                # A failed local command cannot be completed later by an agent.
                if not (LIBRARY / project.name).exists():
                    (project / "result.json").unlink(missing_ok=True)
                raise
    errors = []
    watch = []
    for project in PROJECTS.iterdir():
        if not re.fullmatch("[0-9a-f]{32}", project.name) or project.is_symlink() or (LIBRARY / project.name).exists():
            continue
        if (project / "result.json").exists():
            try:
                ingest(project, fonts)
                continue
            except Exception as error:
                errors.append(str(error))
        if (project / "pending").is_file():
            watch.append(str(project))
    gallery = sorted((p for p in LIBRARY.iterdir() if not p.is_symlink() and re.fullmatch("[0-9a-f]{32}", p.name)),
                     key=lambda p: (p / "assets.json").stat().st_mtime_ns if (p / "assets.json").is_file() else 0, reverse=True)
    items = []
    for folder in gallery:
        if (folder / "deleted.json").exists():
            continue
        try:
            items.append(entry(folder))
        except (ValueError, OSError) as error:
            errors.append(str(error))
    styles = [dict(key=key, title=value[0], keywords=value[1]) for key, value in REFERENCES.items()]
    slug = active_theme()
    desktop = current()
    backgrounds = theme_wallpapers(slug)
    published = {theme_target(LIBRARY / item["id"], slug, item).as_uri(): item
                 for item in items if slug and item.get("theme") == slug and item.get("wallpaper")}
    drafts = {draft_target(slug, item["id"], local(item[key])).as_uri(): item
              for item in items if slug and item.get("wallpaper") and not item.get("theme")
              for key in ("wallpaper", "still") if item.get(key)}
    for background in backgrounds:
        draft = drafts.get(background["wallpaper"])
        if draft:
            draft["inTheme"] = True
            background["name"] = draft.get("name") or "Workshop wallpaper"
        creation = published.get(background["wallpaper"])
        if creation:
            creation["published"] = background["wallpaper"]
        background["bundled"] = background["wallpaper"].startswith((CURRENT.parent / "theme/backgrounds").as_uri() + "/")
    folders = [CURRENT.parent, CURRENT.parent / "theme", CONFIG / "omarchy/backgrounds",
               CONFIG / "omarchy/branding", *wallpaper_dirs(slug)]
    return dict(result, items=items, styles=styles, themeSlug=slug, backgrounds=backgrounds,
                removedOriginals=len(exclusions(slug)),
                desktopWatch=[str(folder) for folder in folders if folder.is_dir()],
                current=desktop, fonts=fonts, agent=agent(), watch=watch, pending=bool(watch),
                canRestore=last.exists(), warning=errors[-1] if errors else "")


if __name__ == "__main__":
    if len(sys.argv) == 3 and sys.argv[1] == "--sync-wallpapers":
        sync_wallpapers(sys.argv[2])
        sys.exit(0)
    try:
        print(json.dumps(main(json.load(sys.stdin), Path(sys.argv[1]))))
    except Exception as error:
        print(json.dumps({"error": str(error)}))
