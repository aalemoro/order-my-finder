APP = build/Order My Finder.app

.PHONY: build test app run clean icon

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

clean:
	rm -rf .build build
