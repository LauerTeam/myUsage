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

- **Menüleiste:** Tacho-Symbol und eine Prozentzahl, wahlweise der höchste Wert aller Anbieter oder der eines festgelegten Anbieters
- **Fenster:** je Anbieter ein Balken pro Zeitfenster (5 Std / Woche / Monat)
  - Ein Strich im Balken zeigt, wo man bei gleichmäßigem Verbrauch stehen müsste. Daneben steht *Unter Plan / Im Plan / Über Plan*.
  - Eine Warnung *Leer ca. …* erscheint, wenn das Kontingent beim aktuellen Tempo vor dem Reset aufgebraucht wäre.
  - Zeit bis zum Reset, Reset-Guthaben, Alter der Daten
- Anbieter, deren Daten älter als 6 Std sind, werden ausgeblendet (lassen sich einblenden).
- „Bei Anmeldung starten“ ist über das Zahnrad einstellbar.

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

Zum Testen rendert `T3Usage --snapshot datei.png` das Fenster als Bild.
