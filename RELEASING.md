# Klarzeile veröffentlichen

Dieser Ablauf erzeugt ein mit Developer ID signiertes und von Apple notarisiertes ZIP. Das ZIP kann direkt verteilt oder später über einen Homebrew-Cask installiert werden. Der Quellcode kann dabei privat bleiben.

## Einmalige Voraussetzungen

- Mitgliedschaft im Apple Developer Program
- Zertifikat `Developer ID Application` im Schlüsselbund
- ein App-spezifisches Passwort für die Apple-ID
- installierte Xcode Metal Toolchain

Die Zugangsdaten für Apples Notarisierungsdienst werden einmalig im Schlüsselbund gespeichert:

```bash
xcrun notarytool store-credentials KlarzeileNotary \
  --apple-id "APPLE-ID" \
  --team-id "TEAM-ID" \
  --password "APP-SPEZIFISCHES-PASSWORT"
```

Das Passwort wird nicht im Repository oder in einem Skript abgelegt.

## Release erstellen

1. Versionsnummer und Buildnummer in `Configuration/Info.plist` erhöhen.
2. Tests ausführen: `make test`.
3. Notarisiertes Release erzeugen:

```bash
KLARZEILE_NOTARY_PROFILE=KlarzeileNotary make notarized-release
```

Falls mehrere Developer-ID-Zertifikate vorhanden sind, kann die Identität zusätzlich über `KLARZEILE_SIGNING_IDENTITY` gesetzt werden.

Das Ergebnis liegt unter `.build/release/`:

- `Klarzeile-VERSION-arm64.zip`
- `Klarzeile-VERSION-arm64.zip.sha256`

Die App enthält außerdem die Lizenz- und Hinweistexte ihrer eingebundenen Open-Source-Abhängigkeiten.

## GitHub und Homebrew

Solange dieses Repository privat ist, sind dessen Release-Dateien nur für berechtigte GitHub-Benutzer erreichbar. Für die interne Verteilung kann das notarisierten ZIP direkt geteilt oder als Release im privaten Repository abgelegt werden.

Ein öffentlich nutzbarer Homebrew-Cask benötigt später eine stabile Download-URL für das ZIP und den erzeugten SHA-256-Wert. Dafür kann entweder ein separates öffentliches Binary-Repository genutzt oder dieses Repository bewusst veröffentlicht werden. Eine Änderung der Sichtbarkeit gehört nicht zum Release-Skript.

Vor einer Veröffentlichung des Quellcodes muss zusätzlich bewusst eine Open-Source-Lizenz gewählt und als `LICENSE` hinzugefügt werden. Bis dahin gilt der in der App hinterlegte Hinweis „Alle Rechte vorbehalten“.
