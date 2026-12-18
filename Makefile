SHELL := /bin/bash
SIMULATOR ?= iPhone 18 Pro
PROJECT := HealthSync.xcodeproj
RESOLVED := $(PROJECT)/project.xcworkspace/xcshareddata/swiftpm/Package.resolved

.DEFAULT_GOAL := project
.PHONY: project test test-ios test-device lint

project:
	@xcodegen generate --quiet
	@mkdir -p "$(dir $(RESOLVED))"
	@cp Config/Package.resolved "$(RESOLVED)"

test: test-device test-ios

test-device:
	python3 -B scripts/test_device.py

test-ios: project
	xcodebuild -project "$(PROJECT)" -scheme HealthSync \
		-destination "platform=iOS Simulator,name=$(SIMULATOR)" \
		-derivedDataPath "$(CURDIR)/build/DD" \
		-clonedSourcePackagesDirPath "$(CURDIR)/build/Packages" \
		-disableAutomaticPackageResolution -parallel-testing-enabled NO test

lint:
	xcrun swift-format lint --recursive --strict HealthSync HealthSyncTests
	plutil -lint HealthSync/Info.plist HealthSync/HealthSync.entitlements HealthSync/Resources/*.lproj/*.strings
