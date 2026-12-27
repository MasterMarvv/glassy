# Changelog

Problems and ideas are collected as [issues](https://github.com/MasterMarvv/glassy/issues). Every entry here belongs to the release that solves it.

## 1.1.0

New
- A Glassy app in the start menu. It looks for new versions on GitHub and installs them, switches between dark and light, and removes Glassy.
- "Report a problem" in the app opens a form on GitHub with the version and the last error message filled in.
- The installer remembers the parts you left out with `-Skip`.
- `-ModeOnly` switches between dark and light without touching anything else.

Fixed
- Hidden tray icons: the highlight of an icon in the corner no longer sticks out of the rounded panel.
- Removing Glassy works even if there was no theme to go back to.

## 1.0.2

Fixed
- The installer no longer opens Control Panel windows.

Known problem
- Control Panel windows that were open during the installation (such as Programs and Features) can show white text on white. Close and open them once.

## 1.0.1

Fixed
- The installer no longer opens the Settings window. The theme is applied and checked in the background.

## 1.0.0

First version: wallpaper, dark and light theme, taskbar that hides itself, glass for system areas and windows, Terminal colours, desktop widgets.
