"""Workshop integration tests with an isolated home and a simulated Omarchy."""
import json
import os
from pathlib import Path
import re
import shutil
import subprocess
import sys
import tempfile
import time
import unittest
from uuid import uuid4

from PIL import Image

REPO = Path(__file__).resolve().parents[1]
SKILLS = REPO / "skills"
WORKER = REPO / "src/workshop.py"

FAKE = """#!/bin/sh
case "$1 $2" in
  'default agent') [ -f "$HOME/agent" ] || exit 1; cat "$HOME/agent" ;;
  'agent prompt') [ "$#" = 3 ] || exit 1; printf %s "$3" > "$HOME/prompt" ;;
  'font list') printf 'Old Mono\\nDejaVu Sans Mono\\n' ;;
  'font current') cat "$HOME/font" ;;
  'font set') echo "$3" > "$HOME/font"; echo changed > "$HOME/.config/fontconfig/fonts.conf" ;;
  'theme bg') [ "$3" = set ] || exit 1
      [ ! -f "$HOME/fail" ] || { rm "$HOME/fail"; exit 1; }
      ln -sfn "$4" "$HOME/.local/state/omarchy/current/background" ;;
  'transcode ascii') printf '█▄▀\\n' > "$4" ;;
  *) exit 1 ;;
esac
"""


class Workshop(unittest.TestCase):
    def setUp(self):
        temp = tempfile.TemporaryDirectory()
        self.addCleanup(temp.cleanup)
        self.home = h = Path(temp.name)
        self.env = dict(os.environ, HOME=str(h), XDG_DATA_HOME=str(h / "data"),
                        PATH=f"{h}:" + os.environ["PATH"], OMARCHY_PATH=str(h), XDG_RUNTIME_DIR=str(h))
        self.root = h / "data/ricestudio/workshop"
        (h / "omarchy").write_text(FAKE)
        (h / "omarchy").chmod(0o700)
        (h / "font").write_text("Old Mono")
        self.fontconfig = h / ".config/fontconfig/fonts.conf"
        self.fontconfig.parent.mkdir(parents=True)
        self.fontconfig.write_text("custom")
        self.bg = h / ".local/state/omarchy/current/background"
        self.bg.parent.mkdir(parents=True)
        self.source = h / "moon and sky.png"
        Image.new("RGB", (40, 20), "navy").save(self.source)
        self.bg.symlink_to(self.source)
        self.about = h / ".config/omarchy/branding/about.txt"
        self.about.parent.mkdir(parents=True)
        self.about.write_text("old\n")
        self.sentinel = h / ".config/ricestudio/drafts.json"
        self.sentinel.parent.mkdir()
        self.sentinel.write_text("untouched")

    def call(self, op="scan", error=False, **args):
        result = subprocess.run([sys.executable, "-I", WORKER, SKILLS], env=self.env,
                                input=json.dumps(dict(args, op=op)), text=True,
                                capture_output=True, check=True, timeout=30)
        reply = json.loads(result.stdout)
        self.assertEqual(error, "error" in reply, reply)
        self.assertEqual(self.sentinel.read_text(), "untouched")
        return reply

    def project(self):
        folder = self.root / "projects" / uuid4().hex
        folder.mkdir(parents=True)
        return folder

    def test_manual(self):
        self.assertFalse(self.call()["agent"])
        url = self.source.as_uri()
        self.call("import", url=url)
        self.call("recolor", url=url, dark="#000000", light="#cccccc")
        self.assertEqual(len(self.call()["items"]), 2)
        self.assertEqual(Image.open(self.source).getpixel((0, 0)), (0, 0, 128))
        self.assertEqual(self.call("convert", mode="ascii", width=54, height=26,
                                   threshold=50, invert=True, url=url)["converted"], "#_^")
        both = self.call("save", assets=dict.fromkeys(["screensaver", "about"], "#" * 80))
        self.assertEqual(len(both["items"][0]["about"]), 54)
        self.assertEqual(len(both["items"][0]["screensaver"]), 80)
        self.call("save", assets={"about": "字"*30}, error=True)
        self.call("save", assets={"screensaver": "x\n"*27}, error=True)
        self.assertEqual(self.about.read_text(), "old\n")

    def test_creation_names(self):
        saved = self.call("save", name="  Moon / 星  ", assets={"about": "x", "screensaver": "x"})
        ident = saved["selected"]
        item, = self.call()["items"]
        self.assertEqual(item["name"], "Moon / 星")
        self.call("rename", id=ident, name="   ", error=True)
        self.call("rename", id="../projects", name="No", error=True)
        self.call("rename", id=ident, name="Moonrise")
        self.call("delete", id=ident)
        recovered, = self.call("undelete", id=ident)["items"]
        self.assertEqual(recovered["name"], "Moonrise")
        self.assertEqual(recovered["created"], item["created"])
        self.call("save", name="x" * 61, assets={"about": "x"}, error=True)
        self.call("save", name="   ", assets={"about": "x"}, error=True)
        self.assertEqual(len(self.call()["items"]), 1)

    def test_theme_wallpaper_browser(self):
        self.bg.with_name("theme.name").write_text("night")
        bundled = self.bg.parent / "theme/backgrounds"
        extra = self.home / ".config/omarchy/backgrounds/night"
        for folder in (bundled, extra):
            folder.mkdir(parents=True)
        first = bundled / "1-moon.png"
        second = extra / "2-dawn.png"
        shutil.copy(self.source, first)
        shutil.copy(self.source, second)
        (extra / "notes.txt").write_text("not a wallpaper")
        (extra / "intros").mkdir()
        (extra / "intros/2-dawn.mp4").write_bytes(b"reference only")
        inventory = self.call()
        self.assertFalse(inventory["pending"])
        self.assertIn(str(self.bg.parent), inventory["desktopWatch"])
        moon, dawn = inventory["backgrounds"]
        self.assertEqual(moon["wallpaper"], first.as_uri())
        self.assertEqual(dawn["intro"], (extra / "intros/2-dawn.mp4").as_uri())
        self.assertEqual(dawn["name"], "Dawn")
        args = dict(native=second.as_uri(), revision=dawn["revision"], kinds=["wallpaper"])
        self.call("apply", **args)
        self.assertEqual(self.bg.resolve(), second)
        self.call("restore")
        self.assertEqual(self.bg.resolve(), self.source)
        self.bg.with_name("theme.name").write_text("day")
        self.call("apply", error=True, **args)
        self.assertEqual(self.call()["backgrounds"], [moon])
        self.call("apply", error=True, native=self.source.as_uri(), revision=moon["revision"], kinds=["wallpaper"])
        self.assertEqual(self.bg.resolve(), self.source)

    def test_archive_wallpaper(self):
        self.bg.with_name("theme.name").write_text("night")
        folder = self.bg.parent / "theme/backgrounds"
        folder.mkdir(parents=True)
        wallpaper = folder / "Moon & stars.png"
        shutil.copy(self.source, wallpaper)
        self.bg.unlink()
        self.bg.symlink_to(wallpaper)
        (folder / "intros").mkdir()
        intro = folder / "intros/Moon & stars.mp4"
        intro.write_bytes(b"intro")
        item, = self.call()["backgrounds"]
        self.assertTrue(item["bundled"])
        args = dict(slug="night", url=item["wallpaper"], revision=item["revision"])
        self.call("deleteWallpaper", error=True, **dict(args, url=self.source.as_uri()))
        self.call("deleteWallpaper", error=True, **dict(args, revision="stale"))
        self.call("deleteWallpaper", error=True, **args)  # last wallpaper
        alternate = folder / "other.png"
        shutil.copy(self.source, alternate)
        (self.home / "fail").touch()
        self.call("deleteWallpaper", error=True, **args)
        self.assertTrue(wallpaper.exists())
        removed = self.call("deleteWallpaper", **args)
        self.assertFalse(wallpaper.exists())
        self.assertEqual(len(removed["backgrounds"]), 1)
        self.assertEqual(removed["removedOriginals"], 1)
        self.assertEqual(self.bg.resolve(), alternate)
        self.assertEqual(intro.read_bytes(), b"intro")
        wallpaper.write_bytes(b"replacement")
        self.call("recoverWallpaper", error=True, id=removed["archived"])
        self.assertEqual(wallpaper.read_bytes(), b"replacement")
        wallpaper.unlink()
        restored = self.call("recoverWallpaper", id=removed["archived"])
        self.assertEqual(restored["backgrounds"][0]["wallpaper"], wallpaper.as_uri())
        self.assertEqual(self.bg.resolve(), alternate)
        self.assertEqual(restored["removedOriginals"], 0)

    def test_theme_hook_and_merge(self):
        theme = self.bg.with_name("theme.name")
        theme.write_text("night")
        originals = self.bg.parent / "theme/backgrounds"
        personal = self.home / ".config/omarchy/backgrounds/night"
        originals.mkdir(parents=True)
        personal.mkdir(parents=True)
        keep = personal / "custom.png"
        shutil.copy(self.source, keep)
        for name in ("one.png", "two.png"):
            shutil.copy(self.source, originals / name)
            tile = self.call()["backgrounds"][0]
            self.call("deleteWallpaper", slug="night", url=tile["wallpaper"], revision=tile["revision"])
        for name in ("one.png", "two.png"):
            shutil.copy(self.source, originals / name)
        self.bg.unlink()
        self.bg.symlink_to(originals / "one.png")
        def hook():
            subprocess.run([sys.executable, "-I", WORKER, "--sync-wallpapers", "night"],
                           env=self.env, check=True, timeout=10)
        theme.write_text("day")
        hook()
        self.assertTrue((originals / "one.png").exists())
        theme.write_text("night")
        hook()
        hook()
        self.assertEqual(self.bg.resolve(), keep)
        self.assertEqual(len(self.call()["backgrounds"]), 1)
        restored = self.call("restoreOriginals", slug="night")
        self.assertEqual(restored["removedOriginals"], 0)
        self.assertEqual(len(restored["backgrounds"]), 3)
        self.assertEqual(self.bg.resolve(), keep)
        hook()
        self.assertEqual(len(self.call()["backgrounds"]), 3)

    def test_draft_publication(self):
        self.bg.with_name("theme.name").write_text("night")
        draft = self.call("import", url=self.source.as_uri(), name="Blue sky")
        self.assertFalse(draft["backgrounds"])
        args = dict(id=draft["selected"], kinds=["wallpaper"])
        (self.home / "fail").touch()
        self.call("apply", error=True, **args)
        self.assertFalse(self.call()["backgrounds"])
        result = self.call("apply", **args)
        self.assertTrue(result["items"][0]["inTheme"])
        self.assertEqual(result["backgrounds"][0]["name"], "Blue sky")
        self.assertEqual(result["backgrounds"][0]["wallpaper"], self.bg.resolve().as_uri())

    def test_theme_recolor(self):
        theme = self.bg.with_name("theme.name")
        theme.write_text("after-hours\n")
        args = dict(url=self.source.as_uri(), dark="#100620", light="#af53f0", name="Lunar / Violet")
        result = self.call("recolor", **args)
        directory = self.home / ".config/omarchy/backgrounds/after-hours"
        published, = directory.glob("*.png")
        self.assertTrue(published.name.startswith("lunar-violet-"))
        self.assertEqual(result["items"][0]["published"], published.as_uri())
        self.assertEqual(result["items"][0]["name"], "Lunar / Violet")
        self.assertEqual(self.bg.resolve(), self.source)
        self.assertEqual(published.read_bytes(), (self.root / "gallery" / result["selected"] / "wallpaper.png").read_bytes())
        self.call("apply", id=result["selected"], kinds=["wallpaper"])
        self.assertEqual(self.bg.resolve(), published)
        self.call("restore")
        self.assertEqual(self.bg.resolve(), self.source)
        published.write_bytes(b"new user file")
        self.call("apply", id=result["selected"], kinds=["wallpaper"], error=True)
        self.assertEqual(published.read_bytes(), b"new user file")
        self.call("delete", id=result["selected"], error=True)
        self.assertEqual(published.read_bytes(), b"new user file")
        self.assertEqual(self.call()["items"][0]["id"], result["selected"])
        theme.write_text("../escape")
        self.call("recolor", error=True, **args)
        self.assertFalse((directory.parent.parent / "escape").exists())

    @unittest.skipUnless(shutil.which("ffmpeg") and shutil.which("ffprobe"), "optional intro support")
    def test_recolored_intro(self):
        if "libx264" not in subprocess.check_output(["ffmpeg","-hide_banner","-encoders"], text=True):
            self.skipTest("No H.264 encoder")
        self.bg.with_name("theme.name").write_text("night")
        clip = self.home / "intros/moon and sky.mp4"
        clip.parent.mkdir()
        subprocess.run(["ffmpeg", "-loglevel", "error", "-f", "lavfi", "-i",
                        "testsrc2=size=128x80:rate=12:duration=1", "-c:v", "libx264", clip], check=True)
        original = clip.read_bytes()
        result = self.call("recolor", url=self.source.as_uri(), dark="#080018", light="#e000ff")
        self.assertIn("intro", result["items"][0])
        directory = self.home / ".config/omarchy/backgrounds/night"
        still, = directory.glob("*.png")
        intro = directory / "intros" / (still.stem + ".mp4")
        self.assertEqual(clip.read_bytes(), original)
        self.assertNotEqual(intro.read_bytes(), original)
        def timestamps(path):
            return subprocess.check_output(["ffprobe", "-v", "error", "-select_streams", "v",
                "-show_entries", "frame=best_effort_timestamp_time:stream=width,height,duration", "-of", "json", path])
        self.assertEqual(timestamps(clip), timestamps(intro))
        pixels = subprocess.check_output(["ffmpeg","-v","error","-i",intro,"-frames:v","1",
                                          "-pix_fmt","rgb24","-f","rawvideo","-"])
        self.assertLess(max(pixels[1::3]), 35)
        self.assertGreater(max(pixels[2::3]), 180)
        self.call("apply", id=result["selected"], kinds=["wallpaper"])
        self.assertEqual(self.bg.resolve(), still)
        remembered = self.bg.parent.parent / "theme-backgrounds/night"
        remembered.parent.mkdir(exist_ok=True)
        remembered.write_text(str(still))
        self.call("delete", error=True, id=result["selected"])
        fallback = directory / "fallback.png"
        shutil.copy(self.source, fallback)
        self.call("delete", id=result["selected"])
        self.assertEqual(self.bg.resolve(), fallback)
        self.assertFalse(still.exists())
        self.assertFalse(intro.exists())
        self.assertEqual(clip.read_bytes(), original)
        self.assertTrue(self.bg.is_file())
        self.assertEqual(self.bg.resolve(), Path(remembered.read_text().strip()))
        self.call("undelete", id=result["selected"])
        self.assertEqual(self.bg.resolve(), fallback)
        self.assertTrue(still.is_file())
        self.assertEqual(timestamps(clip), timestamps(intro))
        clip.unlink()
        self.call("restore")
        restored = self.bg.resolve()
        self.assertEqual((restored.parent / "intros/original.mp4").read_bytes(), original)

    def test_bad_intro(self):
        self.bg.with_name("theme.name").write_text("night")
        clip = self.home / "intros/moon and sky.mp4"
        clip.parent.mkdir()
        clip.write_text("bad media")
        self.call("recolor", error=True, url=self.source.as_uri(), dark="#123456", light="#ffffff")
        self.assertFalse((self.home / ".config/omarchy/backgrounds/night").exists())
        self.assertFalse(self.call()["items"])

    def test_visual_brief(self):
        args = dict(task="about", discuss=False, brief={"direction": "Use a crescent"},
                    context={"Wallpaper": self.source.as_uri(), "Palette": {"colors": {"accent": "#aa39ff"}},
                             "Workspaces": {"active": "Fill", "idle": "Outline"}})
        response = self.call("request", **args)
        prompt = response["prompt"]
        self.assertIn("Read only brief.json", prompt)
        self.assertNotIn("environmental motion", prompt)
        project = Path(prompt.split("Project: ")[1].splitlines()[0])
        brief = json.loads((project / "brief.json").read_text())
        guide = brief["visualGuide"]
        self.assertEqual(guide["reference"], "Astronomical plates")
        self.assertIn("violet accent #aa39ff", guide["desktop"])
        self.assertTrue((project / "study.png").is_file())
        self.assertEqual(brief["direction"], "Use a crescent")
        self.assertIn("54×26", brief["drawing"])
        self.assertNotIn(str(self.source), json.dumps(brief))
        args.update(task="screensaver", context={}, brief={"style": "water"})
        response = self.call("request", **args)
        project = Path(response["prompt"].split("Project: ")[1].splitlines()[0])
        brief = json.loads((project / "brief.json").read_text())
        guide = brief["visualGuide"]
        self.assertNotIn("wallpaper", guide)
        self.assertNotIn("desktop", guide)
        self.assertFalse((project / "study.png").exists())
        self.assertEqual(guide["reference"], "Marine linocuts")
        self.assertIn("80×26", brief["drawing"])

    def test_drawing_tool(self):
        import shlex
        for task in ("about", "screensaver"):
            result = self.call("request", task=task, discuss=False, brief={}, context={})
            project = Path(result["prompt"].split("Project: ")[1].splitlines()[0])
            brief = json.loads((project / "brief.json").read_text())
            def draw(data):
                return subprocess.run(shlex.split(brief["command"]), input=json.dumps(data),
                                      cwd=project, env=self.env, capture_output=True, text=True)
            self.assertNotEqual(draw({"text": "界" * 41}).returncode, 0)
            self.assertFalse((project / "result.json").exists())
            sample = json.loads(brief["drawing"].split("For example ")[1].split(" cuts")[0])
            if task == "screensaver":
                sample = {"text": "x" * 80}
            proc = draw(sample)
            self.assertEqual(proc.returncode, 0, proc.stderr)
            self.assertNotEqual(draw({"text": "overwrite"}).returncode, 0)
            item = next(i for i in self.call()["items"] if i["id"] == project.name)
            self.assertIn("▀" if task == "about" else "x" * 80, item[task])

    def test_handoff(self):
        args = dict(task="wallpaper-animation", agent="opencode", discuss=True,
                    brief={"direction": "$(touch ignored)\n'quoted'"}, context={"Motion": {"speed": 50}})
        fallback = self.call("request", **args)
        self.assertIn("ricestudio-wallpaper-animation/SKILL.md", fallback["prompt"])
        self.assertFalse((self.home / "prompt").exists())
        (self.home / "agent").write_text("opencode")
        result = self.call("request", **args)
        for _ in range(50):
            if (self.home / "prompt").is_file():
                break
            time.sleep(0.01)
        self.assertEqual((self.home / "prompt").read_text(), result["prompt"])
        project = Path(result["prompt"].split("Project: ")[1].splitlines()[0])
        self.assertEqual(json.loads((project / "context.json").read_text()), args["context"])
        self.assertFalse(list(project.glob("reference*")))
        self.assertFalse(self.call()["items"])
        (project / "result.json").write_text('{"wallpaper":"sky.png"}')
        self.assertTrue(self.call()["warning"])
        shutil.copy(self.source, project / "sky.png")
        self.assertEqual(len(self.call()["items"]), 1)
        (project / "sky.png").write_text("changed")
        self.assertEqual(len(self.call()["items"]), 1)
        (self.home / "agent").write_text("codex")
        self.assertEqual(self.call()["agent"], "codex")

    def test_untrusted(self):
        folder = self.project()
        (folder / "link.txt").symlink_to(self.sentinel)
        (folder / "bad.png").write_text("#!/bin/sh\nexit 0")
        for asset in [{"about": "../outside"}, {"about": str(self.sentinel)}, {"about": "link.txt"},
                      {"about": "bad.txt"}, {"wallpaper": "bad.png"}, {"font": "Missing"},
                      {"script": "bad.png"}, {"wallpaper": "file.m3u8"}, {"about": ["x"]}]:
            (folder / "result.json").write_text(json.dumps(asset))
            (folder / "bad.txt").write_text("\x1b[1m")
            result = self.call()
            self.assertTrue(result["warning"])
            self.assertFalse(result["items"])

    def test_apply_restore_rollback(self):
        item = self.call("save", assets={"about":"new", "screensaver":"stars",
                                        "font":"DejaVu Sans Mono", "wallpaper":self.source.as_uri()})
        args = dict(id=item["selected"], kinds=["about"])
        self.call("apply", **args)
        self.assertEqual(self.about.read_text(), "new\n")
        self.assertEqual(self.fontconfig.read_text(), "custom")
        self.call("restore")
        self.assertEqual(self.about.read_text(), "old\n")
        args["kinds"] += ["screensaver", "font", "wallpaper"]
        (self.home / "fail").touch()
        failure = self.call("apply", error=True, **args)
        self.assertIn("rolled back", failure["error"])
        self.assertEqual(self.fontconfig.read_text(), "custom")
        self.assertEqual(self.about.read_text(), "old\n")
        self.assertFalse(self.about.with_name("screensaver.txt").exists())
        self.call("apply", **args)
        self.assertEqual(self.fontconfig.read_text(), "changed\n")
        self.assertEqual(self.about.read_text(), "new\n")
        self.call("restore")
        self.assertEqual(self.bg.read_bytes(), self.source.read_bytes())
        self.assertEqual(self.fontconfig.read_text(), "custom")
        self.assertEqual(self.about.read_text(), "old\n")

    def test_preserve_later_edits(self):
        saved = self.call("save", assets={"font": "DejaVu Sans Mono"})
        self.call("apply", id=saved["selected"], kinds=["font"])
        self.fontconfig.write_text("a new edit")
        self.call("restore", error=True)
        self.assertEqual(self.fontconfig.read_text(), "a new edit")

    @unittest.skipUnless(shutil.which("ffmpeg"), "optional video support")
    def test_import_video(self):
        clip = self.home / "clip.mp4"
        subprocess.run(["ffmpeg", "-v", "error", "-f", "lavfi", "-i",
                        "color=blue:size=64x64:duration=1", "-c:v", "mpeg4", clip], check=True)
        result = self.call("import", url=clip.as_uri())
        self.assertIn("still", result["items"][0])
        self.call("apply", id=result["selected"], kinds=["wallpaper"], static=True)
        self.assertEqual(self.bg.resolve().name, "still.png")
        self.call("restore")
        self.assertEqual(self.bg.resolve(), self.source)

    def test_delete_and_recover(self):
        first = self.call("import", url=self.source.as_uri())["selected"]
        other = self.call("save", assets={"about": "Moon", "screensaver": "Sky"})["selected"]
        self.call("apply", id=first, kinds=["wallpaper"])
        active = self.bg.resolve()
        self.call("delete", id="../projects", error=True)
        self.call("delete", id=first)
        self.assertTrue(active.is_file())
        self.assertEqual(self.bg.resolve(), active)
        self.assertEqual([i["id"] for i in self.call()["items"]], [other])
        self.call("apply", id=first, kinds=["wallpaper"], error=True)
        self.call("delete", id=other)
        self.assertFalse(self.call()["items"])
        self.call("undelete", id=other)
        recovered = self.call()["items"][0]
        self.assertEqual(recovered["about"], "Moon")
        self.assertEqual(recovered["screensaver"], "Sky")
        self.call("restore")
        self.assertEqual(self.bg.resolve(), self.source)

    def test_skills(self):
        files = list(SKILLS.glob("*/SKILL.md"))
        self.assertEqual(len(files), 7)
        for path in files:
            text = path.read_text()
            self.assertIn("name: " + path.parent.name + "\n", text)
            self.assertIn('version: "1.0.0"', text)
            for link in re.findall(r"\]\(([^)]+)\)", text):
                self.assertTrue((path.parent / link).is_file())
            example = json.loads(text.split("```json")[1].split("```")[0])
            project = self.project()
            for kind, value in example.items():
                if kind == "wallpaper" and value.endswith(".mp4"):
                    if not shutil.which("ffmpeg"):
                        self.assertEqual(value, "loop.mp4")
                        break
                    subprocess.run(["ffmpeg","-loglevel","error","-f","lavfi","-i",
                                    "color=blue:size=64x64:duration=1","-c:v","mpeg4",project / value],check=True)
                elif kind == "wallpaper":
                    shutil.copy(self.source, project / value)
                elif kind != "font":
                    (project / value).write_text("  /\\")
            else:
                (project / "result.json").write_text(json.dumps(example))
                result = self.call()
                self.assertFalse(result["warning"])
                self.assertIn(project.name, [i["id"] for i in result["items"]])


if __name__ == "__main__":
    unittest.main()
