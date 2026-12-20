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
	@if pgrep -f '^/Applications/XCast[.]app/Contents/MacOS/XCast( |$$)' >/dev/null; then \
		osascript -e 'tell application "/Applications/XCast.app" to quit' || exit 1; \
		for attempt in $$(seq 1 100); do \
			pgrep -f '^/Applications/XCast[.]app/Contents/MacOS/XCast( |$$)' >/dev/null || exit 0; \
			sleep 0.1; \
		done; \
		echo "XCast is still running. Installation stopped."; exit 1; \
	fi
	rm -rf /Applications/XCast.app
	cp -R build/XCast.app /Applications/XCast.app
	open /Applications/XCast.app

clean:
	rm -rf .build build
