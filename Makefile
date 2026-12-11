.PHONY: test build icon app universal dmg run install clean

test:
	swift test

build:
	swift build

icon:
	rm -rf Assets/AppIcon.iconset
	swift scripts/generate_icon.swift Assets/AppIcon.iconset
	cp Assets/AppIcon.iconset/icon_256x256@2x.png Assets/icon-hero.png
	iconutil -c icns Assets/AppIcon.iconset -o Assets/AppIcon.icns
	rm -rf Assets/AppIcon.iconset

app:
	chmod +x scripts/bundle.sh
	./scripts/bundle.sh

universal:
	chmod +x scripts/bundle.sh
	UNIVERSAL=1 ./scripts/bundle.sh

dmg:
	chmod +x scripts/bundle.sh scripts/make_dmg.sh
	./scripts/make_dmg.sh

run: app
	pkill -x Scratchpad 2>/dev/null || true
	open dist/Scratchpad.app

install: app
	pkill -x Scratchpad 2>/dev/null || true
	rm -rf /Applications/Scratchpad.app
	cp -R dist/Scratchpad.app /Applications/Scratchpad.app
	open /Applications/Scratchpad.app

clean:
	swift package clean
	rm -rf dist
