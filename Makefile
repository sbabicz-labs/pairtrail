BUILD = -c release --arch arm64 --arch x86_64
APP = dist/Pairtrail.app
CONTENTS = $(APP)/Contents

.PHONY: app cli test sbom

app:
	swift build $(BUILD) --product Pairtrail
	mkdir -p $(CONTENTS)/MacOS $(CONTENTS)/Resources
	cp "$$(swift build $(BUILD) --show-bin-path)/Pairtrail" $(CONTENTS)/MacOS/
	cp Resources/Info.plist $(CONTENTS)/
	cp Resources/Pairtrail.icns $(CONTENTS)/Resources/
	codesign --force --sign - --options runtime --timestamp=none $(APP)
	codesign --verify --strict $(APP)
	test "$$($(CONTENTS)/MacOS/Pairtrail --version)" = "$$(plutil -extract CFBundleShortVersionString raw $(CONTENTS)/Info.plist)"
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

sbom: cli
	@set -eu; name="Pairtrail-$$($(CONTENTS)/MacOS/Pairtrail --version)"; \
	zip="$$name-macOS-universal.zip"; \
	/usr/bin/ditto -c -k --keepParent --norsrc --noextattr --noacl $(APP) "dist/$$zip"; \
	python3 scripts/sbom.py "dist/$$zip" > "dist/$$name.cdx.json"; \
	cp docs/how-to.mp4 dist/; \
	cd dist; \
	shasum -a 256 "$$zip" "$$name.cdx.json" how-to.mp4 > SHA256SUMS; \
	shasum -a 256 -c SHA256SUMS

test:
	swift test
	bash Tests/cli.sh "$$(swift build --show-bin-path)/Pairtrail"
