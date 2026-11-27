PROJECT = SimpleSTT.xcodeproj
SCHEME = SimpleSTT
DERIVED = build
APP = $(DERIVED)/Build/Products/Debug/SimpleSTT.app
DESTINATION = platform=macOS,arch=arm64

.PHONY: generate build test run clean

generate:
	xcodegen generate

build: generate
	xcodebuild -project $(PROJECT) -scheme $(SCHEME) -configuration Debug -destination '$(DESTINATION)' -derivedDataPath $(DERIVED) build

test: generate
	xcodebuild -project $(PROJECT) -scheme $(SCHEME) -configuration Debug -destination '$(DESTINATION)' -derivedDataPath $(DERIVED) test

run: build
	-pkill -x SimpleSTT
	open $(APP)

clean:
	rm -rf $(DERIVED) $(PROJECT)
