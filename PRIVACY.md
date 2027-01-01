# Datenschutz bei Klarzeile

Klarzeile verarbeitet deine Diktate auf deinem Mac oder iPhone. Die App sendet weder Aufnahmen noch Transkripte an uns oder an einen KI-Dienst. Du brauchst kein Konto bei Klarzeile. Die App enthält keine Werbung, Analyse- oder Trackingdienste.

## Diktate auf dem Mac

Du startest und beendest die Aufnahme per Kurzbefehl oder über die Menüleiste. Klarzeile verarbeitet die Audiodaten im Arbeitsspeicher und legt keine Audiodateien an. Whisper erstellt den Text. Wenn du Enhance aktivierst, überarbeitet Gemma ihn ebenfalls auf dem Mac.

Nach einem Fehler oder einer Unterbrechung kann die Aufnahme für einen erneuten Versuch bis zu zwei Minuten im Arbeitsspeicher bleiben. Mit „Diktat verwerfen“ verwirfst du diesen Versuch. Die App hält nur das letzte erfolgreiche Diktat einschließlich einer vorhandenen Originalfassung und der Aufnahmedauer im Speicher. Du kannst es im Menü löschen. Beim Beenden verschwindet es.

Jedes erfolgreich kopierte Transkript ersetzt den Inhalt der Zwischenablage. Klarzeile beschränkt die Kopie auf [diesen Mac](https://developer.apple.com/documentation/appkit/nspasteboard/contentsoptions/currenthostonly). Die Direktversion kann mit deiner Erlaubnis das beim Aufnahmestart aktive Feld über die Bedienungshilfen ermitteln und das Diktat dort einfügen. In der Store-Version fügst du den Text selbst mit ⌘V ein.

## Diktate auf dem iPhone

Aufnahmen laufen im Vordergrund und enden spätestens nach drei Minuten. Klarzeile verarbeitet die Aufnahme im Arbeitsspeicher. Bei einer Unterbrechung, einem Abbruch der Verarbeitung oder einem Fehler kannst du die verfügbaren Audiodaten erneut verarbeiten oder verwerfen. Nach erfolgreicher Transkription gibt die App die Aufnahme frei. Es gibt keinen dauerhaften Diktatverlauf.

Erst wenn du „Text kopieren“ wählst, überträgt Klarzeile den Text in die lokale Zwischenablage des iPhones. Bei „Teilen“ gibst du den Text an das von dir gewählte Ziel weiter. Für die Verarbeitung durch andere Apps und Dienste gelten deren Datenschutzbestimmungen.

Auf beiden Geräten kann ein kopierter Text nach dem Löschen des Diktats oder Beenden der App in der Zwischenablage bleiben. Kopiere etwas anderes, um ihn dort zu ersetzen. Andere lokale Apps, etwa Zwischenablage-Manager, können eigene Kopien anlegen oder synchronisieren.

## Downloads und Links

Wenn du ein Modell lädst, rufen die eingebundenen Bibliotheken Modell- und Sprachdateien bei Hugging Face und dessen Auslieferungsdiensten ab. Dabei erhalten diese Dienste Verbindungsdaten wie deine IP-Adresse und die angeforderten Dateien. Auf dem Mac kann die Whisper-Bibliothek eine konfigurierte Hugging-Face-Anmeldung oder einen eigenen Downloadserver verwenden. Für die öffentlichen Modelle ist keine Anmeldung nötig. Weitere Informationen findest du bei [Hugging Face](https://huggingface.co/privacy).

Öffnest du die Links zu dieser Erklärung oder zum Support, ruft dein Browser die Seite bei GitHub auf. Es gelten die [Datenschutzhinweise von GitHub](https://docs.github.com/en/site-policy/privacy-policies/github-general-privacy-statement).

## Einstellungen, Berechtigungen und Löschen

- Einstellungen wie Modellwahl und Sprache bleiben lokal gespeichert. Auf dem Mac gehören auch Kurzbefehl und Einrichtungsstatus dazu. Den Start bei der Anmeldung kannst du dort in den Einstellungen ausschalten.
- Unter „Datenschutz & Sicherheit“ kannst du Klarzeile den Mikrofonzugriff und auf dem Mac gegebenenfalls den Zugriff auf die Bedienungshilfen entziehen.
- In den Einstellungen von Klarzeile kannst du auf dem Mac das ausgewählte Whisper-Modell und Gemma einzeln löschen. Auf dem iPhone kannst du alle Modelldateien entfernen. Die iPhone-App schließt diese Dateien vom Gerätebackup aus. Vor der nächsten Verwendung ist ein erneuter Download erforderlich.
- Die Direktversion verwendet auf dem Mac `~/Library/Application Support/Klarzeile/Models`. Bei der Store-Version liegt der Ordner unter `~/Library/Containers/dev.marius.klarzeile/Data/Library/Application Support/Klarzeile/Models`.

## Betreiber und Kontakt

Verantwortlich für Klarzeile ist Marius H. Du erreichst mich für [Support](SUPPORT.md) und Datenschutzanfragen direkt unter [clipper-filzt.4q@icloud.com](mailto:clipper-filzt.4q@icloud.com). Wenn du mir eine E-Mail schickst, verwende ich deine Adresse und die mitgeteilten Angaben zur Bearbeitung deiner Anfrage. Bitte sende keine vertraulichen Diktate, Aufnahmen oder Zugangsdaten. Beiträge in GitHub-Issues sind öffentlich.
