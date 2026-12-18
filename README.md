# Rice Studio 0.6 · Private beta

A local editor for Hyprland and Omarchy. The sidebar contains Workspaces, Top Bar, Widgets, Windows, Effects, Motion, Colors and Workshop. Desktop Sign has been retired. The [initial UX audit](docs/design-guide.html) describes the earlier v0.2 build.

## Install on Omarchy

Use a disposable Omarchy profile for this beta. You need the Quickshell bar, JSON shell layout, theme hooks and Lua-based Hyprland configuration. **Live desktop starts enabled.** Clicking a preset can write desktop settings before Save, and a crash can leave those changes in place. Back up your desktop configuration first.

### 1. Build and test

On Arch-based Omarchy, install the dependencies and build as your normal user. The build requires CMake 3.21+, C++17, Qt 6.8+ and Python 3.11+.

```sh
sudo pacman -S --needed git base-devel cmake dbus qt6-base qt6-declarative qt6-svg ffmpeg python python-pillow ttf-dejavu
git clone https://github.com/asdadil10/ricestudio.git
cd ricestudio
bin/test
```

Continue once all tests pass. If the session has no D-Bus, run `dbus-run-session -- bin/test`. For in-app video playback, install `qt6-multimedia` with a compatible codec. Widget icons use a bundled subset of [Font Awesome Free](share/Font-Awesome-LICENSE.txt).

### 2. Install for your account

Close any running copy of Rice Studio. This command installs the app, launcher and two Omarchy theme hooks, runs the settings migration and updates an existing Rice Studio widget. Run it without sudo.

```sh
cmake --install build --prefix "$HOME/.local"
```

### 3. Connect the desktop

For workspace and Hyprland integration, run the setup helper once. It backs up changed files under `~/.config/ricestudio/backups/setup-*`, installs the workspace widget, replaces the stock workspace entry or adds one on the left, and adds a loader to `~/.config/hypr/hyprland.lua`. For a custom Omarchy location, set `OMARCHY_PATH` to the installation root first.

```sh
python3 ~/.local/share/ricestudio/setup_desktop.py
```

Sign out and back in. Open **Rice Studio** from the launcher or run `~/.local/bin/ricestudio`. To explore in the editor, turn off **Live desktop** before selecting a preset. **Save** applies your draft to the desktop even with Live off.

## Experiment without losing your choices

1. Pin settings you want to keep. You can still change a pinned setting directly.
2. Open **Variations** on a design page. Choose the aspects and range in **Variation settings**. Use the arrow keys or click a thumbnail to preview it. **Regenerate** creates another set. Each component remembers its own choices.
3. Hold **Compare** or press C to see the draft. **Keep** adds the variation to the draft as one undo step.
4. Use **+ Save** in the preset row to name a component, or **Save variation** to collect a preview directly. The row shows the four most recent saves, with built-in presets filling empty slots. **More…** shows both saved and built-in presets with thumbnails. **Gallery** previews the built-ins side by side. Hover a preset or variation to try it in the main preview, or use the arrow keys to browse. Motion replays automatically. Click or press Enter to choose a preset. Generated variations still require **Keep**. **Saved looks** stores whole designs. **Save** commits the desktop draft.

Workspace variations coordinate labels, shapes, spacing and indicators. Windows pairs inner and outer gaps with border and corner treatments. Motion coordinates timing, distance and zoom. Use **Replay samples** to compare animations. In Colors, **Preserve color** keeps the current hues while varying lightness. Turn it off to explore coordinated tints.

## Top Bar and Widgets

**Top Bar** controls placement, thickness, background and font scaling. Choose **Clear**, **Glass blur** with up to 60% tint, or **Solid** with adjustable opacity. Omarchy uses Hyprland’s shared blur settings. Bar variations preserve placement and widget layout. Left and right bars appear horizontally in the preview, with the side labeled and the actual bar width shown as thickness.

Click a zone in the bar preview to open **Widgets**. Drag a card or list row to reorder it within its zone. On touchscreens, press and hold first. Press Escape to cancel or use Undo after dropping. Use the inspector to reorder, move, hide or restore it, or edit the clock format. Tray and Hidden have their own tabs.

Bar changes are staged alongside other desktop settings. Omarchy reads bar edits directly. Crossing the native 35% glass limit adds or removes a Hyprland blur rule for the translucent bar and reloads Hyprland’s configuration. Rice Studio uses `hyprctl reload config-only` for window, effects, motion and glass edits to preserve live monitor scaling and placement. Save to retain the hidden widget list for later sessions.

## Effects

Choose **Blur**, **Shadow** or **Glow**. **System** inherits the desktop configuration. **On** applies the displayed options, and **Off** disables that effect. Editing an option turns its effect on. Use **Live desktop** to see the compositor’s rendering on your windows, including animated blur styles. The specimen approximates the effects on a translucent sample window.

Blur controls the compositor’s shared blur, including glass surfaces. Shadow controls the outer shade and its offset. Glow colors the inside edges of windows. Its color defaults to **System accent**. Choose **Border** to follow the theme’s border color or **Custom** to keep a fixed color. The two theme colors follow theme changes even when Rice Studio is closed. Each supports Compare, Undo, Save and whole-design looks.

## Colors

**Browse → Themes** lists installed Omarchy themes, with the active theme first. Confirm a selection to switch the whole theme and wallpaper. **Browse → Palettes** (Ctrl+P) recolors the current theme and keeps its wallpaper. Switching from Omarchy's own menu also updates the bar, workspace strip, window borders and editor. The editor can stay closed.

Edit Surface, Text, Accent, Muted text, Border and Alert with the picker or a six-digit hex value. The swatches in the terminal preview and variation cards match these six inputs in order. Pin an input to keep it across palette presets and variations. Auto uses the surface to choose light or dark. A manual override retains the original six inputs. Unchanged colors keep their native roles. Generated text and accent colors target 4.5 to 1 contrast, and separators target 3 to 1.

**Live desktop** previews draft palettes through Omarchy when enabled. The color dialog waits 1.5 seconds after the last change, and the in-app specimen updates immediately. Turning Live desktop off restores the saved palette and keeps your draft in the editor. A theme refresh can restart some tools or invoke existing theme hooks. Use **Desktop status** to see file writes, reload results and refresh errors. **Save theme** commits the current palette under its existing name. A stock theme gets a personal overlay, and a personal theme keeps its own folder. The old Rice Studio theme is still available.

**Revert** restores the last save. **Reset to original** removes Rice Studio's edits for the current theme and restores its original files. The editor retains an unsaved palette separately when you switch themes. If interrupted during a preview, reopen the editor to recover the saved theme. Conflicting external edits are reported instead of silently overwritten.

**Apps** shows refresh errors and exceptions. Omarchy handles terminal profiles, GTK appearance, Qt, and supported editors. When a bundled configuration would override edited colors, Rice Studio uses Omarchy's own templates. A theme-set hook selects the generated VS Code palette for edited themes with bundled descriptors, respecting Omarchy's editor opt-outs. Some apps have independent settings or need a restart.


| Key | Action |
|---|---|
| Ctrl+J | Component variations |
| C | Toggle comparison |
| Ctrl+P | Color scheme picker |
| Ctrl+G / Ctrl+L | Gallery / saved looks |
| Space | Cycle sample workspace or replay motion |
| Ctrl+Up / Down | Previous / next page |
| Ctrl+Z / Ctrl+Shift+Z | Undo / redo |
| Ctrl+S | Save |
| Ctrl+Q / F1 | Close / shortcuts |

## Workshop

Open **Workshop** and choose a card with the mouse or **Ctrl+1** through **Ctrl+5**. **Esc** returns to the five previews, **Ctrl+B** opens a creative brief and **Ctrl+G** expands Recent. Workshop reads the current Rice Studio draft. Name a creation in the save dialog before processing starts. A temporary card shows its progress in Recent. Select an existing card and choose **Rename** to change its gallery name. **Apply** changes the desktop.

- **Wallpapers** shows the active theme’s bundled and personal wallpapers. Select one to preview it, then choose **Apply** to switch. The collection refreshes when the theme changes. Imports and agent results stay in **Unapplied drafts** until **Apply** publishes a copy in the theme chooser. Moving bars mark a startup intro or looping video. The trash button removes the selected theme copy with an **Undo delete** option. Deleting the active wallpaper switches to another available image. The last wallpaper is protected. The Rice Studio theme-set hook removes excluded originals from Omarchy’s rebuilt wallpaper list after each switch, including when Rice Studio is closed. **Edited** marks these themes. **Restore originals** merges missing originals back without changing your current selection, custom wallpapers or other settings. Workshop also imports images and videos and maps an image’s brightness to the draft palette. **Recolor to palette** adds a copy to the active theme’s wallpaper switcher and Workshop. If the source has a matching Omarchy startup intro, Rice Studio recolors the original frames with the same palette and pairs the clip with the new image. **Preview intro** plays it once. In **Compare**, **Play both** starts the two previews together. A wallpaper without an intro stays still. **Apply** switches the desktop. The original files and intro preference remain unchanged. Use the play control to review a looping video or **Use still** to apply its first frame.
- **Screensaver** and **About** let you edit the preview directly. Click the artwork to type or paste, then press **Ctrl+S** to save. They accept plain text or a PNG or SVG converted to Braille, blocks or ASCII. Open **Image to text** to choose the conversion dimensions, threshold and inversion before selecting the image. **Use for both** saves separate versions for the 80 × 26 and 54 × 26 grids. Check both previews before applying each one. Native animation stays in Omarchy.
- **Fonts** compares installed monospace families side by side. Use the shared sample size slider, then save the candidate before applying it. Agents can suggest other fonts and explain installation. Rice Studio never installs packages.
- **Matching set** combines existing drafts or accepts one coordinated result. Save a manual collection, then select which members to apply. All four are selected initially.

Use the trash button on a creation to remove it from Recent and the gallery. Deleting a recolor also removes its matching wallpaper and intro from the theme chooser. Undo restores both. A shared creation disappears from all its cards. **Undo delete** recovers the last deletion during this session. Workshop retains the files on disk to keep applied wallpapers and backups usable. Saved component variations have a delete button under **More…**, and saved looks have one under **Saved looks**. Deleting these presets leaves your current settings intact.

**Visual reference** suggests a direction from the shared desktop and wallpaper, or you can choose a style and see its keywords. Workshop uses local color and brightness measurements plus recognizable words in the wallpaper filename. It includes a small preview and a text map of light and shadow when you share a wallpaper. Your written direction takes priority. **Make** asks for one draft and a single check, with one repair if needed. The agent controls its own runtime. **Explore ideas** asks for two directions before creation. **Make with agent** uses the default returned by `omarchy default agent`. The button shows its name when available. Review the compact context previews. **Properties** lets you expand a category to see the exact values. Only the checkboxes control sharing. Uncheck any categories you want to omit and choose a source before launching. A wallpaper is copied into the project when included. The selected agent may use an external provider and runs with its own permissions. Rice Studio needs no AI subscription or API key. Without a compatible agent, **Copy brief** copies instructions pointing to local files for another coding agent on this computer.

Workshop uses Python 3.11+ and Pillow (`python-pillow` on Arch). Image conversion uses Omarchy’s `omarchy transcode ascii` and ImageMagick. Install `ffmpeg` for video validation and still extraction. Recoloring a startup intro requires FFmpeg with libx264. If encoding fails, Workshop reports the error and leaves the theme unchanged. In-app playback additionally uses `qt6-multimedia` and a compatible codec. When playback is unavailable, review the still. More complex animation and image generation depend on the chosen agent and its tools.

The build copies the seven [skills](skills) to `build/skills`. Installation places them in `share/ricestudio/skills` under the installation prefix. The prompt supplies their paths directly. Projects, gallery copies and backups live in `$XDG_DATA_HOME/ricestudio/workshop`, normally `~/.local/share/ricestudio/workshop`. Each agent project has a private directory with `brief.json` and `context.json`. Write asset files there, then atomically rename the completed manifest to `result.json`. For example, a two-member result can contain `{"about":"mark.txt","screensaver":"saver.txt"}`. The other supported keys are `wallpaper` for a media filename and `font` for an installed family. Use flat relative filenames without links. Media is limited to 256 MiB and stills to 40 megapixels. Workshop watches pending requests and scans again when reopened.

**Restore** undoes the most recent Workshop application. It backs up branding and terminal/fontconfig files affected by Omarchy’s font command, plus the previous wallpaper when applicable. If affected configuration has since changed, Restore stops to protect newer edits. Earlier backups remain under `workshop/backups`. Applying a set attempts rollback if a command fails and reports any incomplete recovery.

## Upgrade

Close the running editor. On Omarchy with Python 3.11 or newer, run `bin/test` to build and test, then `cmake --install build --prefix ~/.local`. Run `python3 tests/theme_transactions.py` for the optional isolated integration test against the installed Omarchy templates.

A personal install backs up the existing widget under `~/.local/state/omarchy/ricestudio-backups`. The one-time migration backs up shell, Hyprland and profile files in `~/.config/ricestudio/backups/pre-0.6`. It removes the previous fixed color overrides while retaining bar size, opacity, layout and motion. It also extends the recognized After Hours motion block to all themes. If the widget or loader is missing, run the setup command above.

Saved geometry and motion remain in `~/.config/ricestudio`. The theme records in its `themes` subfolder include original personal files for Reset. Preserve these when moving your settings. The application runs no background service.
