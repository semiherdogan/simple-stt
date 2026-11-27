PROJECT = SimpleSTT.xcodeproj
SCHEME = SimpleSTT
DERIVED = build
APP = $(DERIVED)/Build/Products/Debug/SimpleSTT.app
RELEASE_APP = $(DERIVED)/Build/Products/Release/SimpleSTT.app
INSTALL_APP = /Applications/SimpleSTT.app
DESTINATION = platform=macOS,arch=arm64
# Plain assignments ignore exported environment variables; command-line overrides still apply.
VERSION =
BUILD_NUMBER =
PROCESS = SimpleSTT
QUIT_INTERVAL = 0.1
QUIT_ATTEMPTS = 50
# pkill returns once the signal is sent, so wait (bounded) until the old process is gone before open.
QUIT_APP = pkill -U $$(id -u) -x $(PROCESS) || true; attempt=0; while pgrep -U $$(id -u) -x $(PROCESS) >/dev/null && [ $$attempt -lt $(QUIT_ATTEMPTS) ]; do sleep $(QUIT_INTERVAL); attempt=$$((attempt + 1)); done

.PHONY: generate build test run clean release install icon dist check-version

# xcodebuild parallelizes on its own, and targets depend on prerequisite order.
.NOTPARALLEL:

generate:
	xcodegen generate

build: generate
	xcodebuild -project $(PROJECT) -scheme $(SCHEME) -configuration Debug -destination '$(DESTINATION)' -derivedDataPath $(DERIVED) build

test: generate
	xcodebuild -project $(PROJECT) -scheme $(SCHEME) -configuration Debug -destination '$(DESTINATION)' -derivedDataPath $(DERIVED) test

release: generate
	xcodebuild -project $(PROJECT) -scheme $(SCHEME) -configuration Release -destination '$(DESTINATION)' -derivedDataPath $(DERIVED) $(if $(VERSION),MARKETING_VERSION=$(VERSION)) $(if $(BUILD_NUMBER),CURRENT_PROJECT_VERSION=$(BUILD_NUMBER)) build

check-version:
	@test -n "$(VERSION)" || { echo "VERSION is required, e.g. make dist VERSION=0.1.0" >&2; exit 1; }

# ditto keeps the code signature and bundle metadata intact.
dist: check-version release
	codesign --verify --deep --strict '$(RELEASE_APP)'
	ditto -c -k --keepParent '$(RELEASE_APP)' '$(DERIVED)/SimpleSTT-$(VERSION).zip'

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
