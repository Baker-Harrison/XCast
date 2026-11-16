.PHONY: build app run test lint check install clean

build:
	swift build

test:
	swift test

lint:
	swift test --filter ArchitectureTests

check: lint build test

app:
	scripts/build-app.sh

run: app
	open build/XCast.app

install: app
	-osascript -e 'tell application "XCast" to quit'
	-pkill -x XCast
	rm -rf /Applications/XCast.app
	cp -R build/XCast.app /Applications/XCast.app
	open /Applications/XCast.app

clean:
	rm -rf .build build
