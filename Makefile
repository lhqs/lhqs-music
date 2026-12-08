.PHONY: help build test perf icon app dmg run run-release spike clean

UNIT_TESTS := DatabaseRepositoryTests|LibraryQueryTests|PlaybackControllerTests|QueueManagerTests|ScannerAndNormalizerTests|IncrementalScanTests|PlaylistAndHistoryTests|PinyinAndStatePersistenceTests|LrcParserTests|Stage3AudioEnhancementsTests|Stage4AdvancedFeaturesTests

# 图标风格变体: paper(暖纸白底墨色音符) | ink(炭黑底纸白音符) | bars(声波条)
ICON_VARIANT ?= ink

help:
	@echo "lhqs-music Makefile targets:"
	@echo "  make build   - Build debug binary via SwiftPM"
	@echo "  make test    - Run all 25 functional unit tests"
	@echo "  make perf    - Run 10k-track & real-library performance baseline tests"
	@echo "  make icon    - Regenerate App/Resources/AppIcon.icns"
	@echo "  make app         - Build release and package dist/lhqs-music.app"
	@echo "  make dmg         - Package dist/lhqs-music.app into dist/lhqs-music.dmg"
	@echo "  make run         - Fast debug build, package, and open dist/lhqs-music.app"
	@echo "  make run-release - Release build, package, and open dist/lhqs-music.app"
	@echo "  make spike   - Build Tools/SpikeCLI"
	@echo "  make clean   - Remove build and dist artifacts"

build:
	cd App && swift build

test:
	cd App && swift test --filter "$(UNIT_TESTS)"

perf:
	cd App && swift test --filter PerformanceBaselineTests

icon:
	swift scripts/generate-icon.swift App/Resources/AppIcon.icns --variant $(ICON_VARIANT)

app:
	./scripts/package-app.sh

dmg: app
	./scripts/package-dmg.sh

run:
	BUILD_CONFIG=debug ./scripts/package-app.sh
	open dist/lhqs-music.app

run-release: app
	open dist/lhqs-music.app

spike:
	cd Tools/SpikeCLI && swift build

clean:
	rm -rf App/.build Tools/SpikeCLI/.build dist
