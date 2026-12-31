# Datenschutz bei Klarzeile

Klarzeile verarbeitet deine Diktate auf deinem Mac. Die App sendet weder Aufnahmen noch Transkripte an uns oder an einen AI-Dienst. Du brauchst kein Konto bei Klarzeile. Die App enthält keine Werbung, Analyse- oder Trackingdienste.

## Diktate und Zwischenablage

Du startest und beendest die Aufnahme per Kurzbefehl oder über die Menüleiste. Klarzeile verarbeitet die Audiodaten im Arbeitsspeicher und legt keine Audiodateien an. Whisper erstellt den Text. Wenn du Enhance aktivierst, überarbeitet Gemma ihn ebenfalls auf dem Mac.

Die App hält höchstens zehn Diktate einschließlich vorhandener Originalfassungen und der Aufnahmedauer im Speicher. Beim Beenden verschwindet dieser Verlauf.

Jedes fertige Transkript ersetzt den Inhalt der Zwischenablage. Klarzeile beschränkt die Kopie auf [diesen Mac](https://developer.apple.com/documentation/appkit/nspasteboard/contentsoptions/currenthostonly). Der Text kann nach dem Beenden in der Zwischenablage bleiben. Kopiere etwas anderes, um ihn dort zu ersetzen. Andere lokale Apps, etwa Zwischenablage-Manager, können eigene Kopien anlegen oder synchronisieren.

Die Direktversion kann mit deiner Erlaubnis das beim Aufnahmestart aktive Feld über die Bedienungshilfen ermitteln und das Diktat dort einfügen. In der Store-Version fügst du den Text selbst mit ⌘V ein. Was anschließend mit dem Text geschieht, hängt von der Ziel-App ab.

## Downloads und Links

Wenn du ein Modell lädst, rufen die eingebundenen Bibliotheken Modell- und Sprachdateien bei Hugging Face und dessen Auslieferungsdiensten ab. Dabei erhalten diese Dienste Verbindungsdaten wie deine IP-Adresse und die angeforderten Dateien. Die Whisper-Bibliothek kann eine auf deinem Mac konfigurierte Hugging-Face-Anmeldung oder einen eigenen Downloadserver verwenden. Für die öffentlichen Modelle ist keine Anmeldung nötig. Weitere Informationen findest du bei [Hugging Face](https://huggingface.co/privacy).

Öffnest du den Link zu dieser Erklärung in der App, ruft dein Browser die Seite bei GitHub auf. Es gelten die [Datenschutzhinweise von GitHub](https://docs.github.com/en/site-policy/privacy-policies/github-general-privacy-statement).

## Einstellungen, Berechtigungen und Löschen

- Einstellungen wie Modellwahl, Sprache, Kurzbefehl und der Einrichtungsstatus bleiben lokal gespeichert. Den Start bei der Anmeldung kannst du in den Einstellungen ausschalten.
- Unter **Systemeinstellungen → Datenschutz & Sicherheit** kannst du Klarzeile den Mikrofonzugriff und gegebenenfalls den Zugriff auf die Bedienungshilfen entziehen.
- Geladene Modelle bleiben erhalten, bis du sie löschst. Beende vorher die App. Die Direktversion verwendet `~/Library/Application Support/Klarzeile/Models`. Bei der Store-Version liegt derselbe Ordner im App-Container unter `~/Library/Containers/dev.marius.klarzeile/Data/Library/Application Support/Klarzeile/Models`. Danach musst du die Modelle zur Nutzung erneut laden.

Für allgemeine Rückfragen erreichst du das [Klarzeile-Projekt](https://github.com/MariusH-Dev/Klarzeile/issues). Beiträge dort sind öffentlich. Teile dort keine Diktate, persönlichen Angaben oder Zugangsdaten.
