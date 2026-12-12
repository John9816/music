# Interaction motion implementation plan

**Goal:** Make Android touch feedback, navigation, and player dismissal respond
immediately and continue naturally when interrupted.

**Architecture:** Keep the existing screens and navigators mounted. Use one
press controller per control, retain the current visual values when a tab
transition changes destination, and hand player drag position to its route.

**Constraints:** Preserve current user edits, playback/account data, Android
predictive back, status bar adaptation, keyboard/semantics, and reduced motion.
No dependency upgrades, commits, pushes, or releases are required.

- [x] Add regression tests for held-press release, interrupted tab position,
  visual navigation direction, and bounded player drag dismissal. Run against
  the current implementation and observe failures.
- [x] Replace fixed press hold with immediate pointer feedback and a damped
  release. Keep tap activation in the gesture recognizer so scroll cancellation
  and nested controls do not trigger actions.
- [x] Retain tab positions/opacities when changing destinations, place outgoing
  content under the incoming page, and order mobile tabs by their dock position.
  Keep outgoing focus, semantics, hit testing and tickers disabled.
- [x] Make the selected navigation capsule and icon/label changes use the same
  responsive motion timing. Avoid recomputing a refractive shader while it moves.
- [x] Remove the duplicate player-dismiss translation by transferring the
  current drag offset to its route transition; retain reverse and cancel paths.
  Keep cover/lyrics layout stable throughout the horizontal transition.
- [x] Run focused motion/player/shell/status tests (111 passed), the complete
  Flutter test suite (803 passed), analyzer (no issues), and build. Review the
  focused diff and install the APK with `adb install -r`.
- [x] Check normal/rapid navigation, held presses, search/settings return,
  cover/lyrics round-trip, drag cancellation/dismissal, player reopen/close,
  and queue/system-back dismissal on the unlocked phone. Recordings and
  screenshot review are saved under `build/qa/android-motion-2026-11-29/`.
