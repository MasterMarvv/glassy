# Changelog

Problems and ideas are collected as [issues](https://github.com/MasterMarvv/glassy/issues). Every entry here belongs to the release that solves it.

## 1.2.3

Changed
- The content area of the Settings window is glass too, like its edge and its sidebar. (#32)

## 1.2.2

Fixed
- No PowerShell window opens during installation, update and removal any more. The part with administrator rights runs in the background too, and Windhawk does not show its task window meanwhile. Windows still asks for permission. The Glassy window shows the progress and any problems, and `%LOCALAPPDATA%\Glassy\install.log` keeps them. (#31)

Known problem
- Windows can say that SmartScreen cannot be reached and that the publisher is unknown. The setup EXE and the MSI are not signed. (#20)

## 1.2.1

New
- `glassy-<version>.msi` installs Glassy as a regular Windows package for the current user. It is listed under installed apps and can be removed there. With `/quiet` it needs no window. (#22)

Changed
- The start menu and its search sit at the bottom of the screen, beside the taskbar. If the taskbar is so wide that it reaches the start menu, or the start menu opens in the middle, they stay above it. While you type, the search can cover the left end of the taskbar. (#26)

Fixed
- Removing or updating Glassy no longer stops now and then because the taskbar helper has not quite ended. (#25)
- The hidden taskbar also comes back when Windows has put it behind a maximized window. In full screen (F11) it stays hidden, as Windows intends. (#28)

Known problem
- Windows can refuse to start the setup EXE and say it cannot access the file. Most likely a virus scanner such as ESET holds an unknown file back until it has analysed it. Wait a few minutes and start it again. (#20)

## 1.2.0

New
- `glassy-<version>-setup.exe` installs Glassy with a double-click, without extracting anything. The ZIP stays available, and the app keeps using it for updates. (#9)

Changed
- The start menu and search sit right above the taskbar instead of floating over it. (#11)
- The glass effect for classic windows only applies to the programs of Windows itself. Other programs keep their normal colours, so their text stays readable. (#17)

Fixed
- User name and password fields on web pages are no longer black in Royal TS, Chrome and Edge. (#13)
- The hidden taskbar comes back along the whole bottom edge again, not only in the middle. The areas beside it stay clickable while it is visible. A small background program takes care of that. (#15)
- Text in installers such as those of iTunes and Linkus is no longer almost white on white. (#17, #21)

Known problem
- File properties, Security tab: in dark mode the list of permissions is white with dark bars behind the text. (#23)

## 1.1.1

Fixed
- The areas to the left and right of the taskbar can be clicked while it is visible. (#8) A hidden taskbar now comes back when the mouse touches the bottom edge below it, no longer in the far corners.

## 1.1.0

New
- A Glassy app in the start menu. It looks for new versions on GitHub and installs them, switches between dark and light, and removes Glassy. (#4)
- "Report a problem" in the app opens a form on GitHub with the version and the last error message filled in. (#7)
- The installer remembers the parts you left out with `-Skip`.
- `-ModeOnly` switches between dark and light without touching anything else.

Fixed
- Hidden tray icons: the highlight of an icon in the corner no longer sticks out of the rounded panel. (#5)
- Removing Glassy works even if there was no theme to go back to. (#6)

## 1.0.2

Fixed
- The installer no longer opens Control Panel windows. (#3)

Known problem
- Control Panel windows that were open during the installation (such as Programs and Features) can show white text on white. Close and open them once. (#2)

## 1.0.1

Fixed
- The installer no longer opens the Settings window. The theme is applied and checked in the background. (#1)

## 1.0.0

First version: wallpaper, dark and light theme, taskbar that hides itself, glass for system areas and windows, Terminal colours, desktop widgets.
