<div align="center">

<img src="App/Assets.xcassets/AppIcon.appiconset/AppIcon-Light.png" width="112" height="112" alt="Toilet Hacker App Icon" />

# Toilet Hacker

**A blazingly fast, calm, and deeply customizable Hacker News client for iOS.**

*Built for speed, crisp native design, playful reading stats, and power-user control - without the cluttered UI or sprawling settings maze.*

![Platform: iOS 17+](https://img.shields.io/badge/iOS-17%2B-000000?style=flat-square&logo=apple&logoColor=white)
![Swift 6](https://img.shields.io/badge/Swift-6.0-F05138?style=flat-square&logo=swift&logoColor=white)
![Native iOS](https://img.shields.io/badge/Built-100%25%20Native-FF6600?style=flat-square)
![Zero Tracking](https://img.shields.io/badge/Privacy-Zero%20Telemetry-10B981?style=flat-square)
![License: PolyForm Noncommercial 1.0.0](https://img.shields.io/badge/License-PolyForm%20Noncommercial%201.0.0-6366F1?style=flat-square)

</div>

---

<div align="center">
<table>
  <tr>
    <td align="center">
      <img src="docs/screenshots/feed.png" width="250" alt="Clean editorial Hacker News feed" /><br />
      <sub><b>Editorial Feed</b></sub>
    </td>
    <td align="center">
      <img src="docs/screenshots/comments.png" width="250" alt="Nested Hacker News discussion with thin thread rails" /><br />
      <sub><b>Clean Discussions</b></sub>
    </td>
    <td align="center">
      <img src="docs/screenshots/comment-menu.png" width="250" alt="Anchored Liquid Glass comment actions menu and sticky toolbar" /><br />
      <sub><b>Anchored Actions & Sticky Bar</b></sub>
    </td>
  </tr>
</table>
<table>
  <tr>
    <td align="center">
      <img src="docs/screenshots/search.png" width="250" alt="Power Search with ergonomic filter controls and quick operators" /><br />
      <sub><b>Power Search & Filters</b></sub>
    </td>
    <td align="center">
      <img src="docs/screenshots/profile.png" width="250" alt="Profile tab with Hacker News account and Reading Stats summary" /><br />
      <sub><b>Profile & Stats Overview</b></sub>
    </td>
    <td align="center">
      <img src="docs/screenshots/stats.png" width="250" alt="Gamified Reading Stats dashboard with scroll distance, ranks, and milestones" /><br />
      <sub><b>Gamified Reading Stats</b></sub>
    </td>
  </tr>
</table>
<table>
  <tr>
    <td align="center">
      <img src="docs/screenshots/settings-overview.png" width="250" alt="Clean five-group Settings overview with iCloud Sync" /><br />
      <sub><b>Uncluttered Settings</b></sub>
    </td>
    <td align="center">
      <img src="docs/screenshots/app-icons.png" width="250" alt="Full-width App Icon picker with 9 selectable Light, Dark, and Tinted icons" /><br />
      <sub><b>9 Custom App Icons</b></sub>
    </td>
    <td align="center">
      <img src="docs/screenshots/appearance-preview.png" width="250" alt="Appearance customization with Live Preview, Story Style, surfaces, and accent colors" /><br />
      <sub><b>Live Appearance Preview</b></sub>
    </td>
  </tr>
</table>
</div>

---

## Why Toilet Hacker?

Most Hacker News apps force an uncomfortable trade-off: either stripped-down readers missing real power-user tools, or feature-packed clients buried under noisy UI and endless walls of toggles.

**Toilet Hacker** gives you both: instant cold starts, fastest-first comment loading, tactile short-pull swipe gestures, ridiculous reading stats that celebrate your doomscrolling, interactive Home Screen widgets, and deep visual customization organized into **five crystal-clear preference groups**.

---

## Highlights

### ⚡ Fast by Default
- **Instant Cold Start** - Local SQLite WAL snapshots paint your feed immediately on launch before refreshing in the background.
- **Fastest-First Thread Racing & Streaming** - Races warm Firebase (for small threads), cookie-free HN Web, and Algolia in parallel, yielding comments as soon as the fastest source arrives, cancelling redundant slow requests, preserving `[flagged]` / `[deleted]` subtrees, and persisting to SQLite off the critical path (0ms warm cache re-opens).
- **Zero-WebView Rendering** - Custom linear-time HTML parsing turns Hacker News comments, links, quotes, italics, and dedented code blocks into crisp native typography, flattened off the main thread without stalls.
- **Zero-Layout-Shift Image Preloading** - In Full Story Style, OpenGraph featured images are fetched and decoded off the main thread up to 20 stories ahead with synchronous Frame-0 cache hits so scrolling never jumps or flashes placeholders.
- **Native Short-Pull Swipes** - Smooth swipe-right (Upvote / Save) and swipe-left (Reply / Collapse to Top) actions with calibrated haptics and zero vertical scroll interference.

### 🏆 Gamified Reading Stats & Milestones
Turn every reading session into delightfully absurd metrics - available right in the **Profile** tab whether you are signed in to Hacker News or not:
- **Scroll Distance in Real Units & Funny Equivalents** - Tracks every scroll across feeds, threads, and search in metric (`cm/m/km`) or imperial (`in/ft/mi`) with a live toggle, converting your scrolling into *Toilet Paper Sheets*, *Toilet Paper Rolls*, *Bananas*, *Blue Whales*, *Football Fields*, *Eiffel Towers*, *Mount Everests*, and *Marathons*.
- **8 Progression Ranks & XP** - Level up from *Lurker* and *Front Page Regular* through *Porcelain Browser*, *Thread Diver*, *Karma Farmer*, *Stall Architect*, *Principal Doomscroller*, and *HN Legend*.
- **14 Local Counters** - Stories Read, Articles Opened, Threads Opened, Comments Collapsed (plus total replies skipped!), Upvotes Given, Comments Posted, Stories Submitted, Bookmarks Saved, Searches Run, Stories Hidden, Deepest Thread, Biggest Thread, Feed Refreshes, and Sessions (including late-night sessions between midnight and 5 AM).
- **12 Unlockable Badges, Streaks & Sharing** - Daily reading streaks, milestone progress bars, one-tap shareable stats summaries, automatic iCloud sync, and a confirmation-guarded reset.

### 💬 Crafted for Deep Discussions
- **Razor-Thin Thread Rails** - Clean color-coded nesting rails, compact reply indentation (adjustable down to 4pt), and per-comment hairline dividers.
- **Configurable Reply Depth & New Comment Highlights** - Limit default comment nesting (`Show All` or `1-5 Levels`) with inline `N more replies` rows, choose between tinted row + `NEW` badge, badge-only, or off for unread replies, and tap `N New` in the header to jump straight to new comments.
- **Anchored Liquid Glass Action Menu** - Tap `•••` on any comment for an instant pull-down menu with icons: Upvote, Save, Reply, Parent Comment peek, Author Profile, Select Text, Copy, Share, Collapse to Top, and Edit/Delete/Flag.
- **Sticky Discussion Toolbar** - As you scroll deep into a thread, one-tap **Read Article**, **Upvote**, and **Save** controls smoothly appear in the top bar so you never lose your place.
- **Half-Sheet Reply & Floating Comment Button** - Add a comment anytime from the floating glass compose button using a half-height reply sheet that keeps the thread visible above, plus instant tap-to-collapse, Collapse to Top, and in-thread search.

### ✍️ Full Hacker News Account & Writing
- **Sign In & Sign Up** directly with Hacker News - session credentials are stored strictly in Apple Keychain.
- **Submit & Participate** - Post URLs, Ask HN, and Show HN with live character limits; write, edit, and delete comments with an HN formatting toolbar and auto-saved drafts.
- **Complete Profile** - View your karma, join date, all seven HN activity feeds (Submissions, Comment Threads, Favorite Stories & Comments, Upvoted Stories & Comments, and Hidden), and your personal Reading Stats card.
- **Optimistic Interactions** - Instant tactile feedback for voting, bookmarking, hiding, and flagging with automatic rollback if a request fails.

### 🎨 Deep Customization, Zero Clutter
Five logical sections - **Appearance**, **App Icon**, **Reading & Navigation**, **Focus & Filters**, and **Data & Storage** - backed by a real-time **Live Preview**:
- **54 Reading-First Themes & Light/Dark Pairing** - 4 built-in classics (*Default Light*, *Paper*, *Default Dark*, *OLED Black*) plus all 50 iconic editor themes (*Dracula*, *Catppuccin*, *Nord*, *Tokyo Night*, *Gruvbox*, *Solarized*, *Rose Pine*, *Kanagawa*, *Monokai*, *One Dark Pro*, and more). Pick separate **Light** and **Dark** themes for Auto switching, with WCAG-calibrated body contrast, theme-matched thread rails, and optional Softer Text Contrast.
- **Any Accent Color** - 6 hand-picked palettes or a full custom color picker that themes the entire app.
- **Typography & Spacing** - 4 typefaces (*San Francisco*, *New York*, *Rounded*, *Monospace*), adjustable headline weight, and visual `+/-` controls for text scale, row padding, line spacing, and reply indent.
- **Story Styles & Featured Images** - Choose between **Compact** (dense layout with optional Small/Large favicons), **Standard** (full metadata in the feed + featured article preview image inside discussions), and **Full** (site name -> featured image -> headline in the feed and discussions).
- **Dedicated Full-Width App Icon Picker** - 9 selectable Home Screen app icons (*Code Roll*, *Dark Roll*, *Stall Hacker*, *Throne*, *The Thinker*, *Cyber Throne*, *Tile Terminal*, *Occupied Stall*, and *Classic Y*) with full Light, Dark, and iOS Tinted support, active icon preview card, and 1-tap Reset to default.
- **Configurable Safari Link Takeover** - Native Safari Web Extension for `news.ycombinator.com` with **Auto**, **Banner**, and **Off** modes, back-button loop protection, and per-type toggles (Stories & Comments, User Profiles, Feeds) right inside Safari.
- **Focus & Filters** - Word-boundary-safe **Block AI Posts** filter (zero false positives), Hide Visited Stories, mindful pagination (disable infinite scroll), muted keywords/domains/users, and 1-tap `archive.today` / Wayback Machine snapshots.
- **12 Feeds & Power Search** - Top, Best, New, Ask, Show, Jobs, Active, Classic, Second Chance Pool, Yesterday, 100+ Points, and 300+ Points, plus ergonomic Algolia search with quick filter pills (`#story`, `#comment`, `#poll`, `#ask_hn`, `#show_hn`, `#job`), `@username`, `points>=`, and `@date`.

### 🧩 Interactive Home Screen Widgets
- **Medium** (2 stories) and **Large** (6 stories) Home Screen widgets for **Top**, **Best**, **New**, **Ask HN**, and **Show HN**.
- Tap any headline on your Home Screen to jump straight into that story or discussion inside Toilet Hacker.

### 🔒 Private & Synced
- Zero analytics, zero telemetry, zero third-party SDKs.
- Automatic stripping of tracking parameters (`utm_*`, `fbclid`, `gclid`, etc.) before opening links.
- Automatic **iCloud Key-Value Sync** for your settings and reading stats across devices (so switching phones restores everything seamlessly), plus native iOS Files picker JSON backup and restore to **On My iPhone** or **iCloud Drive**.

---

## Building & Running

All developer tools (`xcodegen`, `swiftformat`, `swiftlint`, `just`, `sqlite`, `vesnik`) are bundled in [`flake.nix`](flake.nix).

```bash
# Enter the reproducible dev shell
nix develop

# Run Swift build, full unit test suite, strict lint, and iOS Simulator build
just check

# Benchmark live Hacker News thread loading speeds
.build/debug/ToiletHackerCLI --bench-threads

# Build an unsigned Release arm64 .ipa for sideloading (AltStore / SideStore)
just ipa
```

Or open `ToiletHacker.xcodeproj` directly in Xcode 16+ (regenerate anytime with `just xcode`), choose your signing team, and press **⌘R** on any iOS 17+ iPhone or iPad.

---

## License

Toilet Hacker is licensed under the [PolyForm Noncommercial License 1.0.0](LICENSE) - free to use, study, modify, and share for personal and noncommercial purposes. Commercial use requires separate permission.
