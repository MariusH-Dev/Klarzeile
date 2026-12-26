ifeq ($(shell xcode-select -p),/Library/Developer/CommandLineTools)
ifneq ($(wildcard /Applications/Xcode.app),)
DEVELOPER_DIR ?= /Applications/Xcode.app/Contents/Developer
export DEVELOPER_DIR
endif
endif

.PHONY: app debug test test-gemma store store-package notarized-release clean

app:
	./Scripts/build-app.sh release

debug:
	./Scripts/build-app.sh debug

test:
	swift test --disable-automatic-resolution

test-gemma:
	./Scripts/test-gemma.sh

store:
	./Scripts/build-app.sh release store

store-package:
	./Scripts/package-store.sh

notarized-release:
	./Scripts/release-app.sh

clean:
	swift package clean
