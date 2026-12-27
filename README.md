# Glassy

A frosted glass look for all of Windows 11 - wallpaper, taskbar, Start, notifications, File Explorer, Settings, windows, Terminal and desktop widgets. One installer, dark and light, and one command to undo everything.

[Deutsche Anleitung](README.de.md)

![Glassy Dark](docs/preview-dark.jpg)
![Glassy Light](docs/preview-light.jpg)

*Both images are rendered previews of the wallpaper, widgets and Terminal colours, not screenshots.*

## What you get

| Area | How |
| --- | --- |
| Wallpaper, accent colour, dark/light | A regular Windows theme in Settings > Personalization > Themes |
| Taskbar | Floating glass bar that slides away and comes back when the mouse touches the bottom edge |
| Start, search, notifications, quick settings | Glass panels |
| File Explorer, Settings, Task Manager, Calculator, Store, ... | Translucent background |
| Classic windows, dialogs, context menus | Acrylic background |
| Windows Terminal | Acrylic and matching colour schemes |
| Desktop | Clock, system and media widgets on real frosted glass |

## Requirements

- Windows 11 22H2 (build 22621) or later. The glass themes look best on 25H2 and later.
- winget, which is part of Windows 11, to install Rainmeter

The installer adds these free programs if they are missing:

- [Rainmeter](https://www.rainmeter.net) 5 for the widgets
- [Windhawk](https://windhawk.net) 2.0 for the system areas. **Version 2.0 is still a beta**; Glassy needs it because it is the first version with a command line. The download is pinned to one version and checked against its SHA-256.

If you already use Windhawk 1.x, update it to 2.0 first. Your mods and settings are kept.

## Install

1. Download the repository as a ZIP and extract it.
2. Double-click `Install.cmd`.
3. Confirm the administrator prompts (Rainmeter setup and Windhawk).

Options, from a terminal in the folder:

```
.\Install.cmd -Mode Light
.\Install.cmd -Skip Widgets,Windhawk
```

`-Skip` accepts `Theme`, `AutoHide`, `Terminal`, `Widgets` and `Windhawk`. Run the installer again at any time to switch between dark and light.

## Uninstall

Double-click `Uninstall.cmd`. It restores the theme, wallpaper, taskbar behaviour and Windhawk mod settings you had before the first installation. Rainmeter and Windhawk stay installed; remove them under Settings > Apps if you do not need them.

## Make it yours

- **Widgets:** edit `Documents\Rainmeter\Skins\Glassy\@Resources\Variables.inc` (size, clock and date format, drive). Your changes survive updates.
- **Taskbar and other areas:** open Windhawk and change the theme of a mod. For a look closer to the macOS dock, try the taskbar theme "OS26 Liquid Glass (Clear MacDock)".
- **Own wallpaper:** put a blurred 960 x 540 copy of it into `@Resources\Backdrops`, so the widgets match.
- **Render the wallpaper yourself:** `wallpaper/render.c` is the complete source, for any resolution or colours.

## Good to know

- **Games with anti-cheat:** Windhawk works by loading code into running programs. Some anti-cheat systems object to that. Exclude the game in Windhawk's settings or close Windhawk before playing.
- **Not everything can be glass:** programs that draw their own interface (Chrome, Discord, Office, ...) keep their solid background.
- **Black or missing text in a classic window** (Control Panel, Registry Editor, ...): it was already open when the effect was switched on. Close it and open it again. The installer does this for Control Panel pages.
- **Still hard to read or odd looking?** Disable the mod "Translucent Windows" in Windhawk first; it has the widest reach.
- **After big Windows updates** a mod may need an update before its area looks right again.

## Tests

```
powershell -ExecutionPolicy Bypass -File tests\run.ps1
```

## Credits

Glassy only configures the following projects, it does not contain their code: [Windhawk](https://github.com/ramensoftware/windhawk) and the styler mods by [m417z](https://github.com/m417z), [Translucent Windows](https://windhawk.net/mods/translucent-windows) by [Undisputed00x](https://github.com/Undisputed00x), the WindowGlass theme by [Nathaniel4JC](https://github.com/Nathaniel4JC), and [Rainmeter](https://github.com/rainmeter/rainmeter).

Wallpaper, widgets, colours and scripts: [MIT](LICENSE).
