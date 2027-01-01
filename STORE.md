# Klarzeile für den Mac App Store

## Lokale Prüfung

```bash
make test
swift test -Xswiftc -DKLARZEILE_STORE
make store
open .build/store/Klarzeile.app
```

Die [App Sandbox](https://developer.apple.com/documentation/security/protecting-user-data-with-app-sandbox) schränkt die Steuerung anderer Apps ein. Der Store-Build lässt die Bedienungshilfen und simulierte Tastendrücke beim Kompilieren weg. Er kopiert das fertige Diktat auf diesem Mac in die Zwischenablage. Mit ⌘V fügt der Nutzer es selbst ein. Die [Direktversion](RELEASING.md) unterstützt zusätzlich automatisches Einfügen.

Beide Varianten verwenden `dev.marius.klarzeile`. Teste sie einzeln, damit Kurzbefehle und Anmeldeobjekte eindeutig bleiben. Der Store-Build enthält alle Modelle als schreibgeschützte Ressourcen und hat keine Berechtigung für ausgehende Netzwerkverbindungen. Die lokale Testsignatur reicht für den Upload nicht aus.

## Mitgelieferte Modelle

`make store` lädt fehlende Dateien einmalig auf dem Build-Mac. Die Python-3-Routine [prepare-models.py](Scripts/prepare-models.py) prüft Größe und Objektkennung jeder Datei gegen [Models.lock.json](Configuration/Models.lock.json). Für LFS-Dateien gilt SHA-256, für reguläre Git-Dateien die Git-Blob-ID. Die Auswahl ist auf feste Revisionen beschränkt. Im Repository liegen nur die Dateiliste und die [Lizenzhinweise](Assets/ModelLicenses). Die Binärdateien landen unter `.build/BundledModels`.

`Shared` umfasst Tiny, Small und die jeweiligen Tokenizer. Die iPhone-App verwendet nur diese Dateien. Der Mac ergänzt Large v3 Turbo und Gemma 4 E2B, insgesamt rund 4,8 GB. Mit `python3 Scripts/prepare-models.py --mac --verify-only` kannst du die lokalen Build-Dateien offline prüfen. Das Archivskript kontrolliert außerdem die fertige App und lehnt zusätzliche Dateien in den Modellverzeichnissen ab.

## Archiv und automatische Signatur mit Xcode

Die Bundle-ID `dev.marius.klarzeile` im Apple-Developer-Konto registrieren und die macOS-Plattform in App Store Connect einrichten. Vor einem neuen Upload Version und Buildnummer in `Configuration/Info.plist` prüfen und die Buildnummer erhöhen. In Xcode das passende Entwicklerkonto einrichten.

```bash
make store
./Scripts/archive-store.sh
./Scripts/archive-store.sh --export
```

Für den Export sollte `make store` mit der Apple-Development-Identität des gewünschten Teams signieren. Bei mehreren Identitäten dazu `KLARZEILE_SIGNING_IDENTITY` auf den vollständigen Zertifikatsnamen setzen. Das [Archivskript](Scripts/archive-store.sh) übernimmt die Team-ID aus der Signatur. Optional lässt sich beim Archivieren `KLARZEILE_STORE_TEAM` auf die zehnstellige Team-ID setzen. Eine Ad-hoc-Signatur eignet sich zum lokalen Prüfen des Archivaufbaus.

Der zweite Schritt verpackt die bereits gebaute Store-App samt Swift-Bibliotheken und Ressourcen in `.build/archives/macOS/Klarzeile.xcarchive`. Er prüft Signatur, Sandbox, Konfiguration, Shader und die UUID der Debugsymbole. Da beide Varianten dasselbe Build-Verzeichnis nutzen, direkt nach `make store` archivieren. Der Schritt erzeugt auch `ExportOptions.plist`. Vorhandene Ergebnisse bleiben erhalten. Für einen weiteren Durchlauf vor dem Archivieren und Exportieren zum Beispiel `export KLARZEILE_ARCHIVE_DIR="$PWD/.build/archives/macOS-2"` setzen.

Mit `--export` ruft das Skript `xcodebuild -exportArchive` mit automatischer Signatur auf. Xcode soll die Buildnummer beibehalten und ein lokales Paket im Unterordner `Export/` erzeugen. Falls Xcode Signaturmaterial beim Entwicklerportal anfordern oder aktualisieren soll, den letzten Schritt als `./Scripts/archive-store.sh --export --allow-provisioning-updates` ausführen. Ein bereits vorhandenes Exportverzeichnis zuvor sichern und verschieben.

Das Skript prüft die Paketsignatur und lädt nichts hoch. Vor der Übertragung das Ergebnis für [TestFlight](https://developer.apple.com/videos/play/wwdc2021/10170/) auf das passende eingebettete Verteilungsprofil, App-ID, Team-ID und Sandbox prüfen. Das signierte Paket separat mit Transporter übertragen und die Verarbeitung in App Store Connect prüfen.

## Alternativer Paketweg mit manueller Signatur

Für die [manuelle Signatur](https://developer.apple.com/documentation/xcode/creating-distribution-signed-code-for-the-mac/) werden ein Apple-Distribution-Zertifikat und ein Mac-Installer-Distribution-Zertifikat mit privaten Schlüsseln im lokalen Schlüsselbund benötigt. Ein Mac-App-Store-Verteilungsprofil für diese App und das Signaturzertifikat erstellen. Das Profil außerhalb des Repositorys ablegen.

Version und Buildnummer in `Configuration/Info.plist` vor einem neuen Upload prüfen und die Buildnummer erhöhen. Die Beispielwerte durch die vollständigen Zertifikatsnamen und den Profilpfad ersetzen.

```bash
KLARZEILE_STORE_PROFILE="/Pfad/Klarzeile.provisionprofile" \
KLARZEILE_STORE_IDENTITY="Apple Distribution: Name (TEAMID)" \
KLARZEILE_INSTALLER_IDENTITY="3rd Party Mac Developer Installer: Name (TEAMID)" \
make store-package
```

Das Skript prüft die Profilzuordnung, signiert eine Kopie der App und erstellt mit [productbuild](https://developer.apple.com/documentation/xcode/packaging-mac-software-for-distribution) das lokal signierte Paket `.build/store/Klarzeile-VERSION-BUILD.pkg`. Es führt keinen Upload durch. Das Paket über Transporter an App Store Connect übertragen und die Verarbeitung prüfen.

## Vor der Freigabe

- [ ] Auf einem Apple-Silicon-Mac mit frischem Benutzerkonto und über TestFlight prüfen. Mikrofon erst ablehnen, dann freigeben. Kurzbefehl, Anmeldestart, Aufnahme und Einfügen mit ⌘V testen. Es darf keine Abfrage zu Bedienungshilfen erscheinen.
- [ ] Die App erstmals ohne Netzwerk starten. Mit allen drei Whisper-Modellen und optional mit Gemma diktieren. Den Wechsel zwischen den Modellen und den Neustart prüfen. Die Testversion muss alle zur Prüfung vorgesehenen Funktionen bereits enthalten.
- [ ] Datenschutzerklärung einschließlich Betreiber und vertraulicher Kontaktmöglichkeit vervollständigen. [Datenschutzlink](PRIVACY.md) im Browser ohne Anmeldung und in der App prüfen. Für App Store Connect die Datenangaben, das [Privacy-Manifest](Configuration/PrivacyInfo.xcprivacy) und die eingebundenen Pakete anhand des finalen Builds abgleichen.
- [ ] Support-URL, Screenshots der Store-Version, Beschreibung, Altersfreigabe, Exportfragen und Rechte an Modellen und Lizenzen prüfen. In den Review-Hinweisen Menüleiste, mitgelieferte Modelle, optionale Textverbesserung und manuelles Einfügen erklären. Maßgeblich sind [Apples Prüfrichtlinien](https://developer.apple.com/app-store/review/guidelines/), insbesondere 2.4.5 und 5.1.1.
