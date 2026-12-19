APP = build/Order My Finder.app

.PHONY: build test app run clean icon screens

build:
	swift build

test:
	swift test

# Builds the release binary and wraps it into a double-clickable app, signed for this Mac only.
app:
	swift build -c release --product OrderMyFinderApp
	rm -rf "$(APP)"
	mkdir -p "$(APP)/Contents/MacOS" "$(APP)/Contents/Resources"
	cp "$$(swift build -c release --show-bin-path)/OrderMyFinderApp" "$(APP)/Contents/MacOS/OrderMyFinder"
	cp scripts/Info.plist "$(APP)/Contents/Info.plist"
	iconutil -c icns design/AppIcon.iconset -o "$(APP)/Contents/Resources/AppIcon.icns"
	codesign --force --sign - "$(APP)"
	@echo "Built $(APP)"

run: app
	open "$(APP)"

# Redraws design/logo.svg, design/logo.png and the iconset (needs: pip install playwright pillow).
icon:
	python3 design/gen_icon.py

# Redraws the pictures in docs/ from the app's own screens, over the synthetic desktop the tests use.
screens:
	swift run OrderMyFinderApp --screenshots Tests/OrderMyFinderCoreTests/Fixtures/messy-desktop.json build/screens
	python3 scripts/frame_screens.py build/screens docs

clean:
	rm -rf .build build
