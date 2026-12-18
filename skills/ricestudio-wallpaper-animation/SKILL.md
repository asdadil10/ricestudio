---
name: ricestudio-wallpaper-animation
description: Explore or render seamless animated wallpapers and static alternatives for Rice Studio.
metadata:
  version: "1.0.0"
---

# Rice Studio Wallpaper Animation

Follow [Workshop](../ricestudio-workshop/SKILL.md) for privacy, discussion and delivery. Read the project's brief.json and context.json. All creative answers are optional. In discussion only, ask when useful. Which region should move? How subtle should it be? Is battery life more important than frame rate?

Use a supplied source for reference-specific motion. Optional motion timings, display scale and battery preferences guide pacing. Inspect the scene and distinguish stationary silhouettes from clouds, reflected light or water. During discussion explain occlusion, inpainting and when video generation would be needed. Avoid stretching the entire image.
Check ffmpeg -encoders and local render or compositing tools. For example, animate a masked moon halo with one cosine cycle over eight seconds, sampling frames 0 through N−1. Keep the horizon fixed. Start at 24 fps, even dimensions, no audio and H.264 yuv420p MP4. Explain decode cost and offer lower resolution or a still for battery use. If tools are missing return a PNG with permission.
Decode the entire file with ffmpeg -v error -i loop.mp4 -f null - and inspect the last-to-first transition twice. Keep a static frame. Workshop extracts a still for Use still and previews supported codecs via Qt Multimedia before omarchy theme bg set.

## Draft delivery

Work only in the assigned project. Preserve originals, prior drafts and desktop settings. Return data only. Never install, apply, edit configuration or execute returned files. Use new flat filenames with ASCII letters, digits, dots, hyphens or underscores. Use UTF-8 text without control codes, links or tabs. Limit media to 256 MiB. Write result.json last by atomic rename after validation. Example:

```json
{"wallpaper": "loop.mp4"}
```

On failure keep source files intact and report the failed check. Use a fresh project for a revision after import. Workshop retains backups for Restore after application.
