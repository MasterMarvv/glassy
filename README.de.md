# Glassy

Milchglas-Optik für das ganze Windows 11: Hintergrund, Taskleiste, Startmenü, Benachrichtigungen, Explorer, Einstellungen, Fenster, Terminal und Desktop-Widgets. Ein Installer, dunkel und hell, und ein Befehl, der alles wieder rückgängig macht.

[English version](README.md)

![Glassy Dunkel](docs/preview-dark.jpg)
![Glassy Hell](docs/preview-light.jpg)

*Beide Bilder sind gerenderte Vorschauen von Hintergrund, Widgets und Terminal-Farben, keine Screenshots.*

## Was sich ändert

| Bereich | Wie |
| --- | --- |
| Hintergrund, Akzentfarbe, Hell/Dunkel | Normales Windows-Design unter Einstellungen > Personalisierung > Designs |
| Taskleiste | Schwebende Glasleiste, die verschwindet und wieder hochfährt, sobald die Maus den unteren Rand berührt. Daneben lässt sich weiter alles anklicken |
| Startmenü, Suche, Benachrichtigungen, Schnelleinstellungen | Glasflächen |
| Explorer, Einstellungen, Task-Manager, Rechner, Store, ... | Durchscheinender Hintergrund |
| Klassische Fenster, Dialoge und Kontextmenüs von Windows selbst | Acryl-Hintergrund |
| Windows Terminal | Acryl und passende Farbschemata |
| Desktop | Uhr, System- und Medien-Widget auf echtem Milchglas |

## Voraussetzungen

- Windows 11 22H2 (Build 22621) oder neuer. Am besten sehen die Glas-Themes ab 25H2 aus.
- winget (gehört zu Windows 11), um Rainmeter zu installieren

Der Installer richtet diese kostenlosen Programme ein, falls sie fehlen:

- [Rainmeter](https://www.rainmeter.net) 5 für die Widgets
- [Windhawk](https://windhawk.net) 2.0 für die Systembereiche. **Version 2.0 ist noch eine Beta**; Glassy braucht sie, weil erst sie eine Kommandozeile mitbringt. Der Download ist auf eine Version festgelegt und wird per SHA-256 geprüft.

Wer schon Windhawk 1.x nutzt, aktualisiert es vorher auf 2.0. Mods und Einstellungen bleiben erhalten.

## Installieren

1. `glassy-<Version>-setup.exe` aus dem [neuesten Release](https://github.com/MasterMarvv/glassy/releases/latest) herunterladen und doppelklicken.
2. Dunkel oder hell wählen und auf „Installieren“ klicken.
3. Die Administrator-Abfragen bestätigen (Rainmeter-Setup und Windhawk).

Das Setup ist nicht signiert, deshalb warnt Windows eventuell vor einem unbekannten Herausgeber: „Weitere Informationen“, dann „Trotzdem ausführen“. Meldet es, dass die Verbindung mit SmartScreen zurzeit nicht möglich ist, konnte Windows die Datei nicht online prüfen. Dann die Verbindung prüfen und neu starten oder selbst entscheiden, ob man sie ausführt. Wer lieber sieht, was läuft, lädt stattdessen `glassy-<Version>.zip` herunter, entpackt es und doppelklickt `Install.cmd`. In beiden stecken dieselben Dateien.

`glassy-<Version>.msi` ist dasselbe als normales Windows-Paket. Es installiert für den angemeldeten Benutzer, öffnet dasselbe Fenster und steht danach unter Einstellungen > Apps, wo es sich auch entfernen lässt. Ohne Fenster installiert man so, und zwar als der betreffende Benutzer, nicht als Systemkonto:

```
msiexec /i glassy-<Version>.msi /quiet MODE=Dark SKIP=Widgets
```

`MODE` und `SKIP` sind optional. Glas-Effekte und Rainmeter brauchen weiterhin Administratorrechte, Windows fragt also danach. Auch die MSI ist nicht signiert.

Meldet Windows, dass auf die Setup-Datei nicht zugegriffen werden kann, prüft sie vermutlich noch der Virenscanner, etwa ESET LiveGuard, weil sie neu und nicht signiert ist. Einige Minuten warten und noch einmal starten. Bleibt sie gesperrt, steht der Grund im Protokoll des Virenscanners. Bei einem verwalteten PC hilft der Administrator.

Alles läuft im Hintergrund. Das Fenster zeigt den Fortschritt und meldet Probleme. In `%LOCALAPPDATA%\Glassy\install.log` stehen sie auch nach einer Installation ohne Fenster.

Die heruntergeladenen Dateien braucht man danach nicht mehr. Alles Weitere steckt in **Glassy** im Startmenü.

Optionen, im Terminal im entpackten Ordner. Die Setup-EXE nimmt dieselben an und installiert dann ohne ihr Fenster:

```
.\Install.cmd -Mode Light
.\Install.cmd -Skip Widgets,Windhawk
```

`-Skip` kennt `Theme`, `AutoHide`, `Terminal`, `Widgets` und `Windhawk`. Die Auswahl wird gemerkt; `-Skip None` installiert wieder alles. `-Mode Light -ModeOnly` wechselt nur zwischen Dunkel und Hell und lässt den Rest in Ruhe.

## Die Glassy-App

**Glassy** im Startmenü öffnen, um

- **zu aktualisieren:** Die App fragt GitHub nach dem neuesten Release, zeigt die Neuerungen und installiert sie mit „Jetzt aktualisieren“. Der Download wird mit der SHA-256 auf GitHub verglichen, die eigene Auswahl bleibt erhalten.
- zwischen Dunkel und Hell zu **wechseln**,
- **ein Problem zu melden:** Es öffnet sich ein Formular auf GitHub, in dem Version, Windows-Build und letzte Fehlermeldung schon stehen. Gesendet wird erst beim Absenden.
- Glassy zu **entfernen**.

Die App läuft nur, solange ihr Fenster offen ist. Nur dann fragt Glassy bei GitHub (api.github.com) nach. Es schickt nichts über dich oder deinen PC mit; wie bei jeder Webseite sieht GitHub die IP-Adresse.

## Deinstallieren

In der App auf „Glassy entfernen“ klicken oder `Uninstall.cmd` doppelklicken. Wer die MSI benutzt hat, entfernt Glassy stattdessen unter Einstellungen > Apps. Design, Hintergrund, Taskleisten-Verhalten und Windhawk-Einstellungen sind danach wieder so wie vor der ersten Installation. Rainmeter und Windhawk bleiben installiert und lassen sich unter Einstellungen > Apps entfernen.

## Anpassen

- **Widgets:** `Dokumente\Rainmeter\Skins\Glassy\@Resources\Variables.inc` bearbeiten (Größe, Uhrzeit- und Datumsformat, Laufwerk). Änderungen überstehen Updates.
- **Taskleiste und andere Bereiche:** in Windhawk beim jeweiligen Mod ein anderes Theme wählen. Noch näher am macOS-Dock ist das Taskleisten-Theme „OS26 Liquid Glass (Clear MacDock)“.
- **Eigener Hintergrund:** eine unscharfe Kopie in 960 x 540 nach `@Resources\Backdrops` legen, damit die Widgets dazu passen.
- **Hintergrund selbst rendern:** `wallpaper/render.c` ist der vollständige Quellcode, für jede Auflösung und Farbe.

## Gut zu wissen

- **Im Vollbild (F11, Videos, Spiele)** reagiert die versteckte Taskleiste nicht auf die Maus. Das ist von Windows so vorgesehen. Mit der Windows-Taste kommt sie trotzdem hoch.
- **Ein kleines Programm läuft mit:** `GlassyTaskbarEdge.exe` startet mit Windows und sorgt dafür, dass die versteckte Taskleiste über die ganze Breite des unteren Rands hochkommt. Außerdem setzt es Startmenü und Suche ganz nach unten neben die Taskleiste, wenn die Taskleiste in Windows auf „Links“ steht und genug Platz lässt. Der Installer übersetzt es auf deinem PC aus [scripts/taskbar-edge.cs](scripts/taskbar-edge.cs). Es hat kein Fenster und nutzt das Netz nicht.
- **Spiele mit Anti-Cheat:** Windhawk lädt Code in laufende Programme. Manche Anti-Cheat-Systeme stören sich daran. Das Spiel in den Windhawk-Einstellungen ausschließen oder Windhawk vorher beenden.
- **Nicht alles kann Glas werden:** Programme mit eigener Oberfläche (Chrome, Discord, Office, ...) behalten ihren festen Hintergrund.
- **Schwarze oder fehlende Schrift in einem klassischen Fenster** (Systemsteuerung, Registrierungs-Editor, ...): Es war schon offen, als der Effekt eingeschaltet wurde. Schließen und neu öffnen.
- **Andere Programme behalten ihr normales Aussehen:** „Translucent Windows“ meldet dunkle Systemfarben, dadurch waren Schrift in Installern und Felder auf Webseiten unlesbar. Glassy nutzt den Mod deshalb nur für Programme im Windows-Ordner. Weitere Programme lassen sich in Windhawk unter „Process Rules“ des Mods eintragen.
- **Trotzdem schlecht lesbar oder seltsam?** Zuerst in Windhawk den Mod „Translucent Windows“ ausschalten, er greift am weitesten ein.
- **Nach großen Windows-Updates** braucht ein Mod eventuell selbst ein Update, bis sein Bereich wieder stimmt.

## Probleme und Releases

Jedes Problem ist ein [Issue](https://github.com/MasterMarvv/glassy/issues). Dessen Meilenstein nennt das Release, das es löst, und das [Änderungsprotokoll](CHANGELOG.md) zeigt, was sich mit jedem Release ändert.

## Mitwirkende

Glassy stellt die folgenden Projekte nur ein und enthält keinen Code von ihnen: [Windhawk](https://github.com/ramensoftware/windhawk) und die Styler-Mods von [m417z](https://github.com/m417z), [Translucent Windows](https://windhawk.net/mods/translucent-windows) von [Undisputed00x](https://github.com/Undisputed00x), das Theme WindowGlass von [Nathaniel4JC](https://github.com/Nathaniel4JC) und [Rainmeter](https://github.com/rainmeter/rainmeter).

Hintergrund, Widgets, Farben und Skripte: [MIT](LICENSE).
