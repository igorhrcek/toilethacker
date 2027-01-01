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
ios-release: xcode
    xcodebuild -project ToiletHacker.xcodeproj -scheme ToiletHacker -configuration Release -destination 'generic/platform=iOS' CODE_SIGNING_ALLOWED=NO -derivedDataPath .build/DerivedData build

# Package an unsigned versioned Release IPA for sideloading (AltStore/SideStore)
ipa: ios-release
    #!/usr/bin/env bash
    set -euo pipefail
    VERSION=$(grep 'MARKETING_VERSION:' project.yml | head -n1 | sed 's/.*"\(.*\)".*/\1/')
    BUILD=$(grep 'CURRENT_PROJECT_VERSION:' project.yml | head -n1 | sed 's/.*"\(.*\)".*/\1/')
    OUT="ToiletHacker-v${VERSION}-b${BUILD}.ipa"
    rm -rf .build/ipa Payload && mkdir -p .build/ipa/Payload
    cp -R .build/DerivedData/Build/Products/Release-iphoneos/ToiletHacker.app .build/ipa/Payload/
    (cd .build/ipa && zip -qr "$OUT" Payload)
    echo "Built .build/ipa/$OUT"

# Bump patch version & build number in project.yml, build versioned IPA, and copy to iCloud Drive root
release-icloud:
    #!/usr/bin/env bash
    set -euo pipefail
    python3 -c '
    import re, pathlib
    p = pathlib.Path("project.yml")
    s = p.read_text()
    m_ver = re.search(r"MARKETING_VERSION:\s*\"(\d+)\.(\d+)\.(\d+)\"", s)
    m_bld = re.search(r"CURRENT_PROJECT_VERSION:\s*\"(\d+)\"", s)
    new_ver = f"{m_ver.group(1)}.{m_ver.group(2)}.{int(m_ver.group(3)) + 1}"
    new_bld = str(int(m_bld.group(1)) + 1)
    s = re.sub(r"MARKETING_VERSION:\s*\"[^\"]+\"", f"MARKETING_VERSION: \"{new_ver}\"", s, count=1)
    s = re.sub(r"CURRENT_PROJECT_VERSION:\s*\"[^\"]+\"", f"CURRENT_PROJECT_VERSION: \"{new_bld}\"", s, count=1)
    p.write_text(s)
    print(f"Bumped to v{new_ver} (build {new_bld})")
    '
    just ipa
    VERSION=$(grep 'MARKETING_VERSION:' project.yml | head -n1 | sed 's/.*"\(.*\)".*/\1/')
    BUILD=$(grep 'CURRENT_PROJECT_VERSION:' project.yml | head -n1 | sed 's/.*"\(.*\)".*/\1/')
    OUT="ToiletHacker-v${VERSION}-b${BUILD}.ipa"
    cp ".build/ipa/$OUT" "$HOME/Library/Mobile Documents/com~apple~CloudDocs/$OUT"
    ls -lh "$HOME/Library/Mobile Documents/com~apple~CloudDocs/$OUT"

# Tag current version from project.yml, push tag, and publish a GitHub Release with notes (and IPA if built)
release-github NOTES_FILE:
    #!/usr/bin/env bash
    set -euo pipefail
    VERSION=$(grep 'MARKETING_VERSION:' project.yml | head -n1 | sed 's/.*"\(.*\)".*/\1/')
    BUILD=$(grep 'CURRENT_PROJECT_VERSION:' project.yml | head -n1 | sed 's/.*"\(.*\)".*/\1/')
    TAG="v${VERSION}"
    IPA=".build/ipa/ToiletHacker-v${VERSION}-b${BUILD}.ipa"
    git tag -a "$TAG" -m "Release $TAG (build $BUILD)"
    git push origin "$TAG"
    if [ -f "$IPA" ]; then
      gh release create "$TAG" "$IPA" --title "$TAG (Build $BUILD)" --notes-file "{{NOTES_FILE}}"
    else
      gh release create "$TAG" --title "$TAG (Build $BUILD)" --notes-file "{{NOTES_FILE}}"
    fi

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
