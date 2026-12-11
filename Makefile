.PHONY: test build app universal dmg run install clean

test:
	swift test

build:
	swift build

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
