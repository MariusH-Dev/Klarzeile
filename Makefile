.PHONY: app debug test notarized-release clean

app:
	./Scripts/build-app.sh release

debug:
	./Scripts/build-app.sh debug

test:
	swift test

notarized-release:
	./Scripts/release-app.sh

clean:
	swift package clean
