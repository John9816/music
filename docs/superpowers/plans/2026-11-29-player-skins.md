# Playback skin repair and design plan

> Execution: same-session implementation, scoped agents and independent final review. No commit, push, release or data reset.

**Goal:** Make the selected playback skin a coherent, readable full-screen music stage, and make every selectable skin load reliably.

**Evidence:** `build/qa/player-skins-2026-11-29/device/before.png` shows fireworks abruptly cut off at the top bar and song controls. Source audit found missing Nebbia modules/assets, stale late lyrics and repeated TFN initialization when opening lyrics.

**Design:** Preserve each skin's palette and visual language. Extend its atmosphere across the player, use a continuous dark scrim behind controls, and constrain only lyrics to measured safe space. White foreground remains readable. The signature is the uninterrupted animated music stage; surrounding controls stay restrained. Cover/poster arrangements retain their separate typography. Preview cards show compositions rather than generic gradient icons.

**Constraints:** Keep saved enum values, accounts, playback and device data. Keep one dynamic stage mounted when switching lyrics. Stop its work when hidden. Respect system bars, large text, reduced motion and landscape. Modify renderer sources and regenerate bundles; do not hand-edit minified output.

## Task 1 — coherent stage (root)

- [ ] Add and observe failing regression tests for one stage surviving lyrics round trips, full-screen portrait bounds and landscape control separation.
- [ ] Keep dynamic stage below the player, forward safe insets, fade its visibility, and use continuous scrims behind system UI and controls.
- [ ] Re-run player interaction and responsive tests.

## Task 2 — renderer reliability (skin_render_audit)

- [ ] Fix missing Nebbia assets/clock/strokes, unsupported-device fallback, late lyric invalidation, retry and disposal.
- [ ] Add Folia lyric insets without clipping the atmosphere; initialize layout consistently and preserve content while measuring controls.
- [ ] Add resource and renderer geometry regressions; rebuild generated assets from maintained sources.

## Task 3 — skin gallery (skin_picker_audit)

- [ ] Add preview cards, selected semantics, adaptive columns, fixed completion control and reachable frame-rate settings.
- [ ] Keep selected skin saved while sheet stays open and maintain readable theme colors.
- [ ] Test narrow screens/large text and selection behavior.

## Task 4 — review and device delivery

- [ ] Independently review diff, run related/full Flutter tests, renderer tests and analyzer.
- [ ] Build/install debug APK while preserving app data.
- [ ] Verify selected Fireworks plus all skin loading, lyrics round trip, menu selection, large text and landscape; save screenshots and logs.
- [ ] Restore selected Fireworks and any temporary device preferences. Record actual results, including remaining limitations.
