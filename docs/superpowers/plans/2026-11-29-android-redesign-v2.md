# Android Cover-led Redesign Implementation Plan

> **For agentic workers:** Use superpowers:subagent-driven-development or superpowers:executing-plans. Preserve the existing uncommitted work; do not commit, push, publish, clear data, or change the user's account or player skin.

**Goal:** Make Android music browsing, playback, and menus coherent, compact, and immediately understandable.

**Architecture:** Retain Flutter navigators, controllers, cached content, and playback behavior. Rebuild Android presentation around cover-led content, a single bounded dock, and consistent task-oriented sheets. Keep desktop and iOS behavior where the change is Android specific.

**Tech Stack:** Flutter 3.44, Dart, Provider, Android platform tools.

**Spec:** The design specification below is part of this document. The user explicitly requested direct redesign, so implementation and connected-device verification proceed without another design approval.

## Design specification

- Palette: frost `#F6F7F9`, white `#FFFFFF`, ink `#17212E`, graphite `#101317`, raised graphite `#1C2026`; preserve the saved accent, with ink blue `#315985` as the existing default.
- Type: system sans for legible Chinese; 26–28dp page title, 18–20dp section title, 14–16dp content, 11–12dp utility. Preserve text scaling and minimum 48dp targets. No new font dependency.
- Signature: compact square album artwork beside the daily recommendation, followed by visible album shelves. The artwork, rather than stacked glass shells, carries the identity.
- Layout: 20dp mobile content margins; feature approximately 176dp at standard type, album covers approximately 132dp; six library shortcuts in a 3×2 grid, real covers directly below. Profile contains account, membership, a library gateway, tools, security, and settings.
- Material: neutral surfaces, low visual noise; restrained glass on dock and true floating controls. No repeated bright rims or heavy shadows around each toolbar action.
- Navigation: Android content viewport ends above the dock so covers and captions remain whole. Dock combines mini player and three navigation destinations in one 28dp-radius surface. Primary tabs switch immediately while retaining state, focus exclusion, semantics, and ticker isolation; selection alone animates. Native predictive back and player gesture motion remain.
- Menus: mobile song overflow uses a bottom sheet even when the trigger provides an anchor. Desktop remains anchored. Song identity precedes grouped actions, close is visible, destructive actions appear last. Avoid flashing an intermediary sheet when starting a roaming scene.
- Player: clear artwork → metadata → progress → transport hierarchy; one prominent play control, no oversized surrounding transport capsule. Preserve skin, lyrics, media routes, downloads, and queue functionality.
- Accessibility: retain status-bar protection, reduced motion, high contrast / opaque fallback, keyboard and screen-reader behavior, and large-type scrolling.

## Tasks and ownership

### Task 1: Browse and account layout

**Files:** `discover_view.dart`, `library_view.dart`, `profile_view.dart`, `roaming_view.dart`; focused tests that exclusively cover those files.

**Interface:** Consume the existing controllers and `FloatingDockInsets`; root will provide zero floating inset and a physically reserved Android dock viewport. Keep root test file `home_shell_responsive_test.dart` owned by root.

- [x] Replace the giant mobile feature with compact complete artwork, adjacent metadata, and one play action. Preserve independent loading/retry/cache behavior and stable skeleton dimensions.
- [x] Make library shortcuts compact; preserve all six real routes and display a full cover row above the dock at standard phone size.
- [x] Give Android profile an account/tools purpose and one library gateway, preserving existing destinations and membership async state.
- [x] Start roaming scenes directly, with loading/failure feedback and at most one player navigation; map icons by scene meaning rather than list order.
- [x] Run discovery, library, membership, and roaming regression tests; add behavior tests only for navigation or loading changes.

### Task 2: Menu and playback hierarchy

**Files:** `song_action_menu.dart`, `queue_view.dart`, `player_view.dart`; focused tests exclusive to these behaviors. Mini player changes must be coordinated with root.

**Interface:** Root keeps shared material APIs and existing player route/lyrics motion; `MiniPlayer(integrated: true)` already exists and will be used without changing its public contract.

- [x] Correct mobile anchored menus; group sheet actions and make close/identity consistent.
- [x] Simplify player transport and more/settings navigation without dropping functions or changing saved skins.
- [x] Align queue sheet header, corners, and empty/current-item hierarchy while preserving drag and scroll interaction.
- [x] Verify mobile versus desktop menu presentation, one-tap routing, queue scrolling, and player gesture/reduced-motion regressions.

### Task 3: Shell, material, and navigation

**Files:** `app_theme.dart`, `music_glass_surface.dart`, `music_page_background.dart`, `glass.dart`, `home_shell.dart`; `mobile_shell_theme_test.dart`, `home_shell_responsive_test.dart`.

- [x] Add meaningful assertions that root content ends above dock, integrated mini player shares one surface, and only the selected Android page paints during rapid tab changes.
- [x] Replace Android primary page overlap with immediate isolated selection, retaining all navigator state and non-Android behavior.
- [x] Reserve the real Android dock height; build one frosted mini-player/navigation panel with quiet selection feedback.
- [x] Neutralize shared surfaces and Android backgrounds; simplify Android toolbar decoration while retaining immersive icon contrast.
- [x] Run shell, status, header, material, focus, and semantics checks.

### Task 4: Integration and visual verification

- [x] Export actual Flutter fixtures at light/dark, 320/390dp, landscape, large text, and desktop; inspect PNGs and revise visible layout defects.
- [x] Review new diffs for route/state/accessibility regressions with an independent agent.
- [x] Run full tests and analyzer, build debug arm64 APK, install on the authorized USB device.
- [x] Capture fresh phone screens and navigation/menu/player interaction evidence. Restore the original keep-awake setting `0` if temporarily changed.
- [x] Record concrete validation and show the user the resulting design and installed state.

## Progress

- Baseline source snapshots: `build/qa/android-redesign-v2-2026-11-29/baseline/**/*.dart.txt`.
- Read-only layout and menu audits precede implementation. Existing motion/status fixes are the baseline, not work to reset.

## Completion evidence

- Full suite: 824 passed. Analyzer: no issues. Debug arm64 APK built and installed on the connected OnePlus PYF110.
- Actual phone captures confirm home/library/profile, status and gesture insets, normal/rapid tab changes, grouped song menus and inline playlist back, direct player settings, lyrics, queue scrolling, and player drag recovery/dismissal. Saved account and animated skin retained.
- Keep-awake restored and read back as `0`; app process error filter returned 0 matching Flutter/crash lines.
- Details and artifacts: `build/qa/android-redesign-v2-2026-11-29/verification.md`.
