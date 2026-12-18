---
name: ricestudio-screensaver
description: Create terminal-safe screensaver text artwork for Rice Studio within an 80 by 26 grid.
metadata:
  version: "1.0.0"
---

# Rice Studio Screensaver

## Direct creation

Draw one wide composition around 64×18 cells, at most 80×26. Leave breathing room. Repeat a distinctive contour with a change of scale, like a ridge reflected in water. Use the supplied command with a single JSON object on stdin. It packs two pixel rows per cell into ▀▄█ and delivers the files. For example {"size":[12,8],"shapes":[["ellipse",1,1,0,10,7],["ellipse",0,4,0,10,5]]} cuts a crescent. Design your own silhouette. Size is pixel width and even pixel height. Integer coordinates start at 0. Shapes in order use ink 1 or erase 0, then x,y pairs. Use ellipse with two bounding corners, polygon for fills or line for strokes. For requested lettering or ASCII supply {"text":"your artwork"} instead. No tabs or control codes.

## Discussion and preview

Follow [Workshop](../ricestudio-workshop/SKILL.md). In discussion only, ask which shape matters and whether to keep an existing mark. All context is optional. Use the shared font and artwork if present. Never infer initials. Rice Studio previews the grid, checks glyph coverage and owns ~/.config/omarchy/branding/screensaver.txt. Leave native animation untouched.

## Draft delivery

Work only in the assigned project. Preserve originals, prior drafts and desktop settings. Return data only. Never install, apply, edit configuration or execute returned files. Use new flat filenames with ASCII letters, digits, dots, hyphens or underscores. Use UTF-8 text without control codes, links or tabs. Limit media to 256 MiB. Write result.json last by atomic rename after validation. Example:

```json
{"screensaver": "saver.txt"}
```

On failure keep source files intact and report the failed check. Use a fresh project for a revision after import. Workshop retains backups for Restore after application.
