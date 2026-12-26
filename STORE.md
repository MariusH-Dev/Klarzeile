# Klarzeile für den Mac App Store

## Lokale Prüfung

```bash
make test
swift test -Xswiftc -DKLARZEILE_STORE
make store
open .build/store/Klarzeile.app
```

Die [App Sandbox](https://developer.apple.com/documentation/security/protecting-user-data-with-app-sandbox) schränkt die Steuerung anderer Apps ein. Der Store-Build lässt die Bedienungshilfen und simulierte Tastendrücke beim Kompilieren weg. Er kopiert das fertige Diktat auf diesem Mac in die Zwischenablage. Mit ⌘V fügt der Nutzer es selbst ein. Die [Direktversion](RELEASING.md) unterstützt zusätzlich automatisches Einfügen.

Beide Varianten verwenden `dev.marius.klarzeile`. Teste sie einzeln, damit Kurzbefehle und Anmeldeobjekte eindeutig bleiben. Der Store-Build verwendet einen eigenen Sandbox-Container für seine Modelle. Die lokale Testsignatur reicht für den Upload nicht aus.

## Signiertes Paket

Im Apple-Developer-Konto die Bundle-ID registrieren und einen passenden macOS-Eintrag in App Store Connect anlegen. Für die [manuelle Signatur](https://developer.apple.com/documentation/xcode/creating-distribution-signed-code-for-the-mac/) werden ein Apple-Distribution-Zertifikat und ein Mac-Installer-Distribution-Zertifikat mit privaten Schlüsseln im lokalen Schlüsselbund benötigt. Für [TestFlight](https://developer.apple.com/videos/play/wwdc2021/10170/) ein Mac-App-Store-Verteilungsprofil für diese App und das Signaturzertifikat erstellen. Das Profil außerhalb des Repositorys ablegen.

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
- [ ] Whisper und optional Gemma vollständig laden, offline neu starten und ein Diktat sofort nach dem Start prüfen. Downloadabbruch, erneuten Versuch und beschädigten Modellcache testen. Die Testversion muss alle zur Prüfung vorgesehenen Funktionen bereits enthalten.
- [ ] Datenschutzerklärung einschließlich Betreiber und vertraulicher Kontaktmöglichkeit vervollständigen. [Datenschutzlink](PRIVACY.md) im Browser ohne Anmeldung und in der App prüfen. Für App Store Connect die Datenangaben, das [Privacy-Manifest](Configuration/PrivacyInfo.xcprivacy) und die eingebundenen Pakete anhand des finalen Builds abgleichen.
- [ ] Support-URL, Screenshots der Store-Version, Beschreibung, Altersfreigabe, Exportfragen und Rechte an Modellen und Lizenzen prüfen. In den Review-Hinweisen Menüleiste, erforderlichen Modelldownload, optionale Textverbesserung und manuelles Einfügen erklären. Maßgeblich sind [Apples Prüfrichtlinien](https://developer.apple.com/app-store/review/guidelines/), insbesondere 2.4.5 und 5.1.1.
