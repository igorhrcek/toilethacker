# Toilet Hacker developer tasks (run inside `nix develop`)

default:
    @just --list

# Run all Swift unit and integration tests
test:
    swift test

# Build Swift packages (HNCore, HNUI, and ToiletHackerCLI)
build:
    swift build

# Run a live Hacker News feed + hybrid thread benchmark
smoke: build
    .build/debug/ToiletHackerCLI --live-smoke

# Generate ToiletHacker.xcodeproj from project.yml via xcodegen
xcode:
    xcodegen generate --spec project.yml

# Build iOS app for Simulator via xcodebuild
ios-build: xcode
    xcodebuild -project ToiletHacker.xcodeproj -scheme ToiletHacker -configuration Debug -destination 'generic/platform=iOS Simulator' -derivedDataPath .build/DerivedData build

# Build iOS app for arm64 Device (Release) via xcodebuild
ios-release BUILD="": xcode
    #!/usr/bin/env bash
    set -euo pipefail
    BUILD_NUM="{{BUILD}}"
    if [ -z "$BUILD_NUM" ]; then
      BUILD_NUM=$(( $(git rev-list --count HEAD) + 10 ))
    fi
    xcodebuild -project ToiletHacker.xcodeproj -scheme ToiletHacker -configuration Release -destination 'generic/platform=iOS' CODE_SIGNING_ALLOWED=NO CURRENT_PROJECT_VERSION="$BUILD_NUM" -derivedDataPath .build/DerivedData build

# Package an unsigned versioned Release IPA for sideloading (AltStore/SideStore)
ipa:
    #!/usr/bin/env bash
    set -euo pipefail
    VERSION=$(grep 'MARKETING_VERSION:' project.yml | head -n1 | sed 's/.*"\(.*\)".*/\1/')
    BUILD=$(( $(git rev-list --count HEAD) + 10 ))
    just ios-release "$BUILD"
    OUT="ToiletHacker-v${VERSION}-b${BUILD}.ipa"
    rm -rf .build/ipa Payload && mkdir -p .build/ipa/Payload
    cp -R .build/DerivedData/Build/Products/Release-iphoneos/ToiletHacker.app .build/ipa/Payload/
    (cd .build/ipa && zip -qr "$OUT" Payload)
    echo "Built .build/ipa/$OUT"

# Plan the next release with Vesnik without changing anything
release-plan:
    vesnik plan

# Auto-bump version, update CHANGELOG.md, tag, push, publish GitHub Release via Vesnik, then build & upload IPA + copy to iCloud Drive
release *ARGS:
    #!/usr/bin/env bash
    set -euo pipefail
    vesnik release {{ARGS}}
    VERSION=$(grep 'MARKETING_VERSION:' project.yml | head -n1 | sed 's/.*"\(.*\)".*/\1/')
    BUILD=$(( $(git rev-list --count HEAD) + 10 ))
    TAG="v${VERSION}"
    CURRENT_BODY=$(gh release view "$TAG" --json body -q '.body' 2>/dev/null || true)
    if [ -f CHANGELOG.md ]; then
      UPDATED_BODY=$(CURRENT_BODY="$CURRENT_BODY" python3 -c 'import os, pathlib, re, sys; tag = sys.argv[1]; body = os.environ.get("CURRENT_BODY", "").strip(); stripped = re.sub(r"(?m)^\*\*Full Changelog\*\*:.*$", "", body).strip(); text = pathlib.Path("CHANGELOG.md").read_text(); m = re.search(rf"^## {re.escape(tag)}\b[^\n]*\n(.*?)(?=^## |\Z)", text, re.M | re.S); notes = m.group(1).strip() if m else ""; link = re.search(r"(?m)^(\*\*Full Changelog\*\*:.*)$", body); print(notes + ("\n\n" + link.group(1) if link else "") if (not stripped and notes) else "")' "$TAG")
      if [ -n "$UPDATED_BODY" ]; then
        printf '%s\n' "$UPDATED_BODY" | gh release edit "$TAG" --notes-file -
      fi
    fi
    just ipa
    OUT="ToiletHacker-v${VERSION}-b${BUILD}.ipa"
    cp ".build/ipa/$OUT" "$HOME/Library/Mobile Documents/com~apple~CloudDocs/$OUT"
    ls -lh "$HOME/Library/Mobile Documents/com~apple~CloudDocs/$OUT"
    gh release upload "$TAG" ".build/ipa/$OUT" --clobber
    echo "Published $TAG with $OUT (GitHub Release + iCloud Drive)"

# Build current version IPA and copy to iCloud Drive root without cutting a new git tag
release-icloud: ipa
    #!/usr/bin/env bash
    set -euo pipefail
    VERSION=$(grep 'MARKETING_VERSION:' project.yml | head -n1 | sed 's/.*"\(.*\)".*/\1/')
    BUILD=$(( $(git rev-list --count HEAD) + 10 ))
    OUT="ToiletHacker-v${VERSION}-b${BUILD}.ipa"
    cp ".build/ipa/$OUT" "$HOME/Library/Mobile Documents/com~apple~CloudDocs/$OUT"
    ls -lh "$HOME/Library/Mobile Documents/com~apple~CloudDocs/$OUT"

# Regenerate crisp 1024x1024 Light/Dark/Tinted iOS app icons
icons:
    python3 scripts/generate_icons.py

# Format Swift source files
format:
    swiftformat Sources Tests App AppUITests Widgets SafariExtension

# Lint Swift source files
lint:
    swiftlint lint --strict

# Full local verification (Swift build + unit tests + strict lint + iOS Simulator build)
check: build test lint ios-build
