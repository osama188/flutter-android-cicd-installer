# Task 7 Report — Full regression + self-check

**Date:** 2026-08-29  
**Worktree:** `xcode-cloud-installer`

## Pester results

```
Invoke-Pester -Path tests/ -PassThru
```

| Metric | Value |
|--------|-------|
| Total | 38 |
| Passed | 38 |
| Failed | 0 |
| Skipped | 0 |
| Duration | ~7.67s |

All test files green: `Render-Template`, `InstallConfig-XcodeCloud`, `Scaffold-XcodeCloud`, `Set-GhSecrets`, `Sync-XcodeCloudEnv`, `Update-IosCrashlyticsScript`, `Update-IosPodfile`.

## Spec coverage checklist

| Requirement | Status | Evidence |
|-------------|--------|----------|
| `-IncludeXcodeCloud` additive (any `-Platform`) | ✅ | `Invoke-ScaffoldXcodeCloudFiles` + Android-only XC test; `install.ps1` merges CLI/config flag |
| `-SyncXcodeCloudEnv` opt-in | ✅ | `Invoke-SyncXcodeCloudEnv` returns 0 when false; wired in `install.ps1` |
| Platform Both + XC without breaking Match | ✅ | `Set-GhSecrets`: `$xcOnlyNoMatch` only when Platform=Android; Both+iOS keeps Match + dart-define GH secrets |
| Android-only + XC (no Match) | ✅ | Scaffold test; GH secrets skip dart-defines for Android-only XC |
| Crashlytics `CI_XCODEBUILD_ACTION` before `PUB_CACHE` | ✅ | Template + unit test; guard in `crashlytics-upload.shellScript.pbxproj-line.txt` |
| XC-only still patches Crashlytics | ✅ | `Update-IosCrashlyticsScript` invoked from scaffold; idempotent tests |
| `dartDefineKeys` empty / non-empty templating | ✅ | Shell blocks + workflow blocks + scaffold tests (0 keys vs 2 keys) |
| Sync arbitrary keys to ASC | ✅ | `sync_env_vars.py` reads comma-separated `XCODE_CLOUD_DART_DEFINE_KEYS` |
| Operator guide present | ✅ | `docs/xcode-cloud-operator-guide.md` |
| App runbook template with placeholders | ✅ | `xcode-cloud-ios-release.md.tpl`: `{{BUNDLE_ID}}`, `{{FLUTTER_VERSION}}`, `{{DEFAULT_BRANCH}}`, `{{DART_DEFINE_ENV_TABLE}}` |
| README + config examples | ✅ | CLI table, Xcode Cloud subsection, `install.config*.example.json` |
| No ASC workflow creation API | ✅ | Non-goal; manual ASC steps in operator guide |
| No GHA XC orchestrator | ✅ | XC path is ASC-only; GHA remains Match/ios-v* |
| GHA dart-define secrets not incorrectly skipped for Match+XC | ✅ | `Set-GhSecrets.Tests.ps1` Both+IncludeXcodeCloud lists `API_URL` |
| Release tags quick reference includes `ios-xc-v*` | ✅ | Added in Task 7 (was missing from bottom table) |

## Placeholder scan

No `TBD` / `TODO` in installer templates, lib, or tests. Golden Crashlytics body and signing Python copied with full content.

## Fixes applied (Task 7)

| File | Change |
|------|--------|
| `README.md` | Added `ios-xc-v*` row to **Release tags (quick reference)** table; clarified GHA iOS row label |

## Commit

```
docs(installer): add ios-xc-v* to release tags table
```

## Concerns

None blocking. CI API env sync (`sync_env_vars.py`) depends on undocumented Apple CI endpoints — operator guide documents manual fallback if JWT sync fails.

---

## Final review fixes (2026-08-29)

| Fix | File(s) | Change |
|-----|---------|--------|
| ASC keys for Android-only XC sync | `lib/Read-Config.ps1` | Prompt ASC Key ID/Issuer/`.p8` when `IncludeXcodeCloud` + sync; skip Match PAT/password on that path |
| Windows chmod docs | `README.md`, `docs/xcode-cloud-operator-guide.md` | Document `git update-index --chmod=+x` for `ci_post_clone.sh` / `ci_pre_xcodebuild.sh` |
| Strip UTF-8 BOM | `templates/ios/xcode/crashlytics-upload.shellScript.pbxproj-line.txt` | Removed BOM prefix |

**Pester:** 38/38 passed  
**Commit:** `fix(installer): collect ASC keys for XC-only sync; document chmod`
