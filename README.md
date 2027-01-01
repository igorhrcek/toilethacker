# Toilet Hacker

A super high-performance, clean, and calm native **Hacker News** client for iOS 17+.

Built to match the power-user capabilities and customizability of **HACK** while replacing cluttered layouts and sprawling settings with crisp editorial typography, 120fps native performance, and four clear preference groups.

---

## Highlights

### Performance First
- **0ms Cold Start**: Local SQLite3 WAL-mode (`libsqlite3`, zero external dependencies) snapshots render your feed immediately on launch before the network refreshes.
- **Hybrid Algolia + Firebase Thread Engine**: Fetches the entire comment tree in a single Algolia HTTP request while concurrently pulling Firebase `kids` ordering and brand-new comments — loading full discussions in milliseconds without losing HN's exact ranking.
- **Flat Virtualized Comment Tree**: `CommentTreeEngine` flattens nested discussions into a linear array (`[FlatCommentRow]`) with off-main-thread HTML parsing, enabling silky 120fps ProMotion scrolling even on 1,000+ comment megathreads.
- **Zero-WebView HTML Parser**: Linear-time `HNHTMLParser` handles HN's unclosed `<p>` tags, links, italics, inline `<code>`, dedented `<pre><code>` blocks, quotes (`>`), and HTML entities without `NSAttributedString(.html)` main-thread stalls.

### Full Hacker News Account & Writing Support
- **Sign In & Sign Up**: Direct `news.ycombinator.com/login` authentication and account creation (`creating=t`), with session cookies stored strictly in Apple Keychain.
- **Submit Stories**: Post URLs, Ask HN, and Show HN with live 80-character title counting, URL validation, and auto-saved drafts.
- **Comment, Reply, Edit & Delete**: Focused reply composer with collapsible parent context, HN formatting toolbar (italic, code, quote), and auto-saved drafts.
- **Optimistic Voting & Actions**: Instant haptic feedback for Upvote/Unvote, Bookmark/Favorite, Hide, and Flag with clean rollback if the server rejects the request.

### Clean UI & Thoughtful Settings (Zero Clutter)
Instead of a chaotic wall of toggles, Settings are distilled into **4 clear groups** with a **live Appearance preview card**:
1. **Appearance** — 5 curated themes (*System*, *Light*, *Paper*, *Dark*, *OLED Black*), 6 accent palettes, 4 typography styles (*San Francisco*, *New York*, *Rounded*, *Monospace*), text size offset, row density, favicons, and subtle depth-rail colors.
2. **Reading & Gestures** — Default feed, In-App Safari / Safari Reader / External Browser, tap-to-collapse, floating prev/next root comment pill, ancestor context peek, customizable swipe gestures, and haptics.
3. **Focus & Filters** — Word-boundary-safe **Block AI Posts** toggle (no false positives on "air", "mail", "daily", etc.), Hide Read Stories, Disable Infinite Scroll (mindful pagination), tracking-parameter stripping, muted keywords/domains/users, and a quiet **Review Filtered Stories** sheet.
4. **Data & Cache** — Background thread prefetching, cache inspection & clearing, reading history, and 1-tap JSON backup/import (including HACK favorites ID arrays).

### All Feeds & Power Search
- **Primary Feeds**: Top, Best, New, Ask, Show, Jobs
- **More Feeds**: Active, Classic, Second Chance Pool, Yesterday, 100+ Points, 300+ Points
- **Instant Algolia Search**: Filter chips (Stories / Comments / Ask / Show, Relevance / Newest, 24h / Week / Month / Year) plus power-user syntax (`by:pg`, `points>200`, `@date`, `#comment`) and in-thread search.
- **Archive Snapshots**: 1-tap `archive.today` and Wayback Machine fallbacks for paywalled or dead links.

---

## Project Architecture

```text
toilet-hacker/
├── flake.nix                   # Reproducible Nix devShell (xcodegen, swiftformat, swiftlint, just, sqlite)
├── Package.swift               # Swift 6 strict-concurrency package (HNCore, HNUI, ToiletHackerCLI, Tests)
├── project.yml                 # XcodeGen specification
├── ToiletHacker.xcodeproj/     # Generated iOS 17+ Xcode project
├── App/                        # iOS @main app entry, Info.plist, Light/Dark/Tinted AppIcon assets
├── Sources/
│   ├── HNCore/                 # Networking, Auth, HTML/Page Parsers, SQLite WAL Store, Tree & Filter Engines
│   ├── HNUI/                   # Clean SwiftUI views, Theme system, ViewModels, iOS Safari/Haptics bridges
│   └── ToiletHackerCLI/        # Live HN benchmark & smoke-test CLI
└── Tests/
    ├── HNCoreTests/            # Parser, Auth/Write HTTP, SQLite, Hybrid Repository, Tree & Filter tests
    └── HNUITests/              # ViewModel, Theme, Optimistic Rollback & Search-Expansion tests
```

---

## Development

### With Nix (Recommended)
```bash
nix develop
just check      # builds Swift packages, runs full test suite, lints, and regenerates ToiletHacker.xcodeproj
just smoke      # runs live Hacker News feed & hybrid thread benchmark
```

### Running on iOS (Simulator or Device)
1. Open `ToiletHacker.xcodeproj` in Xcode 16+ (regenerate anytime with `nix develop --command xcodegen generate`).
2. Select your Apple Developer signing team under **ToiletHacker → Signing & Capabilities** (for physical devices).
3. Build & Run (`⌘R`) on any iOS 17+ iPhone or iPad simulator or device.
