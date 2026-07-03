DERIVED := .build
APP := $(DERIVED)/Build/Products/Debug/Karabiner\ Editor.app

setup:
	xcodegen generate

build: setup
	xcodebuild -project KarabinerEditor.xcodeproj -scheme KarabinerEditor -configuration Debug -derivedDataPath $(DERIVED) build

run: build
	open $(APP)

test: setup
	xcodebuild -project KarabinerEditor.xcodeproj -scheme KarabinerEditor -destination 'platform=macOS' -derivedDataPath $(DERIVED) test

deploy: setup
	xcodebuild -project KarabinerEditor.xcodeproj -scheme KarabinerEditor -configuration Release -derivedDataPath $(DERIVED) build
	ditto $(DERIVED)/Build/Products/Release/Karabiner\ Editor.app /Applications/Karabiner\ Editor.app

.PHONY: setup build run test deploy
