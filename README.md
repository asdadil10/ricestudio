# Rice Studio 0.6 · Private beta

A local editor for Hyprland and Omarchy. The sidebar contains Workspaces, Top Bar, Widgets, Windows, Effects, Motion, Colors and Workshop. Desktop Sign has been retired. The [initial UX audit](docs/design-guide.html) describes the earlier v0.2 build.

## Install on Omarchy

Use a disposable Omarchy profile for this beta. You need the Quickshell bar, JSON shell layout, theme hooks and Lua-based Hyprland configuration. **Preview on Desktop starts off each time you open Rice Studio.** Enabling it writes the current draft to your desktop before you apply it. A crash can leave those changes in place. Back up your desktop configuration first.

### Compatibility for private testing

| Component | Local evidence | Limits |
|---|---|---|
| Omarchy 4.6.1-1 | Stock theme templates, JSON bar layout, personal install and setup | Full shell restart on a second machine remains unverified |
| Hyprland 0.57.2-12.1 | Nested compositor with Lua, four-sided gaps and fractional rounding power | Classic hyprland.conf and other compositor versions are unverified |
| Qt 6.12.1 | Offscreen Qt Quick, 125% scaling, English and Danish | Build minimum 6.8. Other minor versions and multiple displays need testing |
| Python 3.14 | Setup and theme helpers | Requires 3.11 or later |
| Personal prefix | Standard HOME, ~/.config and ~/.local | Alternate config roots and system-wide integration are outside this test |

If your desktop differs, keep the test in a disposable profile. Skip setup, Preview on Desktop and Apply all. The helper rejects missing or ambiguous Lua loaders, unsupported shell layouts, conflicting assets and linked targets. It cannot detect every incompatible version. Installing the files alone does not activate integration.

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

Close any running copy of Rice Studio. This installs the app, launcher and bundled resources. It leaves your desktop configuration, plugins and hooks alone. Run it without sudo.

```sh
cmake --install build --prefix "$HOME/.local"
```

### 3. Connect the desktop

To opt into desktop integration, run the setup helper. It installs two theme hooks and records the integration in `~/.config/ricestudio/integration.json`. It backs up changed files under `~/.config/ricestudio/backups/setup-*`, installs the workspace widget, replaces the stock workspace entry or adds one on the left, and adds a loader to `~/.config/hypr/hyprland.lua`. For a custom Omarchy location, set `OMARCHY_PATH` to the installation root first.

```sh
python3 ~/.local/share/ricestudio/setup_desktop.py
```

Sign out and back in. Open **Rice Studio** from the launcher or run `~/.local/bin/ricestudio`. Select a preset to preview it in the editor. Turn **Preview on Desktop** on to try the draft on your desktop, then off to restore the saved settings while keeping your draft. **Apply all** applies your draft to the desktop even with Live off.

If a file written by the current preview changes externally, Rice Studio pauses updates. **Cancel** keeps your draft and leaves the switch on if it was enabled. Continue editing locally, then choose **Review changes**. **Back up and restore all** copies modified files into a private folder under `~/.config/ricestudio/external-*`, restores the files as they were before preview and discards edits across all tabs. **Desktop status** shows the backup location.

After an interrupted desktop preview, reopen Rice Studio. It checks the files against the original, previous and intended contents recorded in `~/.config/ricestudio/desktop-preview.json`. If it recognizes every file, it restores the originals and opens the last journaled draft in the editor with Preview off. Unexpected contents pause recovery for review. Edits made after the last preview write may be lost. Color previews have separate theme recovery.

If Apply finished saving but the Hyprland reload failed or was interrupted, the saved settings stay in place. Use **Retry reload** in **Desktop status**. A successful reload request does not verify the running desktop settings.

## Experiment without losing your choices

1. Pin settings you want to keep. You can still change a pinned setting directly.
2. Open **Variations** on a design page. Choose the aspects and range in **Variation settings**. Use the arrow keys or click a thumbnail to preview it. **Regenerate** creates another set. Each component remembers its own choices.
3. Hold **Compare** or press C to see the draft. **Keep** adds the variation to the draft as one undo step.
4. Use **All presets** (Ctrl+G) to browse saved and built-in designs. Hover or use the arrow keys to preview, press Enter to choose, and Escape to go back. **Save preset** stores a reusable design for the current component. **Saved looks** stores whole designs.
5. Click the unsaved change count to review individual settings across tabs. **Reset tab** at the lower left restores the current tab’s saved settings. **Discard all** restores saved settings across every tab. Both actions support Ctrl+Z while the editor stays open. **Apply all** (Ctrl+S) commits the draft across tabs. The closing dialog covers all tabs.
6. If Hyprland fails to reload, **Retry reload** asks it to read the files again. It leaves the files untouched. If other edits are pending, use **Desktop status** to retry the reload separately.

**Windows** reads inner gaps, outer gaps, border width, rounding and rounding power from the running Hyprland session on startup and after configuration reloads. Inherited fields follow changes to your own configuration once Hyprland loads them. Rice Studio saves overrides individually. For example, changing only rounding leaves your gaps and border alone. Choosing an outer gap of 7 when the inherited value is 19 keeps 7 as an explicit override. Each geometry control shows **System** or **Custom**. Click **Custom** to return just that control to **System**. Preview or apply the change to read the current inherited value from Hyprland. **Reset tab** and **Discard all** restore your last saved settings, including saved overrides.

The editor reports differences between requested and effective values. Expand **Sides** on either gap to edit Top, Right, Bottom and Left separately. **Mixed** means the sides differ. Moving the main slider sets all four sides to the same value. A side edit makes the entire gap Custom. Choose System to release all four together. Rounding power controls the corner curve independently of the radius. If an option cannot be read, its control retains the previous value or a fallback. Untouched fields remain omitted from new overrides. Earlier profiles retain existing assignments found in the managed Lua file.

Workspace variations coordinate labels, shapes, spacing and indicators. Windows pairs inner and outer gaps with border and corner treatments. Motion coordinates timing, distance and zoom. Use **Replay samples** to compare animations. In Colors, **Preserve color** keeps the current hues while varying lightness. Turn it off to explore coordinated tints.

## Top Bar and Widgets

**Top Bar** controls placement, thickness, background and font scaling. Choose **Clear**, **Glass blur** with up to 60% tint, or **Solid** with adjustable opacity. Omarchy uses Hyprland’s shared blur settings. Bar variations preserve placement and widget layout. Left and right bars appear horizontally in the preview, with the side labeled and the actual bar width shown as thickness.

Click a zone in the bar preview to open **Widgets**. Drag a card or list row to reorder it within its zone. On touchscreens, press and hold first. Press Escape to cancel or use Undo after dropping. Use the inspector to reorder, move, hide or restore it, or edit the clock format. Tray and Hidden have their own tabs.

Bar changes are staged alongside other desktop settings. Omarchy reads bar edits directly. Crossing the native 35% glass limit adds or removes a Hyprland blur rule for the translucent bar and reloads Hyprland’s configuration. Rice Studio uses `hyprctl reload config-only` for window, effects, motion and glass edits to preserve live monitor scaling and placement. Use **Apply all** to retain the hidden widget list for later sessions.

## Effects

Choose **Blur**, **Shadow** or **Glow**. **System** inherits the desktop configuration. **On** applies the displayed options, and **Off** disables that effect. Editing an option turns its effect on. Use **Preview on Desktop** to see the compositor’s rendering on your windows, including animated blur styles. The specimen approximates the effects on a translucent sample window.

Blur controls the compositor’s shared blur, including glass surfaces. Shadow controls the outer shade and its offset. Glow colors the inside edges of windows. Its color defaults to **System accent**. Choose **Border** to follow the theme’s border color or **Custom** to keep a fixed color. The two theme colors follow theme changes even when Rice Studio is closed. Each supports Compare, Undo, Apply all and whole-design looks.

## Colors

**Themes** lists installed Omarchy themes, with the active theme first. Confirm a selection to switch the whole theme and wallpaper. **Themes → Palettes** (Ctrl+P) recolors the current theme and keeps its wallpaper. Switching from Omarchy's own menu also updates the bar, workspace strip, window borders and editor. The editor can stay closed.

Edit Surface, Text, Accent, Muted text, Border and Alert with the picker or a six-digit hex value. The swatches in the terminal preview and variation cards match these six inputs in order. Pin an input to keep it across palette presets and variations. Auto uses the surface to choose light or dark. A manual override retains the original six inputs. Unchanged colors keep their native roles. Generated text and accent colors target 4.5 to 1 contrast, and separators target 3 to 1.

**Preview on Desktop** previews draft palettes through Omarchy when enabled. The color dialog waits 1.5 seconds after the last change, and the in-app specimen updates immediately. Turning Preview on Desktop off restores the saved palette and keeps your draft in the editor. A theme refresh can restart some tools or invoke existing theme hooks. Use **Desktop status** to see file writes, reload results and refresh errors. **Apply all** commits the current palette under its existing name. A stock theme gets a personal overlay, and a personal theme keeps its own folder. The old Rice Studio theme is still available.

**Reset tab** on Colors restores just the saved palette. **Reset to original** removes Rice Studio's edits for the current theme and restores its original files. The editor retains an unsaved palette separately when you switch themes. If interrupted during a preview, reopen the editor to recover the saved theme. Conflicting external edits are reported instead of silently overwritten.

**Apps** shows refresh errors and exceptions. Omarchy handles terminal profiles, GTK appearance, Qt, and supported editors. When a bundled configuration would override edited colors, Rice Studio uses Omarchy's own templates. A theme-set hook selects the generated VS Code palette for edited themes with bundled descriptors, respecting Omarchy's editor opt-outs. Some apps have independent settings or need a restart.


| Key | Action |
|---|---|
| Ctrl+J | Component variations |
| C | Toggle comparison |
| Ctrl+P | Color scheme picker |
| Ctrl+G / Ctrl+L | All presets / saved looks |
| Space | Cycle sample workspace or replay motion |
| Ctrl+Up / Down | Previous / next page |
| Ctrl+Z / Ctrl+Shift+Z | Undo / redo |
| Ctrl+S | Apply all tabs |
| Ctrl+Q / F1 | Close / shortcuts |

## Workshop

**Workshop** opens Wallpapers on first use and remembers your last tool. Use the tabs or **Ctrl+1** through **Ctrl+5** to switch tools. **Ctrl+B** opens a creative brief. **Ctrl+G** expands or collapses the library and **Esc** collapses it. The **+N** card reveals another row and **Show less** scrolls back to your previous position. Scrolling and interface transitions follow Hyprland’s active animation curves and speeds. If animations are disabled or a curve is unavailable, the corresponding change is immediate. Hover over a card to preview it temporarily. Click to select it for **Apply**. Workshop reads the current Rice Studio draft. Name a creation in the save dialog before processing starts. A temporary card shows its progress in the library. Select an existing card and choose **Actions → Rename** to change its gallery name. **Apply** changes the desktop.

- **Wallpapers** shows the active theme’s bundled and personal wallpapers. Select one to preview it, then choose **Apply** to switch. The collection refreshes when the theme changes. Imports and agent results stay in the **Drafts** filter until **Apply** publishes a copy in the theme chooser. Moving bars mark a startup intro or looping video. Hover over the card to play it immediately in the main preview, muted. The trash button removes the selected theme copy with an **Undo delete** option. Deleting the active wallpaper switches to another available image. The last wallpaper is protected. The Rice Studio theme-set hook removes excluded originals from Omarchy’s rebuilt wallpaper list after each switch, including when Rice Studio is closed. **Edited** marks these themes. **Restore originals** merges missing originals back without changing your current selection, custom wallpapers or other settings. Workshop also imports images and videos and maps an image’s brightness to the draft palette. **Recolor to palette** adds a copy to the active theme’s wallpaper switcher and Workshop. If the source has a matching Omarchy startup intro, Rice Studio recolors the original frames with the same palette and pairs the clip with the new image. **Preview intro** plays it once. In **Compare**, **Play both** starts the two previews together. A wallpaper without an intro stays still. **Apply** switches the desktop. The original files and intro preference remain unchanged. **Recolor to palette** also processes video wallpapers frame by frame and saves an MP4. Choose **Still image**, **Play once** or **Loop continuously** before applying. Changing the mode publishes a separate copy. Play once uses Omarchy’s startup intro setting and settles on the paired image or the video’s first frame. Select the original animation again to change modes after applying a still.
- **Screensaver** and **About** let you edit the preview directly. Click the artwork to type or paste, then press **Ctrl+S** to save. They accept plain text or a PNG or SVG converted to Braille, blocks or ASCII. Open **Image to text** to choose the conversion dimensions, threshold and inversion before selecting the image. **Use for both** saves separate versions for the 80 × 26 and 54 × 26 grids. Check both previews before applying each one. Native animation stays in Omarchy.
- **Fonts** compares installed monospace families side by side. Use the shared sample size slider, then save the candidate before applying it. Agents can suggest other fonts and explain installation. Rice Studio never installs packages.
- **Matching set** combines existing drafts or accepts one coordinated result. Save a manual collection, then select which members to apply. All four are selected initially.

Use the trash button on a creation to remove it from the library. Deleting a recolor also removes its matching wallpaper and intro from the theme chooser. Undo restores both. A shared creation disappears from all its cards. **Undo delete** recovers the last deletion during this session. Workshop retains the files on disk to keep applied wallpapers and backups usable. Saved component presets have a delete button under **All presets**, and saved looks have one under **Saved looks**. Deleting these presets leaves your current settings intact.

**Visual reference** suggests a direction from the shared desktop and wallpaper, or you can choose a style and see its keywords. Workshop uses local color and brightness measurements plus recognizable words in the wallpaper filename. It includes a small preview and a text map of light and shadow when you share a wallpaper. Your written direction takes priority. **Make** asks for one draft and a single check, with one repair if needed. The agent controls its own runtime. **Explore ideas** asks for two directions before creation. **Make with agent** uses the default returned by `omarchy default agent`. The button shows its name when available. Review the compact context previews. **Properties** lets you expand a category to see the exact values. Only the checkboxes control sharing. Uncheck any categories you want to omit and choose a source before launching. A wallpaper is copied into the project when included. The selected agent may use an external provider and runs with its own permissions. Rice Studio needs no AI subscription or API key. Without a compatible agent, **Copy brief** copies instructions pointing to local files for another coding agent on this computer.

Workshop uses Python 3.11+ and Pillow (`python-pillow` on Arch). Image conversion uses Omarchy’s `omarchy transcode ascii` and ImageMagick. Install `ffmpeg` for video validation and still extraction. Recoloring videos and startup intros requires FFmpeg with libx264. If encoding fails, Workshop reports the error and leaves the theme unchanged. In-app playback additionally uses `qt6-multimedia` and a compatible codec. When playback is unavailable, review the still. More complex animation and image generation depend on the chosen agent and its tools.

The build copies the seven [skills](skills) to `build/skills`. Installation places them in `share/ricestudio/skills` under the installation prefix. The prompt supplies their paths directly. Projects, gallery copies and backups live in `$XDG_DATA_HOME/ricestudio/workshop`, normally `~/.local/share/ricestudio/workshop`. Each agent project has a private directory with `brief.json` and `context.json`. Write asset files there, then atomically rename the completed manifest to `result.json`. For example, a two-member result can contain `{"about":"mark.txt","screensaver":"saver.txt"}`. The other supported keys are `wallpaper` for a media filename and `font` for an installed family. Use flat relative filenames without links. Media is limited to 256 MiB and stills to 40 megapixels. Workshop watches pending requests and scans again when reopened.

**Actions → Restore last backup** undoes the most recent Workshop application. It backs up branding and terminal/fontconfig files affected by Omarchy’s font command, plus the previous wallpaper when applicable. If affected configuration has since changed, Restore stops to protect newer edits. Earlier backups remain under `workshop/backups`. Applying a set attempts rollback if a command fails and reports any incomplete recovery.

## Upgrade

Close the running editor. On Omarchy with Python 3.11 or newer, run `bin/test` to build and test, then `cmake --install build --prefix ~/.local`. Run `python3 tests/theme_transactions.py` for the optional isolated integration test against the installed Omarchy templates.

Rerun the setup command to update recorded hooks and widgets. If a file differs from the recorded version, inspect it before proceeding. Keep your own backup. Installation no longer runs the historical color migration. Older profiles may contain overrides for every gap, border and radius even if you only edited one field. Existing assignments remain Custom. Release unwanted overrides individually with **Custom**, then **Apply all**. Check the inherited values before making other changes.

## Disconnect or recover from a terminal

Close the editor. If Hyprland cannot start, switch to a TTY, sign in and disconnect the recognized loader first.

```sh
python3 ~/.local/share/ricestudio/setup_desktop.py --disable-loader
```

This leaves the generated Lua and recovery journals available for review. Restart the session, reopen the editor and resolve pending recovery. To disconnect the integration created by this setup helper, close the app and run

```sh
python3 ~/.local/share/ricestudio/setup_desktop.py --remove
```

Sign out and back in. Removal restores recorded files, keeps modified hooks and widget files, and retains profiles and backups. It leaves the application installed. Integration from older versions without a setup record needs manual review. Compare the original setup backup with your current shell layout, hooks and Lua before removing older entries. If a theme conflict blocks recovery, preserve a copy of the edited file and the journal. Review the reported path against the original and intended versions before retrying. Never delete recovery files to bypass a conflict.

Saved geometry and motion remain in `~/.config/ricestudio`. The theme records in its `themes` subfolder include original personal files for Reset. Preserve these when moving your settings. The application runs no background service.
