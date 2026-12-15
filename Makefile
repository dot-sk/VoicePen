SHELL := /bin/bash

PROJECT := VoicePen.xcodeproj
SCHEME := VoicePen
DESTINATION := platform=macOS
override ISOLATED_DATA := /private/tmp/VoicePenDerivedData
DEVELOPER_DIR ?= /Applications/Xcode.app/Contents/Developer
MACOS_SDKROOT ?= $(shell DEVELOPER_DIR="$(DEVELOPER_DIR)" xcrun --sdk macosx --show-sdk-path)
CONFIGURATION ?= Debug
ISOLATED_BUILD := $(filter-out Debug,$(CONFIGURATION)) $(filter-out false 0,$(CI)) $(DERIVED_DATA)
ifneq ($(strip $(ISOLATED_BUILD)),)
XCODEBUILD_DATA = -derivedDataPath "$(DERIVED_DATA)"
XCODEBUILD_SIGNING = $(XCODEBUILD_CI_SIGNING)
endif
DERIVED_DATA ?= $(ISOLATED_DATA)
ifeq ($(strip $(DERIVED_DATA)),)
$(error DERIVED_DATA must be a non-empty path)
endif
PACKAGE_CONFIGURATION := Release
PACKAGE_DIR := $(DERIVED_DATA)/Package
PACKAGE_ZIP := $(PACKAGE_DIR)/VoicePen-macOS-unsigned.zip
APPCAST_DIR := $(DERIVED_DATA)/Appcast
APPCAST_FILE := $(APPCAST_DIR)/appcast.xml
XCODEBUILD_CI_SIGNING := CODE_SIGNING_ALLOWED=NO CODE_SIGNING_REQUIRED=NO
XCODEBUILD_RELEASE_SIZE_SETTINGS := $(if $(filter Release,$(CONFIGURATION)),CLANG_COVERAGE_MAPPING=NO,)
XCODEBUILD_OPTIONS := -project "$(PROJECT)" -scheme "$(SCHEME)" \
	-configuration "$(CONFIGURATION)" -destination "$(DESTINATION)" \
	$(XCODEBUILD_DATA) $(XCODEBUILD_RELEASE_SIZE_SETTINGS) $(XCODEBUILD_SIGNING)
CODESIGN_IDENTITY ?= -
CODESIGN_FLAGS ?= --force --deep --strict
FORMAT_PATHS := Package.swift VoicePen VoicePenTests VoicePenIntegrationTests VoicePenUITests
SWIFT_FORMAT := xcrun swift-format
LEFTHOOK ?= lefthook
SWIFTLINT ?= swiftlint
SWIFTLINT_CACHE := .swiftlint-cache
PERIPHERY ?= periphery
XCODEBUILD_FORMATTER ?= xcbeautify
OPENSPEC ?= openspec
ASR_DATASET_DIR ?= $(CURDIR)/.local/asr-quality
TEST_FILTER ?=
TEST_JOBS ?= 2
XCODEBUILD_JOBS ?= 2
INTEGRATION_TEST_ACTION ?= test
INTEGRATION_TEST_RUN ?=
UV_PYTHON := uv --native-tls run --no-project --python 3.13

.PHONY: help build package appcast prepare-release publish-release generate-app-icon format format-check lint lint-fix swiftlint swiftlint-fix dead-code install-hooks check test unit-test integration-test validate-specs run app-path clean-derived resolve-packages asr-dataset asr-review asr-export test-asr-quality

help:
	@printf "VoicePen commands:\n"
	@printf "  make build            Build the macOS app\n"
	@printf "  make package          Build a downloadable unsigned app zip\n"
	@printf "  make appcast          Generate a Sparkle appcast for PACKAGE_ZIP\n"
	@printf "  make prepare-release VERSION=1.1.0 [BUILD=42]\n"
	@printf "  make publish-release VERSION=1.1.0\n"
	@printf "  make generate-app-icon Generate AppIcon PNGs from the parametric source\n"
	@printf "  make format           Format Swift source with swift-format\n"
	@printf "  make format-check     Check Swift formatting without changing files\n"
	@printf "  make lint             Run SwiftLint checks\n"
	@printf "  make lint-fix         Auto-fix Swift formatting and SwiftLint issues\n"
	@printf "  make dead-code        Run Periphery unused-code analysis\n"
	@printf "  make install-hooks    Install Lefthook Git hooks\n"
	@printf "  make check            Run lint and unit tests\n"
	@printf "  make test             Validate specs and run non-hosted unit tests\n"
	@printf "  make unit-test        Run non-hosted unit tests only\n"
	@printf "  make test-asr-quality Run local ASR dataset tooling tests\n"
	@printf "  make asr-dataset      Prepare private long-dictation review drafts\n"
	@printf "  make asr-review       Open a loopback audio/reference review server\n"
	@printf "  make asr-export       Export manually confirmed golden examples\n"
	@printf "  make integration-test Run hosted app integration tests\n"
	@printf "  make validate-specs   Validate OpenSpec main specs\n"
	@printf "  make run              Build and launch the app\n"
	@printf "  make app-path         Print the app path for this configuration\n"
	@printf "  make resolve-packages Resolve Swift package dependencies\n"
	@printf "  make clean-derived    Remove only $(ISOLATED_DATA)\n"

build:
	@set -o pipefail; \
	DEVELOPER_DIR="$(DEVELOPER_DIR)" xcodebuild build \
		$(XCODEBUILD_OPTIONS) -jobs "$(XCODEBUILD_JOBS)" | if command -v "$(XCODEBUILD_FORMATTER)" >/dev/null 2>&1; then "$(XCODEBUILD_FORMATTER)"; else cat; fi

package:
	$(MAKE) build CONFIGURATION="$(PACKAGE_CONFIGURATION)" DERIVED_DATA="$(DERIVED_DATA)"
	@if [ "$(CODESIGN_IDENTITY)" = "-" ]; then \
		codesign --force --deep --strict --sign "$(CODESIGN_IDENTITY)" "$(DERIVED_DATA)/Build/Products/$(PACKAGE_CONFIGURATION)/VoicePen.app"; \
	else \
		codesign $(CODESIGN_FLAGS) --sign "$(CODESIGN_IDENTITY)" "$(DERIVED_DATA)/Build/Products/$(PACKAGE_CONFIGURATION)/VoicePen.app"; \
	fi
	codesign --verify --strict --deep --verbose=2 "$(DERIVED_DATA)/Build/Products/$(PACKAGE_CONFIGURATION)/VoicePen.app"
	rm -rf "$(PACKAGE_DIR)"
	mkdir -p "$(PACKAGE_DIR)"
	ditto -c -k --sequesterRsrc --keepParent "$(DERIVED_DATA)/Build/Products/$(PACKAGE_CONFIGURATION)/VoicePen.app" "$(PACKAGE_ZIP)"
	@printf "Created %s\n" "$(PACKAGE_ZIP)"

appcast:
	@test -n "$(DOWNLOAD_URL)" || (printf "Usage: make appcast DOWNLOAD_URL=https://github.com/.../VoicePen-macOS-unsigned.zip\n" >&2; exit 64)
	scripts/generate-appcast.sh "$(PACKAGE_ZIP)" "$(DOWNLOAD_URL)" "$(APPCAST_FILE)"

prepare-release:
	@test -n "$(VERSION)" || (printf "Usage: make prepare-release VERSION=1.1.0 [BUILD=42]\n" >&2; exit 64)
	@if [ -n "$(BUILD)" ]; then \
		scripts/prepare-release.sh "$(VERSION)" "$(BUILD)"; \
	else \
		scripts/prepare-release.sh "$(VERSION)"; \
	fi

publish-release:
	@test -n "$(VERSION)" || (printf "Usage: make publish-release VERSION=1.1.0\n" >&2; exit 64)
	scripts/publish-release.sh "$(VERSION)"

generate-app-icon:
	scripts/generate-app-icon.sh

format:
	@xcrun --find swift-format >/dev/null || (printf "swift-format is required. Install Xcode 16+ or run brew install swift-format.\n" >&2; exit 127)
	$(SWIFT_FORMAT) format --configuration .swift-format --recursive --parallel --in-place $(FORMAT_PATHS)

format-check:
	@xcrun --find swift-format >/dev/null || (printf "swift-format is required. Install Xcode 16+ or run brew install swift-format.\n" >&2; exit 127)
	$(SWIFT_FORMAT) lint --configuration .swift-format --recursive --parallel --strict $(FORMAT_PATHS)

lint: format-check swiftlint

lint-fix: format swiftlint-fix

swiftlint:
	@command -v "$(SWIFTLINT)" >/dev/null 2>&1 || (printf "SwiftLint is required. Install it with: brew install swiftlint\n" >&2; exit 127)
	DEVELOPER_DIR="$(DEVELOPER_DIR)" $(SWIFTLINT) lint --config .swiftlint.yml --cache-path "$(SWIFTLINT_CACHE)"

swiftlint-fix:
	@command -v "$(SWIFTLINT)" >/dev/null 2>&1 || (printf "SwiftLint is required. Install it with: brew install swiftlint\n" >&2; exit 127)
	DEVELOPER_DIR="$(DEVELOPER_DIR)" $(SWIFTLINT) lint --fix --config .swiftlint.yml --cache-path "$(SWIFTLINT_CACHE)"

dead-code:
	@command -v "$(PERIPHERY)" >/dev/null 2>&1 || (printf "Periphery is required. Install it with: brew install peripheryapp/periphery/periphery\n" >&2; exit 127)
	DEVELOPER_DIR="$(DEVELOPER_DIR)" $(PERIPHERY) scan --disable-update-check --config .periphery.yml -- \
		-destination "$(DESTINATION)" \
		$(XCODEBUILD_CI_SIGNING)

install-hooks:
	@command -v "$(LEFTHOOK)" >/dev/null 2>&1 || (printf "Lefthook is required. Install it with: brew install lefthook\n" >&2; exit 127)
	git config core.hooksPath .githooks
	$(LEFTHOOK) install --force
	@printf "Git hooks installed with Lefthook\n"

check: lint test

test: validate-specs unit-test

unit-test:
	DEVELOPER_DIR="$(DEVELOPER_DIR)" SDKROOT="$(MACOS_SDKROOT)" xcrun swift test --jobs "$(TEST_JOBS)" $(if $(TEST_FILTER),--filter "$(TEST_FILTER)",)

test-asr-quality:
	$(UV_PYTHON) -m unittest discover -s Tools/ASRQuality -p 'test_*.py'

asr-dataset:
	$(UV_PYTHON) Tools/ASRQuality/asr_dataset.py prepare --data "$(ASR_DATASET_DIR)" --min-duration 20 --count 27

asr-review:
	$(UV_PYTHON) Tools/ASRQuality/asr_dataset.py serve --data "$(ASR_DATASET_DIR)"

asr-export:
	$(UV_PYTHON) Tools/ASRQuality/asr_dataset.py export --data "$(ASR_DATASET_DIR)"

integration-test:
	@set -o pipefail; \
	DEVELOPER_DIR="$(DEVELOPER_DIR)" xcodebuild $(INTEGRATION_TEST_ACTION) \
		$(if $(INTEGRATION_TEST_RUN),-xctestrun "$(INTEGRATION_TEST_RUN)",-project "$(PROJECT)" -scheme "$(SCHEME)") \
		-destination "$(DESTINATION)" \
		-derivedDataPath "$(DERIVED_DATA)" \
		-only-testing:VoicePenIntegrationTests \
		-jobs "$(XCODEBUILD_JOBS)" \
		-parallel-testing-enabled NO \
		$(XCODEBUILD_CI_SIGNING) | if command -v "$(XCODEBUILD_FORMATTER)" >/dev/null 2>&1; then "$(XCODEBUILD_FORMATTER)"; else cat; fi

validate-specs:
	@command -v "$(OPENSPEC)" >/dev/null 2>&1 || (printf "OpenSpec is required. Install it with: npm install --global @fission-ai/openspec@1.16.0\n" >&2; exit 127)
	$(OPENSPEC) validate --specs --strict --no-interactive

APP_PATH_COMMAND = DEVELOPER_DIR="$(DEVELOPER_DIR)" xcodebuild -showBuildSettings -json $(XCODEBUILD_OPTIONS) | python3 scripts/app-path.py

app-path:
	@set -o pipefail; $(APP_PATH_COMMAND)

run: build
ifdef APP
	open "$(APP)"
else
	@set -o pipefail; app="$$($(APP_PATH_COMMAND))" && open "$$app"
endif

resolve-packages:
	DEVELOPER_DIR="$(DEVELOPER_DIR)" xcodebuild -resolvePackageDependencies \
		-project "$(PROJECT)" \
		-scheme "$(SCHEME)" $(XCODEBUILD_DATA)

clean-derived:
ifneq ($(DERIVED_DATA),$(ISOLATED_DATA))
	$(error Refusing to clean custom DERIVED_DATA)
endif
	rm -rf "$(ISOLATED_DATA)"
