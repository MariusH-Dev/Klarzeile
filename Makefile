.PHONY: app debug test clean

app:
	./Scripts/build-app.sh release

debug:
	./Scripts/build-app.sh debug

test:
	swift test

clean:
	swift package clean
