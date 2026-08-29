# Xcode Cloud iOS Installer Option — Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Add `-IncludeXcodeCloud` (and optional `-SyncXcodeCloudEnv`) to `flutter-cicd-installer` so any Flutter app can get the ASC-only `ios-xc-v*` TestFlight path, docs, and Crashlytics XC guard.

**Architecture:** Additive flag independent of `-Platform`. New `Invoke-ScaffoldXcodeCloudFiles` copies/templates `ios/ci_scripts`, `scripts/xcode_cloud`, and `docs/xcode-cloud-ios-release.md`. Shared Crashlytics template gains `CI_XCODEBUILD_ACTION` before `${PUB_CACHE}`. Optional Python ASC sync accepts arbitrary dart-define keys.

**Tech Stack:** PowerShell 7, Pester, Python 3 (stdlib), shell templates, existing `Expand-Template` / `Write-ScaffoldFile`.

**Spec:** `docs/superpowers/specs/2026-08-29-xcode-cloud-ios-installer-design.md`  
**Operator guide (already written):** `docs/xcode-cloud-operator-guide.md`  
**Golden reference:** `E:/coding/projects_sources/forex_lot_size_calculator/ios/ci_scripts/` and `scripts/xcode_cloud/`

## Global Constraints

- Do **not** create/edit ASC workflows via API (manual operator steps in docs).
- Do **not** add a GHA orchestrator for Xcode Cloud secrets.
- Do **not** change Match Fastlane / `deploy-ios.yml` behavior except shared Crashlytics template.
- Tag prefix for this path: **`ios-xc-v`** (legacy `ios-xc-spm-v` accepted in `ci_pre_xcodebuild`).
- Flutter version placeholder from config (default **3.44.9**).
- No `flutter clean` / build-dir deletes in `ci_scripts`.
- `-IncludeXcodeCloud` allowed with any `-Platform`; requires `ios/Runner.xcodeproj`.
- Shell scripts written with **LF**; documented as mode `755`.
- Reuse `ios.ascKey*` for sync JWT; Match password/PAT not required for XC-only.

## File map

| File | Responsibility |
|------|----------------|
| `templates/ios/xcode/crashlytics-upload.shellScript.pbxproj-line.txt` | XC-safe Crashlytics phase |
| `lib/Update-IosCrashlyticsScript.ps1` | Patch when `CI_XCODEBUILD_ACTION` missing |
| `lib/InstallConfig.ps1` | XC config properties + dart-define shell block helper |
| `lib/Read-Config.ps1` | JSON + interactive XC flags |
| `lib/Validate-Target.ps1` | Require `ios/` when XC included |
| `templates/ios/xcode-cloud/ci_post_clone.sh.tpl` | Flutter/SPM post-clone |
| `templates/ios/xcode-cloud/ci_pre_xcodebuild.sh.tpl` | Tag, defines, signing |
| `templates/ios/xcode-cloud/docs/xcode-cloud-ios-release.md.tpl` | App runbook (exists; ensure placeholders) |
| `templates/ios/xcode-cloud/scripts/*` | Static Python tools + tests |
| `lib/Scaffold-Files.ps1` | `Invoke-ScaffoldXcodeCloudFiles` |
| `lib/Sync-XcodeCloudEnv.ps1` | Invoke sync Python |
| `install.ps1` | Switches, wire-up, next steps |
| `README.md` + example configs | Docs |
| `tests/Scaffold-XcodeCloud.Tests.ps1` | Scaffold + render tests |
| `tests/Update-IosCrashlyticsScript.Tests.ps1` | Guard ordering |

---

### Task 1: Crashlytics XC guard template + patcher

**Files:**
- Modify: `templates/ios/xcode/crashlytics-upload.shellScript.pbxproj-line.txt`
- Modify: `lib/Update-IosCrashlyticsScript.ps1`
- Modify: `tests/Update-IosCrashlyticsScript.Tests.ps1`

**Interfaces:**
- Consumes: existing `Get-IosCrashlyticsUploadShellScriptLine`, `Update-IosCrashlyticsScript`
- Produces: template containing `CI_XCODEBUILD_ACTION` before `${PUB_CACHE}`; patcher upgrades scripts that lack the guard even if `SKIP_CRASHLYTICS_SYMBOL_UPLOAD` is present

- [ ] **Step 1: Write failing test for guard order**

Add to `tests/Update-IosCrashlyticsScript.Tests.ps1`:

```powershell
  It 'Crashlytics template places CI_XCODEBUILD_ACTION before PUB_CACHE' {
    $line = Get-IosCrashlyticsUploadShellScriptLine -InstallerRoot $InstallerRoot
    # Decode JSON string after shellScript = 
    $json = ($line -replace '^shellScript = ','').TrimEnd(';')
    $script = $json | ConvertFrom-Json
    $guard = $script.IndexOf('CI_XCODEBUILD_ACTION')
    $pub = $script.IndexOf('${PUB_CACHE')
    $guard | Should BeGreaterThan -1
    $pub | Should BeGreaterThan -1
    $guard | Should BeLessThan $pub
  }

  It 'upgrades SKIP-only script to add CI_XCODEBUILD_ACTION guard' {
    $root = Join-Path $TestDrive 'proj-xc'
    $proj = Join-Path $root 'ios/Runner.xcodeproj'
    New-Item -ItemType Directory -Force -Path $proj | Out-Null
    $pbx = Join-Path $proj 'project.pbxproj'
    $old = @'
/* Begin PBXShellScriptBuildPhase section */
		AAAA /* FlutterFire: "flutterfire upload-crashlytics-symbols" */ = {
			isa = PBXShellScriptBuildPhase;
			name = "FlutterFire: \"flutterfire upload-crashlytics-symbols\"";
			shellPath = /bin/sh;
			shellScript = "\n#!/bin/bash\nset -euo pipefail\nPATH=\"${PATH}:$FLUTTER_ROOT/bin:${PUB_CACHE}/bin\"\nif [ \"${SKIP_CRASHLYTICS_SYMBOL_UPLOAD:-0}\" = \"1\" ]; then\n  exit 0\nfi\nflutterfire upload-crashlytics-symbols --default-config=default\n";
		};
/* End PBXShellScriptBuildPhase section */
'@
    Set-Content -Path $pbx -Value $old -NoNewline
    Update-IosCrashlyticsScript -TargetPath $root -InstallerRoot $InstallerRoot | Should Not BeNullOrEmpty
    $patched = Get-Content -Raw $pbx
    $patched | Should Match 'CI_XCODEBUILD_ACTION'
  }
```

- [ ] **Step 2: Run tests — expect FAIL**

```powershell
Invoke-Pester -Path tests/Update-IosCrashlyticsScript.Tests.ps1
```

Expected: new tests FAIL (template lacks `CI_XCODEBUILD_ACTION`; skip-early on `SKIP_CRASHLYTICS`).

- [ ] **Step 3: Update template**

Replace `templates/ios/xcode/crashlytics-upload.shellScript.pbxproj-line.txt` with the golden FlutterFire script from `forex_lot_size_calculator` `project.pbxproj` (guard **before** `PATH=...${PUB_CACHE}`). Keep it as a single `shellScript = "…";` line (JSON-escaped newlines).

Canonical bash body:

```bash
#!/bin/bash
set -euo pipefail

if [ -n "${CI_XCODEBUILD_ACTION:-}" ] || [ "${SKIP_CRASHLYTICS_SYMBOL_UPLOAD:-0}" = "1" ]; then
  echo "Skipping Crashlytics symbol upload (Xcode Cloud or SKIP_CRASHLYTICS_SYMBOL_UPLOAD=1)"
  exit 0
fi

PATH="${PATH}:$FLUTTER_ROOT/bin:${PUB_CACHE}/bin:$HOME/.pub-cache/bin"
# … existing SPM/Pods resolution + flutterfire upload … (copy from forex_lot_size_calculator)
```

- [ ] **Step 4: Fix patcher skip logic**

In `Update-IosCrashlyticsScript.ps1`, replace:

```powershell
  if ($content -match 'SKIP_CRASHLYTICS_SYMBOL_UPLOAD') {
    Write-Host "Skip (Crashlytics SPM upload fix already present): $pbx"
    return $pbx
  }
```

with:

```powershell
  if ($content -match 'CI_XCODEBUILD_ACTION' -and $content -match 'SKIP_CRASHLYTICS_SYMBOL_UPLOAD') {
    Write-Host "Skip (Crashlytics Xcode Cloud guard already present): $pbx"
    return $pbx
  }
```

Update the idempotent test fixture so “already present” includes `CI_XCODEBUILD_ACTION`.

- [ ] **Step 5: Run tests — expect PASS**

```powershell
Invoke-Pester -Path tests/Update-IosCrashlyticsScript.Tests.ps1
```

- [ ] **Step 6: Commit**

```bash
git add templates/ios/xcode/crashlytics-upload.shellScript.pbxproj-line.txt lib/Update-IosCrashlyticsScript.ps1 tests/Update-IosCrashlyticsScript.Tests.ps1
git commit -m "fix(installer): Crashlytics CI_XCODEBUILD_ACTION guard before PUB_CACHE"
```

---

### Task 2: Config + validation for Xcode Cloud flags

**Files:**
- Modify: `lib/InstallConfig.ps1`
- Modify: `lib/Read-Config.ps1`
- Modify: `lib/Validate-Target.ps1`
- Modify: `install.ps1` (param + Validate call only; full wire in Task 5)
- Create: `tests/InstallConfig-XcodeCloud.Tests.ps1`

**Interfaces:**
- Produces: `New-InstallConfig` params `IncludeXcodeCloud`, `SyncXcodeCloudEnv`, `XcodeCloudProductId`, `XcodeCloudWorkflowId` (bool/bool/string/string)
- Produces: `Get-XcodeCloudDartDefinesShellBlocks -Keys string[]` → hashtable `EnvFailFast`, `JqArgs`, `FlutterDefineFlags`, `AssertDartDefines` (strings for template)
- Produces: `Validate-InstallTarget -IncludeXcodeCloud:$bool` requires `ios/Runner.xcodeproj` when XC on

- [ ] **Step 1: Failing tests for dart-define shell blocks**

```powershell
. "$PSScriptRoot/../lib/InstallConfig.ps1"

Describe 'Get-XcodeCloudDartDefinesShellBlocks' {
  It 'empty keys omit fail-fast and dart-define-from-file' {
    $b = Get-XcodeCloudDartDefinesShellBlocks -Keys @()
    $b.EnvFailFast | Should Be ''
    $b.FlutterDefineFlags | Should Be ''
    $b.JqBlock | Should Be ''
    $b.AssertDartDefines | Should Be ''
  }
  It 'two keys emit env checks and jq' {
    $b = Get-XcodeCloudDartDefinesShellBlocks -Keys @('API_URL','API_KEY')
    $b.EnvFailFast | Should Match 'API_URL'
    $b.EnvFailFast | Should Match 'API_KEY'
    $b.JqBlock | Should Match '--arg API_URL'
    $b.FlutterDefineFlags | Should Match 'dart-define-from-file'
    $b.AssertDartDefines | Should Match 'DART_DEFINES'
  }
}
```

- [ ] **Step 2: Run — expect FAIL** (function missing)

- [ ] **Step 3: Implement `Get-XcodeCloudDartDefinesShellBlocks` in `InstallConfig.ps1`**

```powershell
function Get-XcodeCloudDartDefinesShellBlocks {
  param([string[]]$Keys = @())
  if (-not $Keys -or $Keys.Count -eq 0) {
    return @{
      EnvFailFast       = ''
      JqBlock           = ''
      FlutterDefineFlags = ''
      AssertDartDefines = ''
    }
  }
  $checks = ($Keys | ForEach-Object {
    "if [ -z `"`${$_}:-}`" ]; then`n  echo `"$_ must be set in the Xcode Cloud workflow environment.`"`n  exit 1`nfi"
  }) -join "`n"
  $argLines = ($Keys | ForEach-Object { "  --arg $_ `"`${$_}`" \" }) -join "`n"
  $jsonInner = ($Keys | ForEach-Object { "${_}: `$$_" }) -join ', '
  $jq = @"
jq -n \
$argLines
  '{$jsonInner}' \
  > dart_defines.json
"@
  return @{
    EnvFailFast        = $checks
    JqBlock            = $jq
    FlutterDefineFlags = " \`n  --dart-define-from-file=dart_defines.json"
    AssertDartDefines  = @"
GENERATED_XCCONFIG="ios/Flutter/Generated.xcconfig"
if ! grep -q 'DART_DEFINES=.' "`${GENERATED_XCCONFIG}"; then
  echo "DART_DEFINES missing from `${GENERATED_XCCONFIG}."
  exit 1
fi
"@
  }
}
```

Extend `New-InstallConfig` with:

```powershell
    [bool]$IncludeXcodeCloud = $false,
    [bool]$SyncXcodeCloudEnv = $false,
    [string]$XcodeCloudProductId = '',
    [string]$XcodeCloudWorkflowId = '',
```

and matching properties on the returned `PSCustomObject`.

- [ ] **Step 4: Validate-Target**

```powershell
function Validate-InstallTarget {
  param(
    [Parameter(Mandatory)][string]$TargetPath,
    [ValidateSet('Android', 'iOS', 'Both')]
    [string]$Platform = 'Both',
    [switch]$IncludeXcodeCloud
  )
  # … existing …
  $needIos = ($Platform -in 'iOS', 'Both') -or $IncludeXcodeCloud
  if ($needIos) {
    # existing ios/ + pbxproj checks; set BundleId
  }
  # …
}
```

Update `install.ps1` call site to pass `-IncludeXcodeCloud:$IncludeXcodeCloud` once the switch exists (add empty switch stub now if needed).

- [ ] **Step 5: Read-Config JSON + interactive**

Parse:

```powershell
$includeXc = [bool]($json.includeXcodeCloud)
$syncXc = [bool]($json.syncXcodeCloudEnv)
$xcProduct = [string]$json.xcodeCloud.productId
$xcWorkflow = [string]$json.xcodeCloud.workflowId
```

Interactive (after dart-define keys):

```powershell
$includeXc = $false
$ans = Read-Host 'Include Xcode Cloud iOS path? [y/N]'
if ($ans -eq 'y' -or $ans -eq 'Y') { $includeXc = $true }
# sync prompts only if includeXc / Sync switch
```

Pass new fields into `New-InstallConfig`. For `UseDefaults`, leave XC flags false unless later set by CLI merge (Task 5 merges CLI switches onto config after Read).

- [ ] **Step 6: Run InstallConfig tests — PASS**

- [ ] **Step 7: Commit**

```bash
git add lib/InstallConfig.ps1 lib/Read-Config.ps1 lib/Validate-Target.ps1 tests/InstallConfig-XcodeCloud.Tests.ps1 install.ps1
git commit -m "feat(installer): config and validation for IncludeXcodeCloud"
```

---

### Task 3: Xcode Cloud file templates + scripts pack

**Files:**
- Create: `templates/ios/xcode-cloud/ci_post_clone.sh.tpl`
- Create: `templates/ios/xcode-cloud/ci_pre_xcodebuild.sh.tpl`
- Keep/fix: `templates/ios/xcode-cloud/docs/xcode-cloud-ios-release.md.tpl` (already exists)
- Create: `templates/ios/xcode-cloud/scripts/` copies from golden app, with `sync_env_vars.py` generalized

**Interfaces:**
- Consumes: placeholders `{{FLUTTER_VERSION}}`, `{{BUNDLE_ID}}`, `{{DEFAULT_BRANCH}}`, `{{DART_DEFINE_ENV_TABLE}}`, `{{ENV_FAIL_FAST}}`, `{{JQ_BLOCK}}`, `{{FLUTTER_DEFINE_FLAGS}}`, `{{ASSERT_DART_DEFINES}}`
- Produces: renderable templates under `templates/ios/xcode-cloud/`

- [ ] **Step 1: `ci_post_clone.sh.tpl`**

Copy golden `ci_post_clone.sh`; replace hardcoded version:

```bash
FLUTTER_VERSION="{{FLUTTER_VERSION}}"
```

Remainder identical (SPM enable, defaults delete, precache, pub get).

- [ ] **Step 2: `ci_pre_xcodebuild.sh.tpl`**

Structure (LF):

```bash
#!/bin/sh
set -euo pipefail
# … CI_PRIMARY_REPOSITORY_PATH + flutter PATH checks …

{{ENV_FAIL_FAST}}

cd "${CI_PRIMARY_REPOSITORY_PATH}"

# resolve_release_tag + TAG parse (copy from golden; keep ios-xc-v / ios-xc-spm-v)

{{JQ_BLOCK}}

defaults delete … || true
defaults delete … || true

flutter build ios --config-only --release --no-codesign \
  --build-name="${VERSION_NAME}" \
  --build-number="${BUILD_NUMBER}"{{FLUTTER_DEFINE_FLAGS}}

{{ASSERT_DART_DEFINES}}

# embedded signing PYTHON block — copy verbatim from golden between
# BEGIN/END EMBEDDED SIGNING CONFIGURATION markers
```

When keys empty: `ENV_FAIL_FAST`, `JQ_BLOCK`, `FLUTTER_DEFINE_FLAGS`, `ASSERT_DART_DEFINES` are empty strings (no trailing broken backslash on flutter line — implementer must ensure template has no dangling `\` when flags empty; put define flags on same logical continuation only when non-empty, as produced by helper).

- [ ] **Step 3: Copy static scripts**

From `forex_lot_size_calculator/scripts/xcode_cloud/`:

- `asc_jwt.py`, `trigger_build.py`, `test_configure_signing.py`, `test_crashlytics_build_phase.py`, `test_sync_env_vars.py`

Into `templates/ios/xcode-cloud/scripts/`.

- [ ] **Step 4: Generalize `sync_env_vars.py` template**

Replace hardcoded Supabase read/upsert with:

```python
def _dart_define_keys_from_env() -> list[str]:
    raw = os.environ.get("XCODE_CLOUD_DART_DEFINE_KEYS", "").strip()
    if not raw:
        return []
    return [k.strip() for k in raw.split(",") if k.strip()]

def main() -> int:
    # ASC_* + XCODE_CLOUD_PRODUCT_ID + WORKFLOW_ID required
    keys = _dart_define_keys_from_env()
    if not keys:
        print("No XCODE_CLOUD_DART_DEFINE_KEYS; nothing to sync.")
        return 0
    values = {}
    for k in keys:
        v = os.environ.get(k, "")
        if not v:
            print(f"{k} must be non-empty.", file=sys.stderr)
            return 1
        values[k] = v
    # … resolve team, GET workflow, upsert each, PUT …
    print(f"Synced {', '.join(keys)} to Xcode Cloud workflow.")
    return 0
```

Update `_MANUAL_SYNC_HINT` to say “set dart-define env vars in Workflow → Environment”.

Update `test_sync_env_vars.py` if it asserts Supabase-only names.

- [ ] **Step 5: Ensure runbook `.tpl` placeholders**

Verify `{{BUNDLE_ID}}`, `{{FLUTTER_VERSION}}`, `{{DEFAULT_BRANCH}}`, `{{DART_DEFINE_ENV_TABLE}}` exist (already added). Title may say “Release Runbook”.

- [ ] **Step 6: Commit**

```bash
git add templates/ios/xcode-cloud
git commit -m "feat(installer): add Xcode Cloud ci_scripts and scripts templates"
```

---

### Task 4: `Invoke-ScaffoldXcodeCloudFiles`

**Files:**
- Modify: `lib/Scaffold-Files.ps1`
- Create: `tests/Scaffold-XcodeCloud.Tests.ps1`

**Interfaces:**
- Consumes: `$Config.IncludeXcodeCloud`, `DartDefineKeys`, `FlutterVersion`, `BundleId`, `Get-XcodeCloudDartDefinesShellBlocks`, `Expand-Template`, `Write-ScaffoldFile`, `Update-IosCrashlyticsScript`
- Produces: `Invoke-ScaffoldXcodeCloudFiles` → string[] written paths

- [ ] **Step 1: Failing Pester scaffold test**

```powershell
Describe 'Invoke-ScaffoldXcodeCloudFiles' {
  It 'writes ci_scripts and runbook under WhatIf' {
    # minimal flutter fixture: pubspec.yaml + ios/Runner.xcodeproj/project.pbxproj
    $cfg = New-InstallConfig … -IncludeXcodeCloud $true -DartDefineKeys @('API_URL') -FlutterVersion '3.44.9' …
    $written = Invoke-ScaffoldXcodeCloudFiles -Config $cfg -InstallerRoot $InstallerRoot -Force -WhatIf
    ($written -join "`n") | Should Match 'ci_post_clone'
  }
}
```

- [ ] **Step 2: Implement scaffolder**

```powershell
function Invoke-ScaffoldXcodeCloudFiles {
  param($Config, [string]$InstallerRoot, [switch]$Force, [switch]$WhatIf)
  if (-not $Config.IncludeXcodeCloud) { return @() }

  $blocks = Get-XcodeCloudDartDefinesShellBlocks -Keys $Config.DartDefineKeys
  $envTable = if ($Config.DartDefineKeys.Count -eq 0) {
    '_None required_ (no dart-define keys configured).'
  } else {
    ($Config.DartDefineKeys | ForEach-Object {
      "| ``$_`` | Same value as GitHub ``production`` secret / install config ``dartDefineValues`` |"
    }) -join "`n"
    "| Variable | Source |`n|----------|--------|`n" + $envTable  # build correctly
  }

  $ph = @{
    FLUTTER_VERSION      = $Config.FlutterVersion
    BUNDLE_ID            = $Config.BundleId
    DEFAULT_BRANCH       = 'main'
    DART_DEFINE_ENV_TABLE = $envTable
    ENV_FAIL_FAST        = $blocks.EnvFailFast
    JQ_BLOCK             = $blocks.JqBlock
    FLUTTER_DEFINE_FLAGS = $blocks.FlutterDefineFlags
    ASSERT_DART_DEFINES  = $blocks.AssertDartDefines
  }

  $written = @()
  $tplRoot = Join-Path $InstallerRoot 'templates/ios/xcode-cloud'
  $target = $Config.TargetPath

  foreach ($pair in @(
    @{ Src = 'ci_post_clone.sh.tpl'; Dst = 'ios/ci_scripts/ci_post_clone.sh'; Tpl = $true }
    @{ Src = 'ci_pre_xcodebuild.sh.tpl'; Dst = 'ios/ci_scripts/ci_pre_xcodebuild.sh'; Tpl = $true }
    @{ Src = 'docs/xcode-cloud-ios-release.md.tpl'; Dst = 'docs/xcode-cloud-ios-release.md'; Tpl = $true }
  )) {
    $src = Join-Path $tplRoot $pair.Src
    $dst = Join-Path $target $pair.Dst
    $content = if ($pair.Tpl) { Expand-Template -TemplatePath $src -Placeholders $ph } else { Get-Content -Raw $src }
    $content = $content -replace "`r`n", "`n"
    $written += Write-ScaffoldFile -Content $content -Destination $dst -Force:$Force -WhatIf:$WhatIf
  }

  $scriptsSrc = Join-Path $tplRoot 'scripts'
  Get-ChildItem $scriptsSrc -File | ForEach-Object {
    $dst = Join-Path $target "scripts/xcode_cloud/$($_.Name)"
    $written += Write-ScaffoldFile -Content ((Get-Content -Raw $_.FullName) -replace "`r`n","`n") `
      -Destination $dst -Force:$Force -WhatIf:$WhatIf
  }

  . (Join-Path $InstallerRoot 'lib/Update-IosCrashlyticsScript.ps1')
  Update-IosCrashlyticsScript -TargetPath $target -InstallerRoot $InstallerRoot -WhatIf:$WhatIf

  return $written | Where-Object { $_ }
}
```

Wire in `Invoke-ScaffoldFiles`:

```powershell
  if ($Config.IncludeXcodeCloud) {
    $written += Invoke-ScaffoldXcodeCloudFiles -Config $Config -InstallerRoot $InstallerRoot -Force:$Force -WhatIf:$WhatIf
  }
```

- [ ] **Step 3: Test render of `ci_pre_xcodebuild` with two keys contains `API_URL` and without keys does not contain `SUPABASE`**

- [ ] **Step 4: Commit**

```bash
git add lib/Scaffold-Files.ps1 tests/Scaffold-XcodeCloud.Tests.ps1
git commit -m "feat(installer): scaffold Xcode Cloud files into target apps"
```

---

### Task 5: `install.ps1` CLI + ASC sync + next steps

**Files:**
- Modify: `install.ps1`
- Create: `lib/Sync-XcodeCloudEnv.ps1`
- Modify: `tests/Scaffold-XcodeCloud.Tests.ps1` (sync dry-run messaging optional)

**Interfaces:**
- Produces: `Invoke-SyncXcodeCloudEnv -Config -WhatIf` → exit int
- CLI: `-IncludeXcodeCloud`, `-SyncXcodeCloudEnv`

- [ ] **Step 1: Implement sync helper**

```powershell
function Invoke-SyncXcodeCloudEnv {
  param($Config, [switch]$WhatIf)
  if (-not $Config.SyncXcodeCloudEnv) { return 0 }
  if ($Config.DartDefineKeys.Count -eq 0) {
    Write-Host 'No dartDefineKeys; skipping Xcode Cloud env sync.'
    return 0
  }
  foreach ($req in @('AscKeyId','AscIssuerId','AscKeyPath','XcodeCloudProductId','XcodeCloudWorkflowId')) {
    if (-not $Config.$req) { throw "SyncXcodeCloudEnv requires $req" }
  }
  $script = Join-Path $Config.TargetPath 'scripts/xcode_cloud/sync_env_vars.py'
  if (-not (Test-Path $script)) {
    throw "Missing $script — re-run with -IncludeXcodeCloud first"
  }
  if ($WhatIf) {
    Write-Host "Would sync $($Config.DartDefineKeys -join ',') to ASC workflow $($Config.XcodeCloudWorkflowId)"
    return 0
  }
  $env:ASC_KEY_ID = $Config.AscKeyId
  $env:ASC_ISSUER_ID = $Config.AscIssuerId
  $env:ASC_KEY_PATH = $Config.AscKeyPath
  $env:XCODE_CLOUD_PRODUCT_ID = $Config.XcodeCloudProductId
  $env:XCODE_CLOUD_WORKFLOW_ID = $Config.XcodeCloudWorkflowId
  $env:XCODE_CLOUD_DART_DEFINE_KEYS = ($Config.DartDefineKeys -join ',')
  foreach ($k in $Config.DartDefineKeys) {
    Set-Item -Path "Env:$k" -Value ([string]$Config.DartDefineValues[$k])
  }
  py -3 $script
  if ($LASTEXITCODE -ne 0) {
    Write-Host 'Set variables manually: App Store Connect → Xcode Cloud → Workflow → Environment'
    Write-Host "See docs/xcode-cloud-operator-guide.md and $($Config.TargetPath)/docs/xcode-cloud-ios-release.md"
    throw "Xcode Cloud env sync failed (exit $LASTEXITCODE)"
  }
  return 0
}
```

- [ ] **Step 2: Wire `install.ps1`**

```powershell
param(
  …
  [switch]$IncludeXcodeCloud,
  [switch]$SyncXcodeCloudEnv,
  …
)

$targetInfo = Validate-InstallTarget -TargetPath $TargetPath -Platform $Platform -IncludeXcodeCloud:$IncludeXcodeCloud
$config = Read-InstallConfig …
if ($IncludeXcodeCloud) { $config.IncludeXcodeCloud = $true }
if ($SyncXcodeCloudEnv) { $config.SyncXcodeCloudEnv = $true }

$null = Invoke-ScaffoldFiles …

if ($config.SyncXcodeCloudEnv) {
  . (Join-Path $InstallerRoot 'lib/Sync-XcodeCloudEnv.ps1')
  Invoke-SyncXcodeCloudEnv -Config $config -WhatIf:$WhatIf
}

# Next steps when IncludeXcodeCloud:
Write-Host 'Xcode Cloud: see docs/xcode-cloud-operator-guide.md (installer) and docs/xcode-cloud-ios-release.md (app)'
Write-Host 'Connect GitHub App → workflow tag ios-xc-v → ASC env vars → git tag ios-xc-v… && git push'
```

Do **not** call `Invoke-SetGhSecrets` for XC-only env vars.

When Platform is Android-only + IncludeXcodeCloud: still skip Match Fastlane; only XC + Android scaffolds.

- [ ] **Step 3: Manual WhatIf smoke**

```powershell
.\install.ps1 -TargetPath "E:\coding\projects_sources\forex_lot_size_calculator" `
  -Platform Android -IncludeXcodeCloud -SkipSecrets -WhatIf
```

Expected: would write `ci_scripts` / runbook / scripts; would patch Crashlytics; no Match Fastlane writes unless Platform includes iOS.

- [ ] **Step 4: Commit**

```bash
git add install.ps1 lib/Sync-XcodeCloudEnv.ps1
git commit -m "feat(installer): wire IncludeXcodeCloud and optional ASC env sync"
```

---

### Task 6: README + example configs

**Files:**
- Modify: `README.md`
- Modify: `install.config.example.json`
- Modify: `install.config.with-dart-defines.example.json`

- [ ] **Step 1: README section**

Add under Platform / CLI:

| Flag | Description |
|------|-------------|
| `-IncludeXcodeCloud` | Scaffold Xcode Cloud `ios-xc-v*` path (works with any `-Platform`) |
| `-SyncXcodeCloudEnv` | Opt-in ASC workflow env sync for `dartDefineKeys` |

Tag table row: `| iOS (Xcode Cloud) | Xcode Cloud | \`ios-xc-v*\` |`

Link: **[Xcode Cloud operator guide](docs/xcode-cloud-operator-guide.md)** (GitHub connection through TestFlight).

- [ ] **Step 2: Example JSON**

```json
"includeXcodeCloud": false,
"syncXcodeCloudEnv": false,
"xcodeCloud": {
  "productId": "",
  "workflowId": ""
}
```

- [ ] **Step 3: Commit**

```bash
git add README.md install.config.example.json install.config.with-dart-defines.example.json
git commit -m "docs(installer): document Xcode Cloud install option"
```

---

### Task 7: Full regression + self-check

- [ ] **Step 1: Run all Pester tests**

```powershell
Invoke-Pester -Path tests/
```

Expected: all PASS.

- [ ] **Step 2: Spec coverage check**

Confirm against design: CLI B+C, Android+XC without Match, Crashlytics guard, dartDefineKeys templating, operator guide present, scaffold runbook placeholders, sync arbitrary keys, no GHA XC secrets.

- [ ] **Step 3: Final commit if any fixes**

```bash
git commit -m "test(installer): finish Xcode Cloud install option coverage"
```

---

## Spec coverage (self-review)

| Spec requirement | Task |
|------------------|------|
| `-IncludeXcodeCloud` additive | 2, 5 |
| `-SyncXcodeCloudEnv` opt-in | 5 |
| Any Platform + XC; ios/ required | 2 |
| Templates ci_scripts + scripts + runbook | 3, 4 |
| dartDefineKeys empty/non-empty | 2, 3, 4 |
| Crashlytics CI_XCODEBUILD_ACTION before PUB_CACHE | 1 |
| XC-only still patches Crashlytics | 4 |
| sync arbitrary keys | 3, 5 |
| Operator guide | Done (verify in 6/7) |
| App runbook template | 3, 4 |
| README + examples | 6 |
| No ASC workflow creation API | Non-goal respected |
| No GHA XC orchestrator | Non-goal respected |

## Placeholder scan

No TBD/TODO left in tasks; golden signing Python and Crashlytics body are “copy from forex_lot_size_calculator” with explicit markers — implementer must paste full content from that repo’s files (paths given in Global Constraints).
