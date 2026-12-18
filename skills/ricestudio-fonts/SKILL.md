---
name: ricestudio-fonts
description: Compare installed monospace fonts and recommend readable alternatives for Rice Studio.
metadata:
  version: "1.0.0"
---

# Rice Studio Fonts

Follow [Workshop](../ricestudio-workshop/SKILL.md) for privacy, discussion and delivery. Read the project's brief.json and context.json. All creative answers are optional. In discussion only, ask when useful. Prioritize code clarity, density or symbols? Which languages or glyphs matter?

Use the shared installed inventory for an applicable choice. Optional palette, workspace labels and current font inform readability. If the inventory was excluded, discuss requirements without probing the machine. When shared, omarchy font list is the inventory interface. Check fc-query availability for coverage, otherwise use the Workshop font comparison.
Compare 0 O, 1 l I, punctuation, workspace labels, box drawing, Braille and code at the intended size. Explain tradeoffs such as an open zero versus a slashed zero. Use the exact installed family in result.json. The sample family below is illustrative. For an uninstalled suggestion explain how to locate and install the verified package manually, then refresh Fonts. Never install a package. Without an installed choice provide advice alone.
Preview both candidates side by side and inspect missing glyph warnings. Only Rice Studio invokes omarchy font set.

## Draft delivery

Work only in the assigned project. Preserve originals, prior drafts and desktop settings. Return data only. Never install, apply, edit configuration or execute returned files. Use new flat filenames with ASCII letters, digits, dots, hyphens or underscores. Use UTF-8 text without control codes, links or tabs. Limit media to 256 MiB. Write result.json last by atomic rename after validation. Example:

```json
{"font": "DejaVu Sans Mono"}
```

On failure keep source files intact and report the failed check. Use a fresh project for a revision after import. Workshop retains backups for Restore after application.
