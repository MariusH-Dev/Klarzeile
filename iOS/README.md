# Klarzeile für iPhone

Klarzeile nimmt kurze Diktate im Vordergrund auf und wandelt sie direkt auf dem iPhone in Text um. Die App unterstützt iOS 17 und neuer. Du kannst den Text bearbeiten, kopieren oder mit einer anderen App teilen. Eine systemweite Tastatur, automatisches Einfügen und Gemma sind auf dem iPhone nicht enthalten.

## Start mit Xcode

Für diesen Stand wurde Xcode 27.3 mit Swift 6 und WhisperKit 1.2.0 verwendet. Das [iPhone-Icon](App/AppIcon.icon) ist ein Icon-Composer-Dokument auf Basis des [Klarzeile-Motivs](../Assets/Brand). Das Projekt bindet AudioResampler, TranscriptFormatter und LocalTranscriptionService aus [Sources/WhisperLocal](../Sources/WhisperLocal) gemeinsam mit der Mac-App ein.

1. Im Wurzelverzeichnis `make models-ios` ausführen und danach [Klarzeile.xcodeproj](Klarzeile.xcodeproj) öffnen. Python 3 und curl laden auf dem Build-Mac die festgelegten Modelle und Tokenizer (rund 569 MB). Die [Prüfsummen](../Configuration/Models.lock.json) werden vor dem Einbinden kontrolliert.
2. Das Schema `Klarzeile` und einen iPhone-Simulator wählen. Für ein Gerät in „Signing & Capabilities“ das eigene Team wählen. Die automatische Signatur enthält keine feste Team-ID. Falls die Bundle-ID für das lokale Team nicht verfügbar ist, nur zum lokalen Test eine eigene verwenden.
3. Tiny ist beim ersten Start aktiv. Für mehr Genauigkeit kannst du Small auswählen. Beide Modelle sind im App-Paket enthalten. Beim ersten Öffnen kann die Optimierung etwas dauern. Nach einem Abbruch kannst du das Modell erneut wählen.
4. Über die Einstellungen eine Sprache wählen oder die automatische Erkennung einschalten. Auf „Aufnahme starten“ tippen und den Mikrofonzugriff erlauben. Die Aufnahme endet mit „Stopp und transkribieren“ oder automatisch nach drei Minuten.

## Unterbrechungen und Datenschutz

- Beim Wechsel in den Hintergrund, bei einem Anruf oder beim Wechsel des aktiven Mikrofons stoppt die Aufnahme. Falls bereits Audio vorliegt, kann es in der App transkribiert oder verworfen werden. Die App startet das Mikrofon nicht automatisch erneut.
- „Transkription abbrechen“ hält die Aufnahme für einen neuen Versuch im Arbeitsspeicher. Über die Einstellungen lässt sich vorher die Sprache ändern. „Aufnahme verwerfen“ entfernt die Aufnahme und verwirft auch verspätete Ergebnisse. Ein Abbruch kann dauern, bis der laufende Verarbeitungsschritt endet.
- Die App legt keine Audiodateien und keinen dauerhaften Diktatverlauf an. Text vor einem neuen Diktat oder dem Beenden der App sichern. „Text kopieren“ beschränkt die Kopie auf dieses iPhone. Die Zwischenablage kann den Text nach dem Beenden behalten. „Teilen“ übermittelt den Text an das gewählte Ziel.
- Die schreibgeschützten Modelle liegen im App-Paket. Die App lädt keine Modelle nach. Die Modelle werden beim Löschen der App entfernt. Die zugehörigen Lizenztexte stehen in [ModelLicenses/Shared](../Assets/ModelLicenses/Shared).
- [Datenschutzerklärung](../PRIVACY.md) und [Support](../SUPPORT.md) sind in den Einstellungen verlinkt. Lizenz- und Hinweistexte zu WhisperKit liegen unter [App](App).

## Vor TestFlight

Für den gemeinsamen App-Eintrag ist `dev.marius.klarzeile` vorgesehen. Version 0.2.0 und Build 3 sind im Projekt eingestellt. Vor der Übertragung Bundle-ID, Team, verfügbare Buildnummer und iOS-Plattform in App Store Connect abgleichen. Ein Release-Archiv mit gültiger Signatur erstellen und in Xcode validieren. Die folgenden Prüfungen gehören zum Freigabetest.

- Auf einem echten iPhone den Mikrofonzugriff ablehnen, in den Systemeinstellungen erlauben und ein erstes Diktat starten. Kurze und dreiminütige Aufnahmen mit eingebautem Mikrofon und Bluetooth-Headset testen.
- Einen Anruf, Wechsel des Eingabegeräts, Sperrbildschirm und Rückkehr in die App prüfen. Der verfügbare Teil soll erneut nutzbar sein. Nach dem Verwerfen darf kein Text erscheinen.
- Bereits vor dem ersten Start offline gehen, beide Modelle testen, die Vorbereitung abbrechen und neu starten. Defekte Sprachdateien und knappen Speicher prüfen.
- Große Schrift, VoiceOver, dunkle Darstellung, App-Umschalter, Kopieren und Teilen prüfen. Die öffentlichen Links ohne GitHub-Anmeldung öffnen.
- Das [Datenschutzmanifest](App/PrivacyInfo.xcprivacy), den Datenschutzbericht des Archivs, Abhängigkeiten und App-Store-Datenangaben abgleichen. Das Manifest enthält Gründe für app-eigene Einstellungen und Dateimetadaten im eigenen Container.
