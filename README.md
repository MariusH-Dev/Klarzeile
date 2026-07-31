# Klarzeile

Klarzeile ist eine native macOS-Menüleisten-App für private Spracheingabe auf Apple-Silicon-Macs. **Saubere Transkripte. Auf deinem Mac.** Audio und Transkripte werden lokal verarbeitet und direkt in das aktive Textfeld eingefügt.

## Aktueller Funktionsumfang

- frei konfigurierbarer globaler Kurzbefehl zum Starten und Beenden
- schwebendes Aufnahme-HUD mit Live-Wellenform
- reine In-Memory-Audioaufnahme; es werden keine Audiodateien angelegt
- lokale Whisper-Transkription über WhisperKit und Core ML
- automatische Texteinfügung über die macOS-Bedienungshilfen
- jedes fertige Transkript bleibt zusätzlich im Clipboard verfügbar
- Tiny, Small und Large v3 Turbo als auswählbare Modelle
- optionales lokales Enhance mit Gemma 4 E2B: Grammatik, Füllwörter und Selbstkorrekturen
- automatische Spracherkennung sowie Deutsch, Englisch, Französisch und Spanisch
- lokaler Verlauf der letzten zehn Diktate nur für die laufende App-Sitzung
- geführtes Onboarding für Modellwahl, Enhance und Berechtigungen
- native Einstellungen für Modelle, Sprache und Berechtigungen
- optionaler automatischer Start bei der macOS-Anmeldung mit Modellvorbereitung

## Datenschutzgrenze

Klarzeile enthält keine Accounts, Telemetrie, Analytics oder Cloud-API. Audio wird ausschließlich im Arbeitsspeicher verarbeitet.

Eine Netzwerkverbindung wird nur benötigt, wenn der Benutzer in der App ausdrücklich ein Whisper- oder Gemma-Modell einmalig lädt. Die Modelle werden anschließend unter `~/Library/Application Support/Klarzeile/Models` gespeichert. Aufnahme, Transkription, Textverbesserung und Einfügen erfolgen ohne Cloud-API.

## Voraussetzungen

- Apple Silicon (`arm64`)
- macOS 15 oder neuer
- Xcode 26 oder neuer
- Xcodes Metal Toolchain (einmalig mit `xcodebuild -downloadComponent MetalToolchain` installieren)
- 16 GB Arbeitsspeicher empfohlen, wenn Gemma 4 Enhance genutzt wird

## Bauen und starten

```bash
make app
open .build/Klarzeile.app
```

Der Build erzeugt eine lokal signierte App unter `.build/Klarzeile.app`. Wenn im Schlüsselbund eine Apple-Development-Identität vorhanden ist, wird sie automatisch verwendet, damit die Bedienungshilfen-Freigabe auch nach erneuten Builds gültig bleibt. Alternativ kann die Identität über `KLARZEILE_SIGNING_IDENTITY` gesetzt werden; ohne passende Identität fällt der Build auf eine ad-hoc-Signatur zurück. Für eine öffentliche Verteilung sind weiterhin eine Developer-ID-Signatur und Notarisierung erforderlich.

Klarzeile wird absichtlich über `xcodebuild` paketiert: Nur Xcode kompiliert die von MLX benötigten Metal-Shader und legt sie im App-Bundle ab. Ein reines `swift build` erzeugt zwar ein Binary, aber kein vollständig lauffähiges Gemma-Enhance.

Tests:

```bash
make test
```

## Erster Start

1. Im Einrichtungsassistenten ein Whisper-Modell auswählen und einmalig laden.
2. Optional Gemma 4 Enhance aktivieren und das lokale Modell laden.
3. Mikrofonzugriff erlauben.
4. Unter **Systemeinstellungen → Datenschutz & Sicherheit → Bedienungshilfen** den Zugriff erlauben, damit Text in andere Apps eingesetzt werden kann.
5. Optional den Start bei der Anmeldung aktivieren und den globalen Kurzbefehl anpassen.
6. Ein Textfeld in einer beliebigen App fokussieren und den Kurzbefehl drücken.

## Sinnvolle nächste Ausbaustufen

- benutzerdefiniertes Wörterbuch und Snippet-Erweiterung
- frei konfigurierbarer globaler Hotkey
- Start bei Anmeldung
- Modellverwaltung mit Größen- und Speicheranzeige
- signiertes DMG, Sparkle-Updates und Notarisierung

WhisperKit wird als Swift-Package-Abhängigkeit aus dem offiziellen Open-Source-Repository von Argmax eingebunden.
