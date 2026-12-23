BUILD = -c release --arch arm64 --arch x86_64
APP = dist/Pairtrail.app
CONTENTS = $(APP)/Contents

.PHONY: app cli test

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

ifeq ($(shell uname -s),Darwin)
cli: app
	ln -sfn Pairtrail.app/Contents/MacOS/Pairtrail dist/pairtrail
else
cli:
	swift build -c release --product Pairtrail
	mkdir -p dist
	cp "$$(swift build -c release --show-bin-path)/Pairtrail" dist/pairtrail
endif

test:
	swift test
	bash Tests/cli.sh "$$(swift build --show-bin-path)/Pairtrail"
