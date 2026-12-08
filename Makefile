.PHONY: help build test perf icon app dmg run spike clean

UNIT_TESTS := DatabaseRepositoryTests|LibraryQueryTests|PlaybackControllerTests|QueueManagerTests|ScannerAndNormalizerTests|IncrementalScanTests|PlaylistAndHistoryTests|PinyinAndStatePersistenceTests|LrcParserTests|Stage3AudioEnhancementsTests|Stage4AdvancedFeaturesTests

help:
	@echo "lhqs-music Makefile targets:"
	@echo "  make build   - Build debug binary via SwiftPM"
	@echo "  make test    - Run all 25 functional unit tests"
	@echo "  make perf    - Run 10k-track & real-library performance baseline tests"
	@echo "  make icon    - Regenerate App/Resources/AppIcon.icns"
	@echo "  make app     - Build release and package dist/lhqs-music.app"
	@echo "  make dmg     - Package dist/lhqs-music.app into dist/lhqs-music.dmg"
	@echo "  make run     - Open dist/lhqs-music.app"
	@echo "  make spike   - Build Tools/SpikeCLI"
	@echo "  make clean   - Remove build and dist artifacts"

build:
	cd App && swift build

test:
	cd App && swift test --filter "$(UNIT_TESTS)"

perf:
	cd App && swift test --filter PerformanceBaselineTests

icon:
	swift scripts/generate-icon.swift App/Resources/AppIcon.icns

app:
	./scripts/package-app.sh

dmg: app
	./scripts/package-dmg.sh

run: app
	open dist/lhqs-music.app

spike:
	cd Tools/SpikeCLI && swift build

clean:
	rm -rf App/.build Tools/SpikeCLI/.build dist
