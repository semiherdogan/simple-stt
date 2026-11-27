PROJECT = SimpleSTT.xcodeproj
SCHEME = SimpleSTT
DERIVED = build
APP = $(DERIVED)/Build/Products/Debug/SimpleSTT.app
RELEASE_APP = $(DERIVED)/Build/Products/Release/SimpleSTT.app
INSTALL_APP = /Applications/SimpleSTT.app
DESTINATION = platform=macOS,arch=arm64
PROCESS = SimpleSTT
QUIT_INTERVAL = 0.1
QUIT_ATTEMPTS = 50
# pkill returns once the signal is sent, so wait (bounded) until the old process is gone before open.
QUIT_APP = pkill -U $$(id -u) -x $(PROCESS) || true; attempt=0; while pgrep -U $$(id -u) -x $(PROCESS) >/dev/null && [ $$attempt -lt $(QUIT_ATTEMPTS) ]; do sleep $(QUIT_INTERVAL); attempt=$$((attempt + 1)); done

.PHONY: generate build test run clean release install icon

generate:
	xcodegen generate

build: generate
	xcodebuild -project $(PROJECT) -scheme $(SCHEME) -configuration Debug -destination '$(DESTINATION)' -derivedDataPath $(DERIVED) build

test: generate
	xcodebuild -project $(PROJECT) -scheme $(SCHEME) -configuration Debug -destination '$(DESTINATION)' -derivedDataPath $(DERIVED) test

release: generate
	xcodebuild -project $(PROJECT) -scheme $(SCHEME) -configuration Release -destination '$(DESTINATION)' -derivedDataPath $(DERIVED) build

install: release
	$(QUIT_APP)
	rm -rf '$(INSTALL_APP)'
	ditto '$(RELEASE_APP)' '$(INSTALL_APP)'
	# Icon services cache by bundle modification time and ditto preserves the old one, so touch it.
	touch '$(INSTALL_APP)'
	open '$(INSTALL_APP)'

run: build
	$(QUIT_APP)
	open $(APP)

icon:
	swift Scripts/generate-icon.swift

clean:
	rm -rf $(DERIVED) $(PROJECT)
