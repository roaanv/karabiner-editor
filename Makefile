DERIVED := .build
APP := $(DERIVED)/Build/Products/Debug/KaraRope.app

setup:
	xcodegen generate

build: setup
	xcodebuild -scheme KaraRope -configuration Debug -derivedDataPath $(DERIVED) build

run: build
	open $(APP)

test: setup
	xcodebuild -scheme KaraRope -destination 'platform=macOS' -derivedDataPath $(DERIVED) test

deploy: setup
	xcodebuild -scheme KaraRope -configuration Release -derivedDataPath $(DERIVED) build
	ditto $(DERIVED)/Build/Products/Release/KaraRope.app /Applications/KaraRope.app

.PHONY: setup build run test deploy
