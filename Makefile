BUILD = -c release --arch arm64 --arch x86_64
APP = dist/Pairtrail.app
CONTENTS = $(APP)/Contents

.PHONY: app test

app:
	swift build $(BUILD) --product Pairtrail
	mkdir -p $(CONTENTS)/MacOS $(CONTENTS)/Resources
	cp "$$(swift build $(BUILD) --show-bin-path)/Pairtrail" $(CONTENTS)/MacOS/
	cp Resources/Info.plist $(CONTENTS)/
	cp Resources/Pairtrail.icns $(CONTENTS)/Resources/
	codesign --force --sign - --timestamp=none $(APP)
	codesign --verify --strict $(APP)
	lipo -verify_arch arm64 $(CONTENTS)/MacOS/Pairtrail
	lipo -verify_arch x86_64 $(CONTENTS)/MacOS/Pairtrail

test:
	swift test
