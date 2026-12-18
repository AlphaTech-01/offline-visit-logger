# Development Log

Issues, lints, test failures, and design adjustments encountered while building `offline-visit-logger`.

---

## 2026-12-18 — Phase 0: Agent planned React Native while Flutter scaffold was started
- **Phase:** Phase 0 (Plan)
- **Issue:** Initial plan targeted React Native / Expo while `flutter create` was started in the workspace, creating a mismatch between plan and toolchain.
- **Cause:** Prompt transition from React Native to Flutter was not locked in before planning.
- **Fix:** Stopped execution, discarded the React Native plan, and re-wrote the Phase 0 plan specifically for Flutter (Dart, `shared_preferences`, `connectivity_plus`, `uuid`, `flutter_test`).
- **What I'd check next time:** Confirm the target framework and workspace contents before running any scaffold command.

## 2026-12-18 — Phase 1: Android toolchain missing `cmdline-tools` and unaccepted licenses
- **Phase:** Phase 1 (Scaffold)
- **Issue:** `flutter doctor` flagged missing Android SDK `cmdline-tools` and unknown Android license status.
- **Cause:** Android Studio SDK Command-line Tools component had not been installed and licenses had not been accepted on this Windows machine.
- **Fix:** Installed Android SDK Command-line Tools via Android Studio SDK Tools and ran `flutter doctor --android-licenses`.
- **What I'd check next time:** Run `flutter doctor` and `flutter devices` before starting Phase 1.

## 2026-12-18 — Phase 2: Removed default `test/widget_test.dart`
- **Phase:** Phase 2 (Domain + Storage)
- **Issue:** `flutter create` generated a default `test/widget_test.dart` targeting the counter template app, which would fail once `lib/main.dart` was replaced.
- **Cause:** Default Flutter template artifact.
- **Fix:** Deleted `test/widget_test.dart` and replaced it with targeted repository, sync engine, and visit-flow widget tests.
- **What I'd check next time:** Remove template test stubs immediately during Phase 1 cleanup.

## 2026-12-18 — Phase 2: `prefer_initializing_formals` lint in `VisitRepository`
- **Phase:** Phase 2 (Domain + Storage)
- **Issue:** `flutter analyze` flagged `prefer_initializing_formals` on `_onCorruption = onCorruption` in `lib/data/visit_repository.dart`.
- **Cause:** Used an initializer list assignment instead of Dart's initializing formal `{this._onCorruption}`.
- **Fix:** Updated the `SharedPreferencesVisitRepository` constructor to use `{this._onCorruption}`.
- **What I'd check next time:** Use initializing formals directly for optional private named parameters under Dart 3.12 / `flutter_lints` 6.

## 2026-12-18 — Phase 1/2: `.vscode/changelists.json` committed accidentally
- **Phase:** Phase 1 / Phase 2
- **Issue:** Editor metadata file `.vscode/changelists.json` was tracked and committed to git.
- **Cause:** `.vscode/` was not ignored in `.gitignore` prior to staging with `git add -A`.
- **Fix:** Untracked `.vscode/changelists.json` and added it to `.gitignore`.
- **What I'd check next time:** Review `git status` and `.gitignore` for editor folders before running `git add -A`.

## 2026-12-18 — Phase 4: `prefer_initializing_formals` lint in `VisitController`
- **Phase:** Phase 4 (UI)
- **Issue:** Lint `prefer_initializing_formals` again in `lib/state/visit_controller.dart` (same pattern as the repository).
- **Cause:** Assigned optional nullable named parameter `onSimulateOfflineChanged` to `_onSimulateOfflineChanged` manually in the initializer list.
- **Fix:** Updated the `VisitController` constructor to use initializing formal `this._onSimulateOfflineChanged`.
- **What I'd check next time:** Ask the agent to avoid assigning constructor parameters to fields manually.

## 2026-12-18 — Phase 4: Duplicate `_clock` initializer in `VisitController`
- **Phase:** Phase 4 (UI)
- **Issue:** Compile error: `_clock` initialized twice after the `prefer_initializing_formals` fix (`field_initialized_by_multiple_initializers`).
- **Cause:** Replacement text accidentally kept a second `_clock = clock ?? DateTime.now,` line below `}) :`.
- **Fix:** Removed the duplicate initializer so `_clock` has a single initializer (`_clock = clock ?? DateTime.now`).
- **What I'd check next time:** After a lint fix, run `flutter analyze` AND `flutter test` before moving on.

## 2026-12-18 — Phase 5: Gradle `buildLogic.lock` timeout and unset `JAVA_HOME`
- **Phase:** Phase 5 (Verify / Android Build)
- **Issue:** `flutter run` timed out after 6m6s waiting on `android\.gradle\noVersion\buildLogic.lock` held by `java` PID `9164`, and `.\gradlew.bat --stop` failed because `JAVA_HOME` was not set and `java` was not on `PATH`.
- **Cause:** A lingering background `java` / Gradle daemon held the build lock, and `gradlew.bat` could not locate a JDK without `JAVA_HOME`.
- **Fix:** Terminated the lingering `java` process (`Stop-Process -Force`) and removed the stale `buildLogic.lock` file.
- **What I'd check next time:** Configure `JAVA_HOME` (e.g., to Android Studio's JBR / JDK 17) so `gradlew.bat --stop` works cleanly.

## 2026-12-18 — Phase 5: `:jni:buildCMakeDebug[x86]` directory delete failure on Windows
- **Phase:** Phase 5 (Verify / Android Build)
- **Issue:** After installing NDK `28.2.13676358`, Build-Tools `36`, Android `35`/`36`, and CMake `3.22.1`, `flutter run -d KBWOX8X4EQJRSSEY` failed in `:jni:buildCMakeDebug[x86]` (`Unable to delete directory ...\build\jni\intermediates\cxx\...\obj\x86`).
- **Cause:** Windows file lock inside `build\jni` (pulled in by `connectivity_plus` -> `jni`) when Gradle attempted to clean/rebuild native CMake outputs.
- **Fix:** Stopped lingering `java`/`cmake`/`ninja` processes, deleted `build\`, and re-ran `flutter run -d KBWOX8X4EQJRSSEY`, which built and installed `app-debug.apk` in `13.8s`.
- **What I'd check next time:** Avoid placing active Gradle/CMake build directories under Desktop/OneDrive-indexed folders, or clean `build\` after fresh SDK/NDK installation.
