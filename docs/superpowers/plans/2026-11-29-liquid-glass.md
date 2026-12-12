# DuckMusic Liquid Glass Implementation Plan

> **For agentic workers:** Use superpowers:executing-plans inline in the current session. Steps use checkbox syntax for tracking.

**Goal:** Deliver a coherent liquid glass redesign of the Android music experience and verify it on the connected phone.

**Architecture:** Reuse the installed liquid_glass_widgets 1.17.0 renderer for the floating navigation indicator. A shared MusicGlassSurface provides bounded frosted control surfaces and opaque accessibility fallbacks; grouped content uses the same rim and palette without repeated backdrop filters. Existing data, playback, routes and user preferences remain authoritative.

**Tech Stack:** Flutter 3.44.8, Dart 3.12.2, Provider, liquid_glass_widgets 1.17.0, Android ADB.

**Spec:** This document records the user-requested global liquid glass direction.

## Global Constraints

- Preserve existing user changes and account/playback state. No data clearing, commit, push, dependency upgrade or release.
- Light palette: ice #F1F5FA, pearl #FFFFFF, blue #315985, lilac #E9E5F5, ink #18263A. Dark palette: midnight #0D1421 and slate #202D43.
- System sans typography: 28px page display, 20px section, 16px body, 12px utility; support large text and 48px touch targets.
- Signature: cover-led feature with a floating glass caption, paired with a separate glass playback pill and sliding navigation lens.
- Glass belongs to controls and navigation. Song content remains clearly readable.
- Respect high contrast, disabled animations and liquid-navigation preferences. Protect Android status/cutout area exactly once.
- Run appropriate interaction tests, visual fixtures, static analysis, full suite, debug build, install and real-device checks.

## Task 1: Shared material and status protection

Files: `lib/widgets/music_glass_surface.dart`, `floating_dock_surface.dart`, `music_page_background.dart`, `glass.dart`, `sticky_top_bar.dart`; tests: `test/music_glass_surface_test.dart`, `sticky_top_bar_test.dart`.

- [x] Add regression coverage for disabling backdrop blur in high contrast and when liquid navigation is disabled.
- [x] Add `MusicGlassSurface({required Widget child, BorderRadius radius, bool blur = false, Color? tint})`; derive optional preferences through `context.watch<SettingsController?>()`.
- [x] Delegate floating docks to `MusicGlassSurface(blur: true)`; use no-blur rims for content groups.
- [x] Give shared toolbar actions a circular glass surface and update typography. Keep GAppBar's system-safe opaque background.
- [x] Only build sticky actions when `titleOpacity > .02`; preserve Android's opaque status band.
- [x] Run material and sticky-header tests.

## Task 2: Shell and discovery

Files: `home_shell.dart`, `discover_view.dart`, `roaming_view.dart`; tests: `mobile_shell_theme_test.dart`, `discover_view_test.dart`.

- [x] Replace Android's flat navigation row with a bounded `liquid.GlassContainer` sliding lens; keep the `android-music-dock`, navigation and mini-player surface keys.
- [x] Use `GlassQuality.standard` for the small lens and `minimal` under reduced motion; use opaque surfaces for high contrast or disabled glass.
- [x] Put home on MusicPageBackground. Replace compact feature card with full cover and floating caption, preserving title, artist link, play action and loading/error paths.
- [x] Run shell semantics, queue access, scrolling and daily recommendation tests.

## Task 3: Search, collection, account, playback

Files: `search_view.dart`, `library_view.dart`, `profile_view.dart`, `settings_components.dart`, `settings_view.dart`, `player_view.dart`, `app_theme.dart`.

- [x] Give search field a glass capsule and source picker a sliding-looking capsule selection; keep pinned controls and stable focus.
- [x] Group the six collection destinations into a pearl surface with distinct icon tiles; preserve their callbacks and subtitles.
- [x] Share ambient backgrounds and rimmed groups across profile/settings; accent the account identity card.
- [x] Put playback transport in a bounded glass capsule; retain cover/lyrics gestures, queue and status icon switching.
- [x] Update shared sheets/dialog radii to 28px and adaptive neutral fills.
- [x] Run search, profile, settings and player interaction tests.

## Task 4: Review and delivery

- [x] Export the existing offline visual suite in light/dark, small phone, landscape and large text.
- [x] Inspect actual images and resolve layout problems.
- [x] Run `flutter analyze --no-pub`, `flutter test --no-pub`, `flutter build apk --debug --target-platform android-arm64 --no-pub` using the established toolchain wrappers.
- [x] Request review from the existing review agent; address actionable findings.
- [x] Install with `adb install -r` into `com.music.player.debug`.
- [ ] Inspect home/search/library/profile/settings/player and initial/scrolled status bar on the connected phone after user unlocks it.
- [ ] Record final real-device evidence in `build/qa/android-liquid-glass-2026-11-29/verification.md` and deliver screenshots plus APK path.
