# Xcode Cloud iOS Install Option — Design

**Date:** 2026-08-29  
**Status:** Approved  
**Repo:** `flutter-cicd-installer`

## Goal

Add an **additive** installer option to scaffold the **Xcode Cloud** iOS TestFlight path into a Flutter app, without requiring the existing GHA Match/Fastlane iOS path.

Reference implementation: `forex_lot_size_calculator` / `forex_calculators` (`ios/ci_scripts`, `scripts/xcode_cloud`, `docs/xcode-cloud-ios-release.md`).

## Decisions (locked)

| Decision | Choice |
|----------|--------|
| CLI shape | Additive `-IncludeXcodeCloud` (not a new `-Platform` value) |
| ASC env vars | Default: scaffold + checklist; opt-in `-SyncXcodeCloudEnv` via ASC CI API |
| When allowed | Any `-Platform` (`Android`, `iOS`, `Both`); Xcode Cloud does **not** require Match scaffolding |
| Template strategy | Thin copy pack under `templates/ios/xcode-cloud/` |
| Dart defines | Same `dartDefineKeys` / `dartDefineValues` as GHA; empty keys ⇒ `echo '{}'` + `--dart-define-from-file` (`dancing_cactus` parity); non-empty ⇒ ASC env fail-fast |

## Non-goals

- Creating or editing the Xcode Cloud workflow in App Store Connect (product, start conditions, TestFlight post-action) via API
- Changing `deploy-ios.yml`, Fastlane Match, or Android scaffolds except shared Crashlytics template
- Auto-creating `ios-xc-v*` tags or triggering the first build (optional `trigger_build.py` may be copied for local use only)
- GitHub Actions orchestrator for Xcode Cloud secrets

## Architecture

```
install.ps1
  ├─ Platform Android / iOS / Both     → existing GHA scaffolds (unchanged rules)
  ├─ -IncludeXcodeCloud                → Invoke-ScaffoldXcodeCloudFiles
  └─ -SyncXcodeCloudEnv (optional)     → Invoke-SyncXcodeCloudEnv (Python helpers)
```

Xcode Cloud runtime (unchanged from app runbooks):

```
tag ios-xc-v* → ASC start condition → ci_post_clone.sh → ci_pre_xcodebuild.sh
  → xcodebuild archive → TestFlight post-action
```

No GitHub Actions minutes for this path. Env vars live in ASC Workflow → Environment.

## CLI

### New parameters on `install.ps1`

| Parameter | Type | Default | Behavior |
|-----------|------|---------|----------|
| `-IncludeXcodeCloud` | switch | off | Scaffold Xcode Cloud files into target |
| `-SyncXcodeCloudEnv` | switch | off | After scaffold (or alone with config), sync `dartDefineValues` to ASC workflow env |

Rules:

- `-IncludeXcodeCloud` may be used with `-Platform Android` only (Match iOS not scaffolded).
- `-IncludeXcodeCloud` with `-Platform iOS` or `Both` scaffolds **both** Match path and Xcode Cloud (parallel release prefixes).
- Target must still be a Flutter app with an `ios/` tree and `ios/Runner.xcodeproj` when `-IncludeXcodeCloud` is set (validate and fail fast if missing).
- `-SyncXcodeCloudEnv` implies the target already has (or is receiving) `scripts/xcode_cloud/sync_env_vars.py`, and requires ASC credentials + `xcodeCloud.productId` / `xcodeCloud.workflowId`.
- If `-SyncXcodeCloudEnv` is set without `-IncludeXcodeCloud` and sync scripts are missing, fail with a clear message (re-run with `-IncludeXcodeCloud` or copy scripts).
- `-WhatIf` previews scaffold writes and would-be sync without mutating ASC.
- Sync script must accept **arbitrary** dart-define key names (not only `SUPABASE_*`); update golden `sync_env_vars.py` template accordingly.

### Interactive prompts

When not using `-ConfigFile` and not `-UseDefaults`:

1. Existing platform / package prompts unchanged.
2. New: `Include Xcode Cloud iOS path? [y/N]` (unless `-IncludeXcodeCloud` already set).
3. If included and dart-define keys non-empty: remind that those names must be set in ASC Environment (or use `-SyncXcodeCloudEnv`).
4. If user wants sync: `Sync dart-defines to Xcode Cloud workflow now? [y/N]` plus product/workflow ID prompts when missing from config.

### Config JSON

```json
{
  "platform": "Both",
  "includeXcodeCloud": true,
  "syncXcodeCloudEnv": false,
  "dartDefineKeys": ["SUPABASE_URL", "SUPABASE_ANON_KEY"],
  "dartDefineValues": {
    "SUPABASE_URL": "https://….supabase.co",
    "SUPABASE_ANON_KEY": "…"
  },
  "ios": { "ascKeyId": "…", "ascIssuerId": "…", "ascKeyPath": "…" },
  "xcodeCloud": {
    "productId": "XXXXXXXX",
    "workflowId": "YYYYYYYY"
  }
}
```

- `includeXcodeCloud` / `syncXcodeCloudEnv` are optional booleans (default `false`).
- `xcodeCloud` required only when syncing.
- Reuse `ios.ascKeyId` / `ascIssuerId` / `ascKeyPath` for JWT (same as Match secret setup). Do **not** require Match password/PAT for Xcode Cloud-only installs.

## Scaffold outputs

### Files written (`Invoke-ScaffoldXcodeCloudFiles`)

| Destination | Source | Notes |
|-------------|--------|--------|
| `ios/ci_scripts/ci_post_clone.sh` | template | `FLUTTER_VERSION` from config; SPM enable + Xcode SPM `defaults delete`; `precache --ios`; `pub get`; **no** `flutter clean` |
| `ios/ci_scripts/ci_pre_xcodebuild.sh` | template | Tag `ios-xc-v*` (accept legacy `ios-xc-spm-v*`); build name/number; dart-defines block from keys; `--config-only`; embedded signing Manual→Automatic patch |
| `docs/xcode-cloud-ios-release.md` | template | Bundle ID / product label from config |
| `scripts/xcode_cloud/asc_jwt.py` | static copy | |
| `scripts/xcode_cloud/sync_env_vars.py` | static / lightly templated | Manual-hint strings use generic “workflow Environment”, not hardcoded Supabase-only if keys vary |
| `scripts/xcode_cloud/trigger_build.py` | static copy | Optional local use |
| `scripts/xcode_cloud/test_configure_signing.py` | static copy | Asserts embedded signing region in `ci_pre_xcodebuild.sh` |
| `scripts/xcode_cloud/test_crashlytics_build_phase.py` | static copy | Asserts `CI_XCODEBUILD_ACTION` before `${PUB_CACHE}` |
| `scripts/xcode_cloud/test_sync_env_vars.py` | static copy | If present in golden source |

Overwrite behavior: same as existing installer — skip if exists unless `-Force`.

Shell scripts must be written with LF and marked executable where the host allows (`git update-index --chmod=+x` documented in README; on Windows set content correctly for Xcode Cloud macOS runners).

### Dart-define templating in `ci_pre_xcodebuild.sh`

- **`dartDefineKeys` empty:** write `echo '{}' > dart_defines.json`, always pass `--dart-define-from-file`, assert `DART_DEFINES=` is present (may be empty). Matches apps like `dancing_cactus` with no compile-time secrets and Fastlane’s optional `dart_defines.json`.
- **`dartDefineKeys` non-empty:** fail if any key’s env var is empty; write `dart_defines.json` via `jq` from those env vars; pass `--dart-define-from-file`; assert `DART_DEFINES=.` (non-empty) in `Generated.xcconfig`.

Tag resolution and signing patch stay identical to the golden apps.

### Crashlytics patch (shared)

Update `templates/ios/xcode/crashlytics-upload.shellScript.pbxproj-line.txt` so the guard runs **before** any `${PUB_CACHE}` expansion:

```bash
if [ -n "${CI_XCODEBUILD_ACTION:-}" ] || [ "${SKIP_CRASHLYTICS_SYMBOL_UPLOAD:-0}" = "1" ]; then
  echo "Skipping Crashlytics symbol upload (Xcode Cloud or SKIP_CRASHLYTICS_SYMBOL_UPLOAD=1)"
  exit 0
fi
```

`Update-IosCrashlyticsScript` today skips when `SKIP_CRASHLYTICS_SYMBOL_UPLOAD` is already present. Change detection so a phase **missing** `CI_XCODEBUILD_ACTION` is still upgraded when:

- `-IncludeXcodeCloud` is set, **or**
- `-Force` is set for iOS Crashlytics patch, **or**
- new dedicated condition: template version / marker string `CI_XCODEBUILD_ACTION` absent

Preferred rule: if FlutterFire phase exists and script lacks `CI_XCODEBUILD_ACTION`, replace with the new template (idempotent). Safe for Match CI (env unset ⇒ upload still runs).

When only `-IncludeXcodeCloud` is used (no Match iOS scaffold), still run `Update-IosCrashlyticsScript` so XC archives do not hit `PUB_CACHE: unbound variable`.

## Optional ASC sync (`-SyncXcodeCloudEnv`)

1. Require `ios.ascKeyId`, `ascIssuerId`, `ascKeyPath`, `xcodeCloud.productId`, `xcodeCloud.workflowId`.
2. Require non-empty `dartDefineValues` for every `dartDefineKey` (if keys empty, no-op with message).
3. Invoke target (or installer-bundled) `scripts/xcode_cloud/sync_env_vars.py` with env:
   - `ASC_KEY_ID`, `ASC_ISSUER_ID`, `ASC_KEY_PATH`
   - `XCODE_CLOUD_PRODUCT_ID`, `XCODE_CLOUD_WORKFLOW_ID`
   - One env var per dart-define key/value
4. On failure: print checklist to set vars manually in ASC; do not fail the whole install unless user passed only sync with no scaffold (document exit code: warn vs hard fail — **hard fail** if `-SyncXcodeCloudEnv` explicitly requested).

Installer does **not** set GitHub secrets for Xcode Cloud-only env vars.

## Post-install messaging

Extend “Done. Next steps” when Xcode Cloud was included:

1. Commit scaffolded `ios/ci_scripts`, docs, `scripts/xcode_cloud`, and Crashlytics `pbxproj` change.
2. Point the operator to **both**:
   - Installer guide: `flutter-cicd-installer/docs/xcode-cloud-operator-guide.md` (full GitHub ↔ ASC connection)
   - App runbook: `<app>/docs/xcode-cloud-ios-release.md` (app-specific product / env table)
3. Summarize: connect GitHub App → workflow tag `ios-xc-v` → ASC env vars → first tag push.
4. Release: `git tag ios-xc-v1.0.0+1 && git push origin ios-xc-v1.0.0+1`.

Keep existing Android / Match iOS next steps when those platforms were scaffolded.

## Documentation deliverables (required)

The feature ships **operator documentation**, not only code scaffolds.

### A. Installer canonical guide (this repo)

**Path:** `docs/xcode-cloud-operator-guide.md`

Must cover **all** steps end-to-end:

1. Prerequisites (ASC role, GitHub admin/owner, app record, Mac/Xcode)
2. Running the installer (`-IncludeXcodeCloud`, commit/push)
3. **Connecting GitHub to Xcode Cloud** (Xcode Create Workflow → Grant Access → ASC → GitHub App install for the repo; admin-managed repo case; private package repos)
4. Verifying the link in App Store Connect
5. Workflow configuration table (Archive, TestFlight, Apple-managed signing, tag-only `ios-xc-v`, Clean off)
6. Environment variables (dart-define keys) + optional `-SyncXcodeCloudEnv`
7. First release tag, monitoring, secret rotation, rebuild/retry, caching
8. Parallel tag prefixes vs Match/GHA
9. Troubleshooting table
10. Printable end-to-end checklist

Link Apple docs: setting up Xcode Cloud, connecting to GitHub, custom build scripts.

### B. App-scaffolded runbook

**Path in target:** `docs/xcode-cloud-ios-release.md`  
**Template:** `templates/ios/xcode-cloud/docs/xcode-cloud-ios-release.md.tpl`

Same operational content as (A), with placeholders:

- `{{BUNDLE_ID}}` / product label
- `{{FLUTTER_VERSION}}`
- `{{DART_DEFINE_ENV_TABLE}}` (generated rows from `dartDefineKeys`, or a “none required” note)
- `{{DEFAULT_BRANCH}}` hint (optional; default `main` / `master` wording)

Keep app-specific Related links generic (do not require sibling-app paths).

### C. Installer README

Short section: how to enable `-IncludeXcodeCloud`, pointer to `docs/xcode-cloud-operator-guide.md`, tag row `ios-xc-v*`.

## README / examples

- Document `-IncludeXcodeCloud`, `-SyncXcodeCloudEnv`, config fields, tag table row for `ios-xc-v*`.
- Link prominently to `docs/xcode-cloud-operator-guide.md` for GitHub connection + ASC setup.
- Update `install.config.example.json` and `install.config.with-dart-defines.example.json` with optional `includeXcodeCloud` / `xcodeCloud` blocks.
- App-specific configs (e.g. `forex_lot_size_calculator`) may set `"includeXcodeCloud": true` when re-running installer; not required for this feature’s MVP.

## Tests

| Test | Asserts |
|------|---------|
| Pester: scaffold WhatIf / Force | Writes expected paths under a temp Flutter fixture |
| Pester: `ci_pre_xcodebuild` render | Empty keys ⇒ no SUPABASE fail-fast; two keys ⇒ both checked |
| Pester: Crashlytics template | `CI_XCODEBUILD_ACTION` index &lt; `${PUB_CACHE` index |
| Existing Crashlytics / Podfile / Render tests | Still pass |

## Implementation sketch (file map)

| Path | Action |
|------|--------|
| `install.ps1` | New switches; wire scaffold + sync; next-steps |
| `lib/InstallConfig.ps1` | `IncludeXcodeCloud`, `SyncXcodeCloudEnv`, `XcodeCloudProductId`, `XcodeCloudWorkflowId` |
| `lib/Read-Config.ps1` | Parse JSON + interactive prompts |
| `lib/Scaffold-Files.ps1` | `Invoke-ScaffoldXcodeCloudFiles`; call from `Invoke-ScaffoldFiles` |
| `lib/Sync-XcodeCloudEnv.ps1` | New; invoke Python sync |
| `lib/Update-IosCrashlyticsScript.ps1` | Upgrade when XC guard missing |
| `templates/ios/xcode-cloud/**` | New templates incl. expanded runbook `.tpl` |
| `docs/xcode-cloud-operator-guide.md` | Canonical GitHub ↔ ASC operator guide |
| `templates/ios/xcode/crashlytics-upload.shellScript.pbxproj-line.txt` | XC guard |
| `tests/*.Tests.ps1` | New coverage |
| `README.md` | Docs + link to operator guide |

## Risks / open follow-ups (non-blocking)

- Private ASC CI API may break; sync remains best-effort with manual fallback (already in golden `sync_env_vars.py`).
- `Package.resolved` commit remains optional Mac-side operator step (documented, not automated).
- Golden scripts currently hardcode Supabase names in some help strings; installer templates should use configured key names.

## Success criteria

1. `.\install.ps1 -TargetPath <app> -Platform Android -IncludeXcodeCloud -SkipSecrets -Force` writes XC files and patches Crashlytics without writing Match Fastlane (unless Platform includes iOS).
2. `.\install.ps1 … -Platform Both -IncludeXcodeCloud` leaves GHA Match and XC paths side by side (`ios-v*` vs `ios-xc-v*`).
3. Crashlytics guard ordering test passes; Match CI still uploads symbols when `CI_XCODEBUILD_ACTION` unset.
4. `-SyncXcodeCloudEnv` with valid ASC IDs attempts sync; on API failure, clear manual ASC instructions and non-zero exit.
5. Operator docs exist: installer `docs/xcode-cloud-operator-guide.md` covers GitHub App connection through first TestFlight; scaffolded app runbook matches that flow with app-specific placeholders.
