---
name: ricestudio-wallpaper
description: Design, fit or recolor still wallpapers for Rice Studio. Use the animation skill for video.
metadata:
  version: "1.0.0"
---

# Rice Studio Wallpaper

Follow [Workshop](../ricestudio-workshop/SKILL.md) for privacy, discussion and delivery. Read the project's brief.json and context.json. All creative answers are optional. In discussion only, ask when useful. Which subject should draw the eye? Keep the original framing, or allow a crop? Which colors must stay unchanged?

A recolor requires the supplied wallpaper. Creation can start from a description. Use optional Display resolution and aspect, Palette, Bar position and pinned preferences. Inspect the actual reference if supplied. Keep quiet space behind the bar and test center crops. For example, use the muted surface for a dusk sky with a single accent reflection.
Check Pillow or ImageMagick locally. Map luminance through palette stops for a composition-preserving recolor. For new imagery, distinguish available illustration tools from external image generation. If generation is unavailable, use a local illustration with a distinct silhouette and deliberate negative space.
Decode the exported PNG or JPEG, verify dimensions and compare framing and contrast against the source at display size. Preview in Wallpapers before the user applies via omarchy theme bg set.

## Draft delivery

Work only in the assigned project. Preserve originals, prior drafts and desktop settings. Return data only. Never install, apply, edit configuration or execute returned files. Use new flat filenames with ASCII letters, digits, dots, hyphens or underscores. Use UTF-8 text without control codes, links or tabs. Limit media to 256 MiB. Write result.json last by atomic rename after validation. Example:

```json
{"wallpaper": "dusk.png"}
```

On failure keep source files intact and report the failed check. Use a fresh project for a revision after import. Workshop retains backups for Restore after application.
