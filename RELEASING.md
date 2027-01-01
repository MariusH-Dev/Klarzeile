# Klarzeile veröffentlichen

## Automatische Prüfungen und Testpakete

[GitHub Actions](.github/workflows/ci.yml) prüft Pull Requests nach `main`, Änderungen auf `main`, Tags wie `v0.1.0` und manuell gestartete Builds. Für den Branch-Schutz auf `main` sind zwei Statusprüfungen erforderlich.

- **Gitleaks** scannt die vollständige ausgecheckte Historie einschließlich Branches, Tags und Merge-Commits. Die Ausgabe verbirgt gefundene Geheimnisse.
- **macOS** startet nach erfolgreichem Scan. Der Job führt die Swift-Tests mit Xcode 26.6 und `Package.resolved` aus, baut beide Varianten der App und prüft Signaturen, Architektur, MLX-Shader und das Sandbox-Entitlement. Er führt bei jedem Pull Request auch die Store-Tests mit `-Xswiftc -DKLARZEILE_STORE` aus und kompiliert das iPhone-Release ohne Signatur.

Die [Dependabot-Konfiguration](.github/dependabot.yml) prüft wöchentlich Updates für GitHub Actions und Swift-Pakete. Bei einem Gitleaks-Update die Version und den SHA-256-Wert des offiziellen Linux-x64-Archivs im Workflow gemeinsam aktualisieren.

Für ein Testpaket unter **Actions → CI → Run workflow** den gewünschten Stand auswählen oder einen Tag passend zur `CFBundleShortVersionString` pushen. Nach erfolgreichen Prüfungen steht das Artefakt `Klarzeile-adhoc-arm64-<Commit>` sieben Tage zum Download bereit. Im entpackten Artefakt verifiziert `shasum -a 256 -c SHA256SUMS` beide ZIP-Dateien. Die enthaltenen Apps sind ad hoc signiert und ausschließlich für Tests gedacht. Die CI benötigt weder Apple-Zertifikate noch Passwörter und lädt keine App zu Apple hoch.

Den Weg zum Mac App Store beschreibt [STORE.md](STORE.md).

## Direkte Verteilung außerhalb des Mac App Store

Das lokale Release-Skript erzeugt ein mit Developer ID signiertes und von Apple notarisiertes ZIP.

### Einmalige Voraussetzungen

- Mitgliedschaft im Apple Developer Program
- Zertifikat `Developer ID Application` im Schlüsselbund
- ein app-spezifisches Passwort für den Apple Account
- installierte Xcode Metal Toolchain

Die Zugangsdaten für Apples Notarisierungsdienst interaktiv im Schlüsselbund speichern. Das Passwort erst auf Nachfrage eingeben, damit es aus der Shell-Historie herausbleibt.

```bash
xcrun notarytool store-credentials KlarzeileNotary
```

### Release erstellen

1. Versionsnummer und Buildnummer in `Configuration/Info.plist` erhöhen.
2. Die Tests mit `make test` ausführen und die App auf einem Apple-Silicon-Mac prüfen.
3. Das Release mit dem eingerichteten Schlüsselbundprofil erstellen.

```bash
KLARZEILE_NOTARY_PROFILE=KlarzeileNotary make notarized-release
```

Falls mehrere Developer-ID-Zertifikate vorhanden sind, kann die Identität zusätzlich über `KLARZEILE_SIGNING_IDENTITY` gesetzt werden. Im Ordner `.build/release/` liegen anschließend `Klarzeile-VERSION-arm64.zip` und `Klarzeile-VERSION-arm64.zip.sha256`. Die App enthält die Lizenz- und Hinweistexte ihrer eingebundenen Open-Source-Abhängigkeiten.

Die Veröffentlichung des Quellcodes ändert die Lizenzbedingungen für Klarzeile nicht. Bis zur Wahl einer eigenen Lizenz gilt der in der App hinterlegte Hinweis „Alle Rechte vorbehalten“.
