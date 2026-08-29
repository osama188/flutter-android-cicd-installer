# Xcode Cloud iOS — Operator Guide

App-specific checklist to connect **this** Flutter app’s **GitHub** repo to **Xcode Cloud**, configure the workflow, and ship TestFlight builds with tag prefix **`ios-xc-v*`**.

This path uses **Apple-managed signing** and **App Store Connect environment variables**. There is **no** GitHub Actions orchestrator for builds or secrets.


**App product / bundle ID:** `{{BUNDLE_ID}}`  
**Flutter version (ci_post_clone):** `{{FLUTTER_VERSION}}`  
**Default branch to keep `ci_scripts` on:** `{{DEFAULT_BRANCH}}`

### Workflow environment variables (this app)

{{DART_DEFINE_ENV_TABLE}}


Official Apple references:

- [Setting up your project to use Xcode Cloud](https://developer.apple.com/documentation/xcode/setting-up-your-project-to-use-xcode-cloud)
- [Connecting Xcode Cloud to GitHub](https://developer.apple.com/documentation/xcode/connecting-xcode-cloud-to-github)
- [Writing custom build scripts](https://developer.apple.com/documentation/xcode/writing-custom-build-scripts) (`ci_post_clone.sh`, `ci_pre_xcodebuild.sh`)

---

## 0. Prerequisites

| Requirement | Notes |
|-------------|--------|
| Apple Developer Program | Active membership |
| App Store Connect role | **Admin** or **App Manager**, with permission to use Xcode Cloud |
| App record | App exists in ASC (or you can create one during setup) matching the Flutter iOS bundle ID |
| GitHub access | **Organization owner**, or **admin** on the repo if not using an org |
| Mac + Xcode | Needed for first-time “Create Workflow” / grant access (ASC web can manage workflows afterward) |
| Installer scaffolds committed | `ios/ci_scripts/*.sh`, Crashlytics `CI_XCODEBUILD_ACTION` guard, optional `docs/xcode-cloud-ios-release.md` on the **default branch** Xcode Cloud will clone |

Confirm locally (optional but recommended):

```bash
cd ios
# On a Mac with Flutter:
flutter build ios --config-only --release --no-codesign
```

---

## 1. Install Xcode Cloud files into the app (installer)

From `flutter-cicd-installer`:

```powershell
.\install.ps1 -TargetPath "C:\path\to\flutter_app" `
  -Platform Both `
  -IncludeXcodeCloud `
  -ConfigFile ".\install.config….json" `
  -SkipSecrets   # or omit to set GHA secrets for Match/Android only
```

Xcode Cloud alone (no Match Fastlane):

```powershell
.\install.ps1 -TargetPath "C:\path\to\flutter_app" `
  -Platform Android `
  -IncludeXcodeCloud `
  -SkipSecrets
```

Then in the app repo:

```bash
git add ios/ci_scripts docs/xcode-cloud-ios-release.md scripts/xcode_cloud ios/Runner.xcodeproj/project.pbxproj
git commit -m "feat(ios): add Xcode Cloud TestFlight path"
git push origin HEAD
```

Scripts must be executable on the runner (`ci_post_clone.sh`, `ci_pre_xcodebuild.sh` mode `755`).

---

## 2. Connect GitHub to Xcode Cloud (one-time)

You only do this once per Apple team / GitHub account pairing (then grant the specific repo).

### 2.1 Start from Xcode (recommended)

1. On a Mac, open the Flutter iOS workspace:  
   `ios/Runner.xcworkspace` (or `Runner.xcodeproj` if no workspace).
2. Menu: **Product → Xcode Cloud → Create Workflow…**  
   (or **Report navigator → Cloud → Get Started**).
3. Select the app **product** (usually **Runner** / your bundle ID) → **Next**.
4. When prompted for source control, click **Grant Access**.
5. Browser opens **App Store Connect** → continue to GitHub.
6. On GitHub:
   - Link the GitHub account to your Apple Account if asked.
   - Install the **Xcode Cloud** GitHub App.
   - Grant access to **only this app’s repository** (not all repos unless you intend to).
7. Return to App Store Connect / Xcode until source access shows as granted.
8. Finish the first workflow wizard (you will refine settings in §3).

### 2.2 Permissions if you are not a GitHub admin

If you lack org owner / repo admin rights, an admin must complete the GitHub App install. See Apple’s [Connect Xcode Cloud to an admin-managed Git repository](https://developer.apple.com/documentation/xcode/connecting-xcode-cloud-to-a-git-repository-that-an-admin-manages).

### 2.3 Private Swift packages / extra repos

If the app depends on **private** GitHub packages, grant the Xcode Cloud GitHub App access to those repos as well (ASC → Xcode Cloud settings / additional repositories). Flutter plugin SPM deps from public GitHub usually need no extra grants.

### 2.4 Verify in App Store Connect

1. Open [App Store Connect](https://appstoreconnect.apple.com) → your app.
2. **Xcode Cloud** tab should list the product and allow creating/editing workflows.
3. Confirm the linked repository matches `git remote get-url origin`.

---

## 3. Configure the release workflow (one-time)

Create or edit a workflow (name e.g. **Default** or **TestFlight tag**):

| Setting | Required value |
|---------|----------------|
| **Product** | Your iOS app / `Runner` |
| **Environment** | Recommended macOS + Xcode versions for your Flutter pin |
| **Start condition** | **Tag changes** only — custom tag prefix **`ios-xc-v`** |
| **Start condition (disable)** | **Branch changes** and PR builds for this release workflow |
| **Actions** | **Archive** (iOS) |
| **Post-actions** | **Deploy to TestFlight** (Internal and/or External as you prefer) |
| **Signing** | **Apple-managed** / automatic signing (**not** Match manual profiles) |
| **Clean** | **Off** for routine releases (see Caching) |

### Why tag-only?

`ci_pre_xcodebuild.sh` derives version/build from an **`ios-xc-v*`** tag. Branch builds fail with `Expected ios-xc-v* tag` / `CI_GIT_REF=refs/heads/…`.

Do **not** reuse prefix `ios-v*` — that triggers GitHub Actions Match/Fastlane when that workflow is installed.

### Workflow Environment variables

**Workflow → Environment** (or Archive action environment):

| When | Variables |
|------|-----------|
| App uses dart-defines (e.g. Supabase) | One ASC env var **per** `dartDefineKeys` entry (same names as GitHub `production` secrets) |
| No dart-defines | No extra build secrets required for Flutter defines |

Optional installer sync (after product/workflow IDs are known):

```powershell
.\install.ps1 -TargetPath "…" -IncludeXcodeCloud -SyncXcodeCloudEnv -ConfigFile "…"
```

If sync fails, set variables manually in ASC. Never commit secrets to git.

### Confirm custom scripts will run

Xcode Cloud auto-runs scripts under `ios/ci_scripts/` when present on the cloned revision:

1. `ci_post_clone.sh` — Flutter install, SPM, `pub get`
2. `ci_pre_xcodebuild.sh` — version, dart-defines, `--config-only`, signing patch

Ensure those files exist on the branch/tag Xcode Cloud checks out.

---

## 4. First TestFlight release

### 4.1 Align `pubspec.yaml` version (recommended)

```yaml
version: 1.0.0+1
```

Commit and push to the default branch.

### 4.2 Create and push the Xcode Cloud tag

Format: **`ios-xc-v<major>.<minor>.<patch>+<build>`**

```bash
git tag ios-xc-v1.0.0+1
git push origin ios-xc-v1.0.0+1
```

### 4.3 What happens

1. ASC start condition matches `ios-xc-v…`
2. `ci_post_clone.sh` runs
3. `ci_pre_xcodebuild.sh` runs
4. Archive + TestFlight post-action
5. Build appears under **TestFlight** (processing may take several minutes)

Monitor: **App Store Connect → Xcode Cloud** (build log) and **TestFlight**.

No GitHub Actions run is required for this path.

---

## 5. Ongoing operations

### Secret / env rotation

1. Update values in **ASC → Xcode Cloud → [workflow] → Environment**.
2. Ship a new tag (or rebuild the same tag from ASC).

### Retry a failed build

Tags are immutable.

1. Open the failed build in ASC → Xcode Cloud → **Rebuild**.
2. If cache-related: enable **Clean** for that rebuild only, then turn Clean **off** again.

### Optional: commit `Package.resolved`

After a green Mac `flutter build ios --config-only`, commit:

`ios/Runner.xcodeproj/project.xcworkspace/xcshareddata/swiftpm/Package.resolved`

Helps SPM resolution on cold Xcode Cloud agents (`ci_post_clone` also clears Xcode “disable automatic resolution” defaults).

### Parallel release paths (if Match GHA is also installed)

| Tag prefix | System | Signing |
|------------|--------|---------|
| `android-v*` | GitHub Actions | Play upload key |
| `ios-v*` | GitHub Actions + Match | Manual Match |
| `ios-self-v*` | Self-hosted GHA + Match | Manual Match |
| `ios-xc-v*` | Xcode Cloud only | Apple-managed |

---

## 6. Caching

| Area | Do | Don’t |
|------|-----|--------|
| ASC **Clean** | Off for normal releases | On every release |
| `ci_post_clone.sh` | `precache`, `pub get` | `flutter clean`, delete `build/` |
| `ci_pre_xcodebuild.sh` | `--config-only --no-codesign` | Full archive compile here |

First build is slower (Flutter clone, SPM resolve). Later builds reuse derived data when Clean is off.

---

## 7. Troubleshooting

| Symptom | Likely cause | Action |
|---------|--------------|--------|
| Cannot grant GitHub access | Not org owner / repo admin | Have an admin install the Xcode Cloud GitHub App for the repo |
| No product / workflow in ASC | App record or Xcode Cloud not enabled | Finish Create Workflow from Xcode; confirm ASC role |
| Tag push does not start a build | Wrong start condition | Enable **Tag** prefix `ios-xc-v`; disable branch starts |
| `Expected ios-xc-v* tag` / branch ref | Branch-triggered build | Fix start conditions; push a tag |
| Fail in `ci_post_clone` | Flutter / SPM | Match Flutter version in script; check SPM defaults deletes in log |
| Fail in `ci_pre_xcodebuild` empty env | Missing ASC Environment vars | Set every dart-define key |
| Archive exit 65 / provisioning | Match Manual left in project | Confirm signing patch in `ci_pre_xcodebuild`; Apple-managed on workflow |
| `PUB_CACHE: unbound variable` | Crashlytics PATH before XC guard | Re-run installer Crashlytics patch / ensure `CI_XCODEBUILD_ACTION` guard precedes `${PUB_CACHE}` |
| SPM / Package.resolved errors | Auto-resolve disabled | Keep `defaults delete` in `ci_post_clone`; commit `Package.resolved` |
| Slow every build | Clean always on | Turn Clean off |

---

## 8. Optional local API tools

After install, `scripts/xcode_cloud/` may include:

- `sync_env_vars.py` — push dart-define values to workflow Environment (private CI API; may fail → set manually)
- `trigger_build.py` — optional rebuild trigger
- Unit tests for signing embed + Crashlytics guard

These are **not** invoked by Xcode Cloud CI itself.

---

## 9. End-to-end checklist (print and tick)

- [ ] Installer run with `-IncludeXcodeCloud`; files committed and pushed
- [ ] GitHub ↔ Xcode Cloud connected (GitHub App on this repo)
- [ ] Workflow: Archive → TestFlight, Apple-managed signing
- [ ] Start: **Tag** `ios-xc-v` only (no branch)
- [ ] Clean: **Off**
- [ ] ASC Environment vars for all dart-define keys (or sync succeeded)
- [ ] `ci_scripts` present on default branch
- [ ] Crashlytics phase has `CI_XCODEBUILD_ACTION` before `${PUB_CACHE}`
- [ ] First tag `ios-xc-v…` pushed
- [ ] Build green in Xcode Cloud; build visible in TestFlight
