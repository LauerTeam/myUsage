# myUsage für iPhone

Native iOS-17-App mit WidgetKit-Erweiterung. Sie zeigt dieselben Nutzungskontingente wie die macOS-App **myUsage**: Balken, Tempo-Markierung, Reset und Datenstand. Die App fragt keinen KI-Anbieter selbst ab. Sie lädt `usage.json` vom Mac über **Tailscale Serve**.

Dieses Verzeichnis enthält nur den iPhone-Client. Den Export auf dem Mac baut ein anderes Paket unter `mobile-export/`.

## Was die App kann

- Übersicht aller Kontingente, filterbar nach Anbieter
- Auswahl der Kontingente für die Widgets
- Kleines Widget: erstes gewähltes Kontingent
- Mittleres Widget: die gewählten Kontingente
- Manuelles Aktualisieren, Offline-Cache, Hinweise bei veralteten oder abgelaufenen Fenstern
- Nur HTTPS-Adressen der Form `https://rechner.tailnet.ts.net`, ohne Weiterleitungen

## Datenvertrag

Die App lädt `GET {Basis}/usage.json`.

```json
{
  "version": 1,
  "generatedAt": 1766577600,
  "quotas": [
    {
      "id": "claude/5h",
      "provider": "Claude",
      "label": "5H",
      "usedPercent": 12.5,
      "windowMinutes": 300,
      "resetsAt": 1766581200,
      "checkedAt": 1766577540
    }
  ]
}
```

Zeitstempel sind Unix-Sekunden. `resetsAt` und `windowMinutes` dürfen `null` sein oder fehlen. Ohne Fensterdauer gibt es keine Tempo-Markierung. Ein gültiger Export mit `quotas: []` ersetzt den alten Stand. `id` muss stabil und eindeutig sein.

## Projekt erzeugen

Voraussetzungen auf dem Mac, der das Projekt öffnet und später zu TestFlight hochlädt:

- Xcode 26 oder neuer mit iOS-26-SDK oder neuer. Das Deployment Target bleibt iOS 17.
- [XcodeGen](https://github.com/yonaskolb/XcodeGen)

Ältere Xcode-Versionen reichen für den TestFlight-Upload nicht. Apple verlangt für Uploads das aktuelle SDK, auch wenn die App weiter ab iOS 17 läuft.

```sh
cd iOS
./Scripts/generate.sh
open myUsage.xcodeproj
```

Das Schema heißt **myUsage**. Es baut die App und bettet die Widget-Erweiterung ein.

Ohne Xcode lassen sich Vertrag und URL-Prüfung so ausführen:

```sh
cd iOS
swiftc -parse-as-library Shared/*.swift Scripts/run-contract-check.swift -o /tmp/myusage-contract-check
/tmp/myusage-contract-check .
```

## Kennungen und Prefix

Alle Kennungen hängen an einem Reverse-DNS-Prefix in `Config/Shared.xcconfig`:

```
BUNDLE_ID_PREFIX = local.myusage
APP_GROUP_ID = group.$(BUNDLE_ID_PREFIX)
```

Standardwerte, bis Papa den Prefix seines Teams einträgt:

| Zweck | Standard |
|---|---|
| App | `local.myusage.ios` |
| Widget | `local.myusage.ios.widget` |
| Tests | `local.myusage.ios.tests` |
| App Group | `group.local.myusage` |

`DEVELOPMENT_TEAM` bleibt leer. Es gibt keine Secrets und kein festes Team im Projekt.

Papa trägt in `Config/Shared.xcconfig` zum Beispiel ein:

```
BUNDLE_ID_PREFIX = com.example.myusage
```

Danach das Projekt neu erzeugen. In Xcode unter Signing die App Group auf denselben Wert setzen, falls Xcode `$(APP_GROUP_ID)` nicht auflöst: `group.com.example.myusage`.

## Deployment über Papas Apple-Team und TestFlight

Nur jemand mit Papas bezahltem Apple-Developer-Account kann signieren und verteilen. JJL selbst braucht dafür kein eigenes Entwicklerkonto; nach TestFlight reicht die Einladung.

### 1. Identifiers im Developer-Portal

Unter [Certificates, Identifiers & Profiles](https://developer.apple.com/account/resources/identifiers/list):

1. App Group anlegen, z. B. `group.com.example.myusage`.
2. App ID für die App, z. B. `com.example.myusage.ios`. Capability **App Groups** einschalten und die Gruppe zuweisen.
3. App ID für das Widget, z. B. `com.example.myusage.ios.widget`. Ebenfalls **App Groups** mit derselben Gruppe.

Keine Push-Zertifikate, keine iCloud, kein Associated Domains.

### 2. App Store Connect

1. Neue App anlegen, Bundle-ID `….ios`, Name **myUsage**, Sprache Deutsch.
2. SKU frei wählen, z. B. `myusage-ios`.
3. Keine öffentlichen Store-Angaben nötig, solange nur TestFlight genutzt wird.

### 3. Xcode auf Papas Mac

1. Xcode 26 oder neuer mit iOS-26-SDK öffnen und mit Papas Apple-ID anmelden: Einstellungen → Accounts.
2. `iOS/Config/Shared.xcconfig`: Prefix setzen.
3. `./Scripts/generate.sh`
4. Target **myUsage** und **myUsageWidget**:
   - Team: Papas Team
   - Signing: Automatically manage signing
   - App Groups: dieselbe Gruppe wie im Portal
5. Ein iPhone per Kabel oder ein Simulator ist zum Archivieren nicht nötig. Ziel: **Any iOS Device (arm64)**.
6. Product → Archive.
7. Organizer → Distribute App → App Store Connect → Upload.
8. In App Store Connect warten, bis der Build unter TestFlight erscheint. Export Compliance: Die App verwendet nur Standard-HTTPS, keine eigene Verschlüsselung.

### 4. TestFlight

1. Interne Tester: Papa und JJL, falls JJL im Team ist. Sonst JJL als externen Tester einladen.
2. Externe Tester brauchen einmalig die Beta-Prüfung durch Apple. Für die Familie reicht oft die interne Gruppe, wenn JJL als Nutzer im Team steht. Ohne Team-Mitgliedschaft: externe Gruppe, E-Mail-Einladung.
3. Auf dem iPhone die App **TestFlight** installieren, Einladung annehmen, **myUsage** installieren.

### 5. Gerät einrichten

1. **Tailscale** aus dem App Store installieren und mit demselben Tailnet verbinden wie der Mac, der `usage.json` ausliefert.
2. Tailscale Serve muss privat im Tailnet laufen, nicht Funnel. Die Adresse sieht aus wie `https://macmini.tailnet.ts.net`.
3. myUsage öffnen → Zahnrad → genau diese Basis-Adresse eintragen, ohne `/usage.json`.
4. Speichern. Die Übersicht sollte die Kontingente zeigen.
5. Unter Einstellungen die Kontingente für die Widgets wählen.
6. Home-Bildschirm lange drücken → Widget hinzufügen → **myUsage** → klein oder mittel.

Das Widget lädt `usage.json` selbst. iOS bestimmt den Zeitpunkt, oft etwa alle 15 Minuten. Die App aktualisiert zusätzlich beim Öffnen, per Ziehen und über den Aktualisieren-Knopf.

Ohne Netz bleiben die letzten Werte sichtbar, mit Hinweis **Offline** bzw. **Zwischenspeicher**. Ist `checkedAt` älter als 15 Minuten, erscheint der Datenstand. Nach 6 Stunden gilt das Kontingent als veraltet. Liegt `resetsAt` in der Vergangenheit, erscheint **Reset fällig**.

## Fähigkeiten der App

- App Groups, damit App und Widget Auswahl und Cache teilen
- Ausgehende HTTPS-Verbindungen zu `*.ts.net`
- Keine Anmeldung, keine Tracking-Berechtigung, kein Standort
- Privacy-Manifest `PrivacyInfo.xcprivacy` in App und Widget: UserDefaults der App Group (`1C8F.1`) und der Standard-Fallback (`CA92.1`)

## Grenzen auf diesem Rechner

Falls hier nur die Command Line Tools ohne vollständiges Xcode liegen, kann das iOS-Projekt nicht lokal gebaut oder im Simulator gestartet werden. Die Vertragstests ohne UI bleiben möglich. Der signierte Build und TestFlight liegen bei Papa.
