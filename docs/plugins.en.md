# Writing plugins

A MyPlayerGO plugin is a zip that holds data only:

- **Shaders**: mpv user shaders (`.glsl`, `.hook`), each with a switch in the player under Enhance › Plugins.
- **HDR presets**: a set of HDR mapping settings, listed in the player's picture and HDR panel.
- **Themes**: the app's accent and background colours, listed in Settings › Appearance › Colour theme.

A plugin can't bring programs or scripts and can't use the network. It may hold all three kinds and needs at least one. Requires MyPlayerGO 0.2.2 or later.

## Start from a sample

[`plugins/samples`](plugins/samples) has three plugins to change, all under the MIT licence:

| Folder | What it is |
| --- | --- |
| [`film-grain`](plugins/samples/film-grain) | A shader: film grain, with its strength and size at the top of the file |
| [`dark-room`](plugins/samples/dark-room) | An HDR preset for watching in the dark |
| [`moss`](plugins/samples/moss) | A green theme, light and dark |

1. Copy a folder and give `id` in `plugin.json` a name of your own.
2. Change it and pack it as a zip (see [Packing](#packing)).
3. Pick the zip in Settings › Extensions › Install From File, and confirm.
4. After a change, pack and install again: the same `id` replaces the old version and keeps the switches. This works while a film plays, and shows at once.

## The folder

```
my-plugin/
  plugin.json          required
  shaders/grain.glsl   the shaders plugin.json names
  LICENSE              optional
  README.md            optional
```

`plugin.json` is at the root of the zip, or in its only folder.

## plugin.json

```json
{
  "schema": 1,
  "id": "yourname.my-plugin",
  "version": "1.0",
  "name": {"zh-CN": "我的插件", "en-US": "My plugin"},
  "author": "Your name",
  "license": "MIT",
  "shaders": [
    {"id": "grain", "name": "Film grain", "files": ["shaders/grain.glsl"], "for": "all"}
  ]
}
```

| Field | Type | Required | |
| --- | --- | --- | --- |
| `schema` | number | yes | Always `1` |
| `id` | string | yes | `author.name` in lowercase letters, digits and `-`, 64 characters at most. Don't change it once published |
| `version` | string | yes | Letters, digits and `.` `+` `-`, 32 characters at most |
| `name` | text | yes | 40 characters at most |
| `description` | text | | 300 characters at most |
| `author` | string | | 40 characters at most |
| `license` | string | | 40 characters at most, such as `MIT` |
| `homepage` | string | | An `https://` address |
| `minApp` | string | | The MyPlayerGO version it needs, such as `0.2.2` |
| `shaders` | list | | See [Shaders](#shaders) |
| `hdrPresets` | list | | See [HDR presets](#hdr-presets) |
| `themes` | list | | See [Themes](#themes) |

A “text” is a string, or strings by language: `{"zh-CN": "…", "zh-TW": "…", "en-US": "…"}`. Without the app's language, the other Chinese is used, then English, then any.

Every shader, preset and theme has an `id` of its own (lowercase letters, digits and `-`, once per list) and a `name` (text, 40 characters at most). A list has 32 entries at most. Unknown fields are ignored.

### Shaders

| Field | Type | Default | |
| --- | --- | --- | --- |
| `description` | text | | Shown under the switch: say what it does |
| `files` | list | required | The shader files, loaded in this order, 16 at most. Paths start at the folder of `plugin.json`, use `/` and are case-sensitive |
| `for` | string | `all` | The films it is used with: `all`, `sdr`, or `hdr` (HDR10, HLG, Dolby Vision) |

- Files are UTF-8 text in the format of mpv's [`--glsl-shaders`](https://mpv.io/manual/master/#options-glsl-shader), with at least one `//!HOOK`.
- The player uses `gpu-next` (libplacebo), on Direct3D 11 on Windows and Vulkan on macOS and Linux.
- The order is Anime4K, the plugins' shaders, MyPlayerGO's own shaders.
- A new shader is off until the user turns it on in the player. Pictures are shown without any.

**When one fails.** A shader that doesn't compile is switched off by itself, the player names the shader and its plugin, and the film plays on. It stays off until the user turns it on again, after an update too. To see the compiler's message, try it in mpv: `mpv --vo=gpu-next --glsl-shaders=grain.glsl film.mkv`.

### HDR presets

| Field | Type | Default | |
| --- | --- | --- | --- |
| `curve` | string | required | The tone mapping curve: `bt.2390`, `bt.2446a`, `spline`, `st2094-40`, `st2094-10`, `hable`, `mobius`, `reinhard`, `clip` |
| `contrastRecovery` | number | `0` | Recovers detail in highlights, 0 to 1 |
| `targetPeak` | integer | `0` | The display's peak in nits, 100 to 10000; `0` is the display's own. For HDR output only |
| `computePeak` | boolean | `true` | Measures the film's peak scene by scene |
| `gamut` | string | `perceptual` | Gamut mapping: `perceptual`, `relative`, `clip` |

### Themes

Give `light`, `dark` or both. Each may have the colours below as `#rrggbb`; MyPlayerGO's own stand in for those left out.

| Field | Where |
| --- | --- |
| `accent` | Buttons, selections, progress bars and the player |
| `window` | The window and the sidebar |
| `canvas` | Pages |
| `raised` | Cards and dialogs |
| `sunken` | Recessed areas and fields |

Text colours can't be changed, so text has to stay readable on every background: a contrast of at least 7 with the main text and 4.5 with the secondary text. Otherwise the plugin isn't installed, and the message says what was measured.

| | Main text | Secondary text |
| --- | --- | --- |
| Light | `#16181d` | `#555b67` |
| Dark | `#eeeff2` | `#a3a8b3` |

An accent the user picks goes over the theme's.

## Limits

| | |
| --- | --- |
| The zip | 16 MB |
| Unpacked | 32 MB, 200 files, 4 MB for one file |
| File types | `plugin.json`, `.glsl`, `.hook`, `.md`, `.txt`, `.png`, `.jpg`, `.webp`, `LICENSE` |
| File names | No `\ : * ? " < > \|`, names that start with `.`, `..`, links or names Windows reserves (such as `con`, `nul`), and no two names that differ only in case |

If anything doesn't fit, nothing is installed, and the message names the file or field.

## Packing

Run this in the plugin's folder:

Windows (PowerShell):

```powershell
Compress-Archive -Path * -DestinationPath ..\my-plugin.zip -Force
```

macOS:

```sh
rm -f ../my-plugin.zip; zip -rX ../my-plugin.zip . -x '.*' '*/.*'
```

Linux:

```sh
rm -f ../my-plugin.zip; zip -r ../my-plugin.zip . -x '.*' '*/.*'
```

Compress in the macOS Finder adds `__MACOSX` and `.DS_Store`, and such a zip can't be installed: use the command above.
