# T3 Usage – Export für iPhone und andere Geräte

Dieser Ordner enthält den **Mac-seitigen** Export. Er liest dieselben T3-Code-Cache-Dateien wie die Menüleisten-App und schreibt eine bereinigte `usage.json`. Die iOS-App bzw. das Widget liest nur diese Datei.

Es werden **keine Dienste automatisch eingeschaltet**. LaunchAgents, Tailscale Serve und die Tailnet-Policy richtest du bewusst selbst ein.

## Was exportiert wird

T3 Code speichert die Limits unter `~/.t3/caches/<provider>.json` im Feld `usageLimits`. Der Export übernimmt dieselbe Auswahl wie `T3UsageBar.swift`:

- Datei muss JSON sein
- `enabled` darf nicht `false` sein
- `usageLimits.windows` muss Einträge haben
- `usedPercent` muss eine Zahl sein
- `checkedAt` kommt aus `usageLimits.checkedAt` (ISO-8601 → Unix-Sekunden)
- Anbietername nur aus der Allowlist: `Claude`, `Claude API`, `Codex`, `Codex API`, `Grok`, `AG`, `Cursor`. Unbekanntes oder Verdächtiges wird zu `Other`.
- Fensterlabel nur aus der Allowlist: `5H`, `7D`, `30D`, `1D`, `OM`, `CM`, `F`. Unbekanntes wird zu `?`.
- Fehlt `windowDurationMins` oder ist die Dauer nicht positiv, bleibt das Fenster erhalten und `windowMinutes` ist `null`.

Nicht exportiert werden E-Mail-Adressen, Tokens, Auth-Daten, Pläne, Reset-Guthaben, Dateinamen, Fenster-IDs und der Roh-Cache.

Vertrag:

```json
{
  "version": 1,
  "generatedAt": 1766570400,
  "quotas": [
    {
      "id": "q3c1a9e0b7d4f2186a5c2",
      "provider": "Claude",
      "label": "5H",
      "usedPercent": 12.5,
      "windowMinutes": 300,
      "resetsAt": 1766588400,
      "checkedAt": 1766570346
    }
  ]
}
```

`id` ist stabil, eindeutig und undurchsichtig: `q` plus 20 Hex-Zeichen aus SHA-256 über Dateischlüssel und Fensterschlüssel. Rohdateinamen und Fenster-IDs erscheinen nicht im Export. `windowMinutes` und `resetsAt` sind `null`, wenn T3 die jeweilige Angabe nicht liefert. `generatedAt` ist der Zeitpunkt des Exports, `checkedAt` der Zeitpunkt der letzten T3-Prüfung dieses Anbieters.

## Dateien und Rechte

Standardziel:

```
~/Library/Application Support/T3UsageExport/usage.json
```

Das Verzeichnis ist `0700`, die Datei `0600`. Geschrieben wird atomar über eine temporäre Datei im selben Ordner.

Manuell einmal exportieren:

```sh
/usr/bin/python3 export_usage.py
```

Nur prüfen, ohne die private Datei zu schreiben:

```sh
/usr/bin/python3 export_usage.py --cache-dir fixtures --stdout
```

Es reichen die macOS-Bordmittel (`/usr/bin/python3`). Keine Extra-Pakete.

## LaunchAgents (opt-in)

Zwei Benutzer-Agenten:

| Label | Aufgabe |
| --- | --- |
| `local.jjl.t3usage.export` | schreibt `usage.json` alle 30 Sekunden |
| `local.jjl.t3usage.serve` | liefert **nur** `GET/HEAD /usage.json` auf `127.0.0.1:17831` |

Installieren, erst wenn du den Export wirklich lokal laufen lassen willst:

```sh
cd /Users/jjl/Applications/T3UsageBar-Source/mobile-export
./install-launchd.sh
```

Deinstallieren:

```sh
./uninstall-launchd.sh
```

Daten mitlöschen:

```sh
./uninstall-launchd.sh --purge
```

Die Skripte ändern Tailscale **nicht**. Die LaunchAgent-Plists schreibt `render_plists.py` mit `plistlib`, damit Pfade mit `&`, `<` oder Anführungszeichen gültiges XML bleiben.

## Tailscale Serve: HTTPS nur im privaten Tailnet

Ziel-URL für das iPhone, sobald Serve aktiv ist:

```
https://<mac-name>.<tailnet>.ts.net/usage.json
```

Voraussetzungen:

1. Tailscale auf dem Mac und auf dem iPhone, beide im selben Tailnet
2. HTTPS-Zertifikate im Tailnet aktiviert (Admin-Konsole → DNS)
3. Der lokale Dienst auf `127.0.0.1:17831` läuft
4. **Funnel bleibt aus.** Funnel wäre öffentlich im Internet. Für diese Daten nur Serve verwenden.

Aktuelle Serve-Syntax (CLI seit 1.52, Doku Stand Januar 2026):

```sh
tailscale serve --bg --https=443 --set-path=/usage.json http://127.0.0.1:17831/usage.json
```

`--set-path=/usage.json` hängt den Pfad an die HTTPS-URL. Der lokale Server antwortet ebenfalls nur auf `/usage.json`. Andere Pfade liefern 404. `--bg` hält Serve nach dem Schließen des Terminals und nach einem Neustart.

Warum nicht die Datei direkt servieren? Die Standalone- und Mac-App-Store-Variante von Tailscale auf macOS kann wegen der App-Sandbox **keine Dateien oder Ordner** servieren, nur Ports. Deshalb der localhost-Dienst. Datei-Serving ginge nur mit der Open-Source-Variante und `sudo`, und ein Ordner-Mount würde ein Listing erzeugen. Deshalb hier bewusst nur der Port-Proxy auf genau `/usage.json`.

Status strukturiert prüfen:

```sh
tailscale serve status --json
```

`enable-serve.sh` und `disable-serve.sh` lesen genau dieses JSON. Textsuche nach `Funnel on` reicht nicht, weil die CLI öffentliche Freigaben anders ausgeben kann. Maßgeblich ist `AllowFunnel` für Port 443.

Vor jeder Änderung gilt:

- Unbekannter oder unlesbarer Status: Abbruch, keine Änderung
- Funnel auf 443: Abbruch
- Port 443 anderweitig belegt: Abbruch
- Einschalten nur, wenn 443 frei ist oder bereits genau die eigene Route `/usage.json` → `http://127.0.0.1:17831/usage.json` aktiv ist
- Die Eigentümerschaft vergleicht das Proxy-Ziel zeichengenau, einschließlich Schema, Query und Fragment. Abweichungen wie `https://127.0.0.1:17831/usage.json?other=1` gelten als fremd und werden weder als eigene Route behandelt noch entfernt
- Ausschalten entfernt nur diese eigene Route. Eine fremde `/usage.json`-Route bleibt unangetastet

Wieder abschalten, ebenfalls erst nach der JSON-Prüfung:

```sh
./disable-serve.sh
```

Nicht `tailscale serve reset` verwenden, das würde fremde Routen mitlöschen.

```sh
./enable-serve.sh
./disable-serve.sh
```

`enable-serve.sh` prüft zuerst, dass `http://127.0.0.1:17831/usage.json` lokal antwortet. Es schaltet Funnel nicht ein.

Auf diesem Mac darf die Tailscale-CLI nur von Mitgliedern der Gruppe `admin` gestartet werden. Falls `tailscale` mit „only available to users in the admin group“ abbricht, denselben Befehl in einem Admin-Benutzerkonto ausführen oder die Tailscale-App verwenden, sofern sie Serve dort anbietet. Die Syntax bleibt dieselbe.

Nicht verwenden:

```sh
tailscale funnel …
tailscale serve --bg 17831
sudo tailscale serve "$HOME/Library/Application Support/T3UsageExport"
```

Die letzten beiden würden mehr als `/usage.json` bzw. den ganzen lokalen Server freigeben.

## Zugriff nur für vorgesehene Geräte

Serve ist nur im Tailnet erreichbar. Zusätzlich die Tailnet-Policy so setzen, dass **nur die gewünschten Geräte** Port 443 auf dem Mac erreichen.

Wichtig: Tailscale erlaubt standardmäßig oft alles (`src: *` → `dst: *`). Grants und ACLs sind **additiv**. Eine zusätzliche enge Regel sperrt nichts, solange eine breite Allow-all-Regel stehen bleibt. Die weite Regel muss weg bzw. durch eigene Regeln ersetzt werden.

Empfohlen sind Grants (aktuelles Policy-Format). Beispiel: iPhone und MacBook dürfen HTTPS zum Mac mini, sonst niemand auf diesen Port.

```json
{
  "tagOwners": {
    "tag:t3-usage-host": ["autogroup:admin"],
    "tag:t3-usage-client": ["autogroup:admin"]
  },
  "grants": [
    {
      "src": ["tag:t3-usage-client"],
      "dst": ["tag:t3-usage-host"],
      "ip": ["tcp:443"]
    }
  ],
  "tests": [
    {
      "src": "tag:t3-usage-client",
      "accept": ["tag:t3-usage-host:443"],
      "deny": ["tag:t3-usage-host:22"]
    }
  ]
}
```

Danach in der Admin-Konsole:

1. Mac mini (oder den Mac, der exportiert) mit `tag:t3-usage-host` taggen
2. iPhone und ggf. MacBook mit `tag:t3-usage-client` taggen
3. Bestehende Allow-all-Regel entfernen oder so umbauen, dass andere Geräte den Host nicht mehr auf 443 erreichen
4. Policy speichern und mit den `tests` prüfen lassen

Gleichwertige ältere ACL-Schreibweise, falls die Policy noch `acls` verwendet:

```json
{
  "acls": [
    {
      "action": "accept",
      "src": ["tag:t3-usage-client"],
      "proto": "tcp",
      "dst": ["tag:t3-usage-host:443"]
    }
  ]
}
```

Geräte desselben Benutzers ohne Tags: statt Tags die konkrete Nutzer-Mail oder `autogroup:self` verwenden, aber weiterhin nur `tcp:443` zum Export-Mac. Andere Tailnet-Geräte sollen die URL nicht öffnen können.

Zusätzlich im Tailscale-Menü des Macs **Allow incoming connections** aktiv lassen, sonst kommt Serve nicht an. Funnel in der Admin-Konsole für dieses Gerät nicht freigeben.

## Tests

```sh
cd /Users/jjl/Applications/T3UsageBar-Source/mobile-export
/usr/bin/python3 -m unittest discover -s tests -v
/usr/bin/python3 tests/verify_real_schema.py
```

`verify_real_schema.py` liest den echten Cache `~/.t3/caches`, prüft das Vertragsschema und gibt **keine** Prozentwerte, Reset-Zeiten oder Kontodaten aus.

## iOS

Die Client-Seite (App/Widget) ist nicht Teil dieses Ordners. Sie soll `https://<mac>.<tailnet>.ts.net/usage.json` lesen und bei Netzfehlern den letzten Stand mit `checkedAt`/`generatedAt` anzeigen.
