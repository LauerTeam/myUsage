# myUsage – T3 Usage für die Menüleiste

Kleine native macOS-Menüleisten-App (SwiftUI), die die Nutzungslimits der KI-Anbieter anzeigt, wie sie **T3 Code** ermittelt: Claude, Codex/ChatGPT, Antigravity, Grok Build/Cursor usw.

## Woher kommen die Daten?

Die App fragt selbst **keinen** Anbieter ab und braucht keine Anmeldung. T3 Code prüft die Limits seiner Provider regelmäßig und legt das Ergebnis pro Provider in

```
~/.t3/caches/<provider>.json   →   Feld "usageLimits"
```

ab, etwa so:

```json
"usageLimits": {
  "checkedAt": "2026-12-24T10:59:06.505Z",
  "windows": [
    { "label": "Session", "usedPercent": 20, "windowDurationMins": 300,   "resetsAt": "…" },
    { "label": "Weekly",  "usedPercent": 9,  "windowDurationMins": 10080, "resetsAt": "…" }
  ],
  "resetCredits": { "availableCount": 1, "nextExpiresAt": "…" }
}
```

Die App liest diese Dateien alle 30 Sekunden (und beim Öffnen des Fensters). Deshalb muss **T3 Code auf demselben Mac laufen**. Sonst veralten die Werte.

Das ist kein offizielles Format von T3 Code. Ändert T3 die Cache-Dateien, muss die App angepasst werden.

## Was angezeigt wird

<img src="icon/AppIcon-1024.png" width="96" align="right" alt="App-Icon">

- **Menüleiste:** Jedes Kontingent (z. B. *Claude 5H*, *Codex 7D*, *Grok OM*) lässt sich einzeln einschalten und bekommt ein eigenes Symbol, 0 bis beliebig viele. Bei 0 erscheint nur das App-Symbol. Mit ⌘ gedrückt lassen sich die Symbole verschieben.
  - 5 Stile: Batterie, Balken, Prozent, Ring, Punkt; farbig oder einfarbig, mit oder ohne Beschriftung
  - Die Tempo-Markierung zeigt, wo man bei gleichmäßigem Verbrauch stehen müsste. Ihre Farbe zeigt das Tempo (grün → türkis → gelb → orange → rot → lila).
- **Popover:** Der angeklickte Anbieter steht oben (umschaltbar), alle weiteren darunter. Pro Kontingent gibt es eine Karte mit Balken, Tempo-Markierung, Zeit bis zum Reset und dem Abstand zum Tempo („2h 10m vor dem Tempo“).
- **Dock:** Die App erscheint im Dock (abschaltbar). Ein Klick aufs Dock-Symbol oder ein erneuter Doppelklick auf die App öffnet die Übersicht als Fenster. Das hilft auch, wenn die Menüleisten-Symbole hinter der Notch verschwinden.
- **Einstellungen (⌘,):** eigenes Fenster mit den Bereichen *Allgemein* (Dock, Anmeldung, Datenquelle), *Menüleiste* (Kontingente, Stil, Farben) und *Über* (Credits, GitHub, Updates)
- **Updates:** *Über → Nach Updates suchen* bzw. Menü *T3 Usage → Nach Updates suchen …*. Weil das Repo privat ist, läuft das über die angemeldete [GitHub-CLI](https://cli.github.com) (`gh auth login`). Die App lädt das neueste Release, tauscht sich selbst aus und startet neu. Ohne `gh` öffnet der Knopf die Release-Seite. Im Terminal geht es auch: `"/Applications/T3 Usage.app/Contents/MacOS/T3Usage" --update`

Gestaltung, Farben und Tempo-Logik sind 1:1 übernommen von [Claude Usage Tracker](https://github.com/hamed-elfayome/Claude-Usage-Tracker) (claudetracker.com) von Hamed Elfayome und Mitwirkenden, MIT-Lizenz. Danke!

## Installieren

Die fertige App gibt es unter **[Releases](../../releases/latest)**: `T3-Usage-<version>.zip` herunterladen, entpacken, nach `/Programme` oder `~/Applications` ziehen. Beim ersten Start Rechtsklick → *Öffnen* (die App ist nur ad-hoc signiert, nicht notarisiert).

Per CLI:

```sh
gh release download --repo LauerTeam/myUsage --pattern '*.zip' --clobber
```

## Neue Version veröffentlichen

```sh
git tag v1.0.1 && git push origin v1.0.1
```

GitHub Actions (`.github/workflows/release.yml`) baut die App auf einem macOS-Runner, verpackt sie als ZIP (plus SHA-256) und legt das Release an.

## Selbst bauen

Es reichen die Xcode Command Line Tools (`xcode-select --install`):

```sh
./build.sh
```

Das Skript erzeugt `~/Applications/T3 Usage.app` (arm64, ab macOS 14, ad-hoc signiert). Beim ersten Start auf einem anderen Mac: Rechtsklick → *Öffnen*.

Hinweis: Mit dem `swiftc` der Command Line Tools fehlen die SwiftUI-Makro-Plugins. Deshalb gibt es kein `@State`/`@Observable`, stattdessen `ObservableObject` bzw. `@AppStorage`.

Zum Testen rendert `T3Usage --snapshot <ordner>` Popover, Einstellungen und alle Menüleisten-Stile als PNG.

Das App-Icon erzeugt `icon/make-icon.swift` (Ergebnis `icon/AppIcon.icns` ist eingecheckt).

## iPhone und Export

- iOS-App und Widget: [iOS/README.md](iOS/README.md)
- Mac-Export und Tailscale: [mobile-export/README.md](mobile-export/README.md)
