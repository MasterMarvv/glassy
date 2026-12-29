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
| Taskbar | Floating glass bar that slides away and comes back when the mouse touches the bottom edge. The areas beside it stay clickable |
| Start, search, notifications, quick settings | Glass panels |
| File Explorer, Settings, Task Manager, Calculator, Store, ... | Translucent background |
| Classic windows, dialogs and context menus of Windows itself | Acrylic background |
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

1. Download `glassy-<version>-setup.exe` from the [latest release](https://github.com/MasterMarvv/glassy/releases/latest) and double-click it.
2. Choose dark or light and click "Install".
3. Confirm the administrator prompts (Rainmeter setup and Windhawk).

The setup is not signed, so Windows may warn about an unknown publisher: "More info", then "Run anyway". If it says that SmartScreen cannot be reached right now, Windows could not look the file up online. Check your connection and start it again, or decide yourself whether to run it. If you prefer to see what runs, download `glassy-<version>.zip` instead, extract it and double-click `Install.cmd`. Both contain the same files.

`glassy-<version>.msi` is the same as a regular Windows package. It installs for the current user, opens the same window, and appears under Settings > Apps, where you can also remove it. For an installation without a window, run this as the user it is for, not as the system account:

```
msiexec /i glassy-<version>.msi /quiet MODE=Dark SKIP=Widgets
```

`MODE` and `SKIP` are optional. Glass effects and Rainmeter still need administrator rights, so Windows asks for them. The MSI is not signed either.

If Windows says it cannot access the setup file, a virus scanner is probably still analysing it, for example ESET LiveGuard, because the file is new and not signed. Wait a few minutes and start it again. If it stays blocked, the log of the scanner shows why. On a managed PC, ask your administrator.

Everything runs in the background. The window shows the progress and reports problems, and `%LOCALAPPDATA%\Glassy\install.log` keeps them, also for an installation without a window.

You do not need the downloaded files afterwards. Everything else is in **Glassy** in the start menu.

Options, from a terminal in the extracted folder. The setup EXE takes the same ones and then installs without its window:

```
.\Install.cmd -Mode Light
.\Install.cmd -Skip Widgets,Windhawk
```

`-Skip` accepts `Theme`, `AutoHide`, `Terminal`, `Widgets` and `Windhawk`. Your choice is remembered; `-Skip None` installs everything again. `-Mode Light -ModeOnly` switches between dark and light and changes nothing else.

## The Glassy app

Open **Glassy** from the start menu to

- **update:** it asks GitHub for the latest release, shows what is new and installs it when you click "Update now". The download is checked against the SHA-256 on GitHub, and your choices are kept.
- **switch** between dark and light,
- **report a problem:** a form on GitHub opens with the version, your Windows build and the last error message filled in. Nothing is sent before you submit it.
- **remove** Glassy.

The app runs only while its window is open. Only then does Glassy contact GitHub (api.github.com). It sends nothing about you or your PC; as with any website, GitHub sees your IP address.

## Uninstall

Click "Remove Glassy" in the app or double-click `Uninstall.cmd`. If you used the MSI, remove Glassy under Settings > Apps instead. This restores the theme, wallpaper, taskbar behaviour and Windhawk mod settings you had before the first installation. Rainmeter and Windhawk stay installed; remove them under Settings > Apps if you do not need them.

## Make it yours

- **Widgets:** edit `Documents\Rainmeter\Skins\Glassy\@Resources\Variables.inc` (size, clock and date format, drive). Your changes survive updates.
- **Taskbar and other areas:** open Windhawk and change the theme of a mod. For a look closer to the macOS dock, try the taskbar theme "OS26 Liquid Glass (Clear MacDock)".
- **Own wallpaper:** put a blurred 960 x 540 copy of it into `@Resources\Backdrops`, so the widgets match.
- **Render the wallpaper yourself:** `wallpaper/render.c` is the complete source, for any resolution or colours.

## Good to know

- **In full screen (F11, videos, games)** the hidden taskbar does not react to the mouse. Windows does that on purpose. The Windows key still brings it up.
- **One small program keeps running:** `GlassyTaskbarEdge.exe` starts with Windows and makes the hidden taskbar come back along the whole bottom edge. It also puts the start menu and its search at the bottom of the screen, beside the taskbar, if the taskbar is set to the left in Windows and leaves enough room. The installer compiles it on your PC from [scripts/taskbar-edge.cs](scripts/taskbar-edge.cs). It has no window and does not use the network.
- **Games with anti-cheat:** Windhawk works by loading code into running programs. Some anti-cheat systems object to that. Exclude the game in Windhawk's settings or close Windhawk before playing.
- **Not everything can be glass:** programs that draw their own interface (Chrome, Discord, Office, ...) keep their solid background.
- **Black or missing text in a classic window** (Control Panel, Registry Editor, ...): it was already open when the effect was switched on. Close it and open it again.
- **Other programs keep their normal look:** "Translucent Windows" reports dark system colours, which made text in installers and fields on web pages unreadable. Glassy therefore only uses it for programs in the Windows folder. To add a program, enter it under "Process Rules" of the mod in Windhawk.
- **Still hard to read or odd looking?** Disable the mod "Translucent Windows" in Windhawk first; it has the widest reach.
- **After big Windows updates** a mod may need an update before its area looks right again.

## Problems and releases

Every problem is an [issue](https://github.com/MasterMarvv/glassy/issues). Its milestone names the release that solves it, and the [changelog](CHANGELOG.md) lists what each release changes.

To publish a release, set the version in `glassy.json`, describe it in `CHANGELOG.md` and push the tag `v<version>`. The workflow runs the tests and creates a draft with the ZIP, the setup EXE and the MSI; the app finds it once you publish the draft.

## Tests

```
powershell -ExecutionPolicy Bypass -File tests\run.ps1
```

`setup\build.ps1` builds the ZIP, the setup EXE and the MSI from the last commit. The MSI needs the .NET SDK and downloads the [WiX Toolset](https://wixtoolset.org). `tests\setup.ps1` and `tests\msi.ps1` run the finished files; they change the installation of the current user.

## Credits

Glassy only configures the following projects, it does not contain their code: [Windhawk](https://github.com/ramensoftware/windhawk) and the styler mods by [m417z](https://github.com/m417z), [Translucent Windows](https://windhawk.net/mods/translucent-windows) by [Undisputed00x](https://github.com/Undisputed00x), the WindowGlass theme by [Nathaniel4JC](https://github.com/Nathaniel4JC), and [Rainmeter](https://github.com/rainmeter/rainmeter).

Wallpaper, widgets, colours and scripts: [MIT](LICENSE).
