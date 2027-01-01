# Klarzeile

[![CI](https://github.com/MariusH-Dev/Klarzeile/actions/workflows/ci.yml/badge.svg?branch=main)](https://github.com/MariusH-Dev/Klarzeile/actions/workflows/ci.yml)

Klarzeile ist eine Menüleisten-App für lokale Spracheingabe auf Apple-Silicon-Macs. Starte die Aufnahme mit **⇧⌘Leertaste**, sprich deinen Text und drücke die Kombination erneut. Whisper transkribiert das Diktat. Optional korrigiert Gemma 4 E2B Grammatik, Füllwörter und Selbstkorrekturen.

| Funktion | Direktversion | Mac-App-Store-Build |
| --- | --- | --- |
| Lokale Transkription und Textverbesserung | Ja | Ja |
| Kopie in die lokale Zwischenablage | Ja | Ja |
| Einfügen in das aktive Feld | Optional per Bedienungshilfen | Manuell mit ⌘V |
| App Sandbox | Aus | An |

Die Store-Variante ist für Tests vorgesehen. [Hinweise zur Einreichung](STORE.md) und [CI und Direktverteilung](RELEASING.md) beschreiben die separaten Schritte für die Veröffentlichung.

## iPhone

Die [iPhone-App](iOS/README.md) ab iOS 17 nutzt dieselbe lokale Whisper-Verarbeitung. Tiny und Small stehen zur Auswahl. Du kannst bis zu drei Minuten aufnehmen, das Ergebnis bearbeiten, auf dem Gerät kopieren oder teilen. [Hilfe und Kontakt](SUPPORT.md)

## Auf dem Mac bauen und starten

Vorausgesetzt werden macOS 15 oder neuer, Apple Silicon, vollständiges Xcode mit Swift 6.3 oder neuer und die Metal-Toolchain. Bei Bedarf installierst du diese einmalig mit `xcodebuild -downloadComponent MetalToolchain`. Für Gemma empfehlen wir 16 GB Arbeitsspeicher.

```bash
make test
make app
open .build/Klarzeile.app
```

Für die Sandbox-Variante verwende `make store` (beim ersten Build rund 4,8 GB für Modelle und Sprachdateien) und öffne `.build/store/Klarzeile.app`. Starte jeweils nur eine Variante. Beide verwenden dieselbe Bundle-ID und denselben Standardkurzbefehl.

Das Build-Skript verpackt die MLX-Metal-Shader und Lizenztexte im App-Bundle. Es nutzt eine lokale Apple-Development-Identität, sofern vorhanden. Mit `KLARZEILE_SIGNING_IDENTITY=- make app` wählst du eine Ad-hoc-Signatur. Dann musst du nach einem Neubau eventuell die Bedienungshilfen erneut freigeben.

## Einrichten

Die App-Store-Versionen enthalten die Modelle ab Build 3. Auch der erste Start funktioniert offline. Die folgenden Downloads betreffen nur die Mac-Direktversion.

1. Wähle Whisper Tiny, Small oder Large v3 Turbo aus. In der Direktversion lädst du das gewählte Modell einmalig. Die Sprache kann automatisch erkannt oder auf Deutsch, Englisch, Französisch oder Spanisch festgelegt werden.
2. Aktiviere bei Bedarf Enhance mit Gemma 4. In der Direktversion bestätigst du dafür einmalig den Download von ca. 3,6 GB. Anschließend lädt Gemma bei jedem Start lokal. Das erste Diktat wartet bei Bedarf auf diese Vorbereitung. Während des Downloads oder bei einem Fehler bleibt das Original erhalten.
3. Erlaube den Mikrofonzugriff. Für automatisches Einfügen in der Direktversion erlaube zusätzlich die Bedienungshilfen unter **Systemeinstellungen → Datenschutz & Sicherheit**.
4. Passe bei Bedarf den Kurzbefehl und den Start bei der Anmeldung in den Einstellungen an. Den letzten Text kannst du über die Menüleiste lesen, mit dem Original vergleichen, erneut kopieren oder löschen. Warte beim manuellen Einfügen auf „Kopiert“.

## Datenschutz

Klarzeile verarbeitet Audio im Arbeitsspeicher und behält auf dem Mac nur das letzte erfolgreiche Diktat. Nach einem Fehler bleibt die Aufnahme dort für einen erneuten Versuch höchstens zwei Minuten verfügbar. Die App überträgt keine Diktate an einen KI-Dienst. Nur die Mac-Direktversion braucht für Modelldownloads eine Internetverbindung. Jedes Diktat ersetzt den Inhalt der Zwischenablage auf diesem Mac. Andere lokale Apps können diesen Inhalt lesen. Details zu Speicherorten und zum Löschen stehen in der [Datenschutzerklärung](PRIVACY.md).

## Tests und Sicherheit

`make test` benötigt keine Sprachmodelle. Mit `make test-gemma` kannst du nach der Installation von Gemma in der Direktversion einen echten Kaltstart mit zwei kurzen Testdiktaten prüfen. Dieser Test lädt kein Modell herunter.

Für Änderungen an `main` sind ein aktueller Pull Request und die erfolgreichen Prüfungen **Gitleaks** und **macOS** erforderlich. [Sicherheitsprobleme vertraulich melden](SECURITY.md).

© 2026 Klarzeile. Alle Rechte vorbehalten. Für die eingebundenen Abhängigkeiten gelten die jeweiligen Lizenzen.
