# Building and shipping DeliveryStat from Windows

Xcode cannot run on this PC. But this project is a normal SwiftUI Xcode project,
and the parts that actually need macOS are small: **compile + sign + install**.
Everything else — writing code, reviewing diffs, the browser preview — works
fine on Windows.

This document is the shortest honest path from here to the app on your iPhone.

---

## The three hard requirements

| Requirement | Why | Notes |
|---|---|---|
| A macOS build host | `xcodebuild` + iOS SDK + code signing exist only on macOS | Borrowed Mac, cloud Mac, or CI runner |
| An Apple ID | Signing identity and provisioning profile | Free Apple ID works for personal installs |
| A unique bundle identifier | Identifies *your* app to Apple | App: `com.negahadan.deliverystat`; extension: `com.negahadan.deliverystat.liveactivity` |
| An App Group | Container for the app's state; the extension target carries the same group | `group.com.negahadan.deliverystat`, enabled on **both** targets |

No Windows tool (AltStore, Sideloadly, 3uTools, iMazing) can replace the macOS
step — they install **already-built** `.ipa` files. Something with Xcode has to
produce that file first.

---

## Pick a route

| Route | Cost | What you get | Best for |
|---|---|---|---|
| **A. Free Apple ID + a Mac** | $0 | App on your phone, expires every **7 days** | Trying it out once |
| **B. Paid Apple Developer + TestFlight** | **$99/yr** | Builds install over the air, valid **90 days**, no Mac after setup | **Recommended** |
| **C. Cloud Mac** | ~$1/hr or ~$25–100/mo | Full Xcode IDE over VNC/SSH | Active visual iteration |
| **D. CI only** (already configured here) | $0 on public repos | Compile/test + unsigned sideload `.ipa` on every push; signed `.ipa` with paid account | Vibe-coding loop |
| **E. CI unsigned `.ipa` + Sideloadly** | $0 | App on your phone from Windows, free Apple ID, expires every **7 days** | Personal use without a Mac or paid account |

### What I recommend for a personal-use app

1. Keep developing on Windows, with GitHub Actions giving you a compile signal
   on every push (`.github/workflows/ios-ci.yml`, already added).
2. Buy the **$99/yr** Apple Developer Program membership. It is the single thing
   that removes the 7-day-expiry treadmill and lets you install from anywhere.
3. Use **TestFlight** as your distribution channel. Internal testing needs no
   App Store review, and a build stays installable for 90 days.
4. Use **route C briefly** (~$5–10 of cloud Mac time) only if you want to see it
   in the simulator or debug interactions by hand.

If you refuse to pay, route A works, but you must re-install from a Mac every
7 days — with a free account you also cannot use TestFlight, Ad Hoc, or push.

---

## Route A — free Apple ID, on a Mac you have access to

1. Xcode → **Settings → Accounts → +** → add your Apple ID.
2. Open `DeliveryStat.xcodeproj`, select the **DeliveryStat** target →
   **Signing & Capabilities**.
3. Tick **Automatically manage signing**, set **Team** to `Your Name (Personal Team)`.
4. Set **Bundle Identifier** to something unique (`com.negahadan.deliverystat`).
5. Add the **App Groups** capability and enable
   `group.com.negahadan.deliverystat`. If Xcode offers to register it, accept.
6. Select the **DeliveryStatLiveActivity** extension target and repeat steps 3–5 with
   the same Team and the same App Group. It hosts the Live Activity UI and its
   bundle ID is `com.negahadan.deliverystat.liveactivity`.
7. Plug in the iPhone, unlock it, tap **Trust**, enable **Developer Mode**
   (Settings → Privacy & Security → Developer Mode → restart).
8. Select the phone as the run destination and press **Run**.
9. First launch fails with "Untrusted Developer": Settings → General →
   VPN & Device Management → trust your Apple ID certificate.

Limits with a free account: **7-day** provisioning, max **3 apps** and 10 App IDs
per 7 days, no TestFlight, no Ad Hoc, no push/associated-domains entitlements.
App Groups work with a free account, but every re-install still has the 7-day
expiry.

---

## Route B — paid membership + TestFlight (recommended)

### One-time setup

1. Enroll at <https://developer.apple.com/programs/> ($99/yr, personal account is fine).
2. In **App Store Connect → Apps → +** create a new app:
   - Platform iOS, name `DeliveryStat` (must be globally unique; `DeliveryStat NHD` works),
   - Primary language, SKU (any string), **Bundle ID** = the one in the project.
3. In **Developer portal → Identifiers → App Groups**, create
   `group.com.negahadan.deliverystat` and assign it to both the app ID and the
   extension app ID. Xcode's automatic signing can also do this for you.
4. Note your **Team ID** (Membership details page, 10 characters).

### Producing and uploading a build

You need one macOS session (cloud Mac or borrowed Mac), then you can do it from CI.

**Manual, on a Mac:**

```bash
TEAM_ID=ABCDE12345 METHOD=app-store ./scripts/archive-ios.sh
open build/DeliveryStat.xcarchive        # Xcode → Organizer → Distribute App
```

Then **Distribute App → App Store Connect → Upload**, and the build appears in
TestFlight after processing (5–30 min).

**From CI:** see Route D below. The `.ipa` is uploaded to the workflow run; you
still upload it to App Store Connect with **Transporter** (free, Windows and Mac)
or `xcrun altool`/`notarytool` on any Mac.

### Installing

Open the TestFlight app on your iPhone → install `DeliveryStat`. No cable, no Mac.
Internal testers: up to 100, builds expire after 90 days.

---

## Route C — cloud Mac

| Provider | Rough cost | Access |
|---|---|---|
| MacinCloud | ~$1/hr pay-as-you-go | VNC / RDP client |
| MacStadium | ~$60–150/mo | VNC / SSH |
| AWS EC2 `mac2.metal` | ~$0.65/hr, 24h minimum | VNC / SSH |
| Scaleway Apple silicon | ~€0.10/hr | VNC / SSH |

Pick a macOS image with **Xcode 16.3 or newer** preinstalled (required by
`supabase-swift` 2.55.8, which needs Swift 6.1; Xcode 16 supports iOS 17
deployment targets). Upload this folder with
`scp`/Git, sign in with your Apple ID in Xcode, then follow Route A or B steps.

Budget tip: do the fiddly signing setup once on a paid hour, then push commits
to GitHub and let CI archive; you rarely need the Mac afterwards.

---

## Route D — CI (already wired up here)

`.github/workflows/ios-ci.yml` does two things:

- **On every push:** compiles Debug (simulator), runs the unit tests
  (`xcodebuild test`), compiles Release (device, unsigned), and archives an
  unsigned sideload `.ipa` artifact (`unsigned-ipa` /
  `DeliveryStat-unsigned.ipa`). No secrets, no Apple account needed. This is
  your "does it still build and do the tests pass, and can I try it on my
  phone?" gate for every branch before merging to `main`.
- **On pull requests:** the same compile/test gate; the unsigned artifact is
  skipped because the branch push already builds it.
- **On manual dispatch, when enabled:** archives and exports a signed `.ipa`.

Standard macOS images are free on public repositories, and every pool can be
congested at peak times: `macos-15` (arm64), `macos-15-intel` (x64),
`macos-26` (arm64) and `macos-26-intel` (x64) have all been seen dropping jobs
with "The job was not acquired by Runner of type hosted" after ~15 minutes in
the queue.

All jobs use:

```yaml
runs-on: ${{ inputs.runner || vars.CI_RUNNER || 'macos-26' }}
```

To try another pool for push builds, set the repository variable instead of
editing the workflow (no extra commit and no extra push run):

```powershell
gh variable set CI_RUNNER --body macos-15 --repo viktoreory/delivery-stat-ios-build
```

`scripts/ci-auto-retry.ps1 -Ref <branch>` watches the newest `push` **or**
`workflow_dispatch` run for the branch. A run still queued after 5 minutes (or
a run whose jobs were cancelled because no runner was acquired) is cancelled
and re-dispatched on the next runner label in the list (`macos-26`, `macos-15`,
`macos-15-intel`, `macos-26-intel`). A run that is already `in_progress` is left
alone, and a real job failure is not rotated (that is a code problem). The
rotation does not need a workflow edit or a new commit; only a run stuck on a
congested pool gets cancelled and replaced.

Once merged to `main`, `.github/workflows/ci-rotator.yml` runs the same script
with `-AllBranches` on a schedule every 5 minutes (on `ubuntu-latest`, using
`GITHUB_TOKEN` with `actions: write`). It rotates queued runs for every branch
automatically, without needing this PC or a manual command. Until then, run the
script locally on the feature branch as above.

The host architecture does not change the output (the device build is arm64).
The test destination is not hard-coded: a `simctl` step picks an available
iPhone and exports its UDID, and the test step runs verbosely so `XCTAssert`
failures are visible in the log.

Free-tier math: macOS minutes bill at **10×**. Private repo allowance of
2,000 min/month ≈ **200 macOS minutes**. Public repos are free. Each run here
takes ~15–20 minutes (dependency resolution included).

### Get it onto GitHub

If this folder is not a git repository yet, initialise it first:

```powershell
git init
git add .
git commit -m "DeliveryStat"
```

Then, from the project root:

```powershell
./scripts/publish-to-github.ps1
```

That signs you in with `gh` (browser), creates a **private** repo, pushes `main`,
and opens it. Then watch **Actions → iOS build** for the first compile.

> The workflow builds the app **and** the embedded Live Activity extension. If signing fails only for the extension, the
> App Group or the extension bundle ID is missing on the Apple Developer portal.

### Enable signed builds

1. Create an **App Store Connect API key**: App Store Connect → Users and
   Access → Integrations → App Store Connect API → **Team Keys** → generate.
   Role: **App Manager** (or Admin). Download the `.p8` — it is shown once.
2. In GitHub → repo → **Settings → Variables**: add
   `IOS_SIGNING_ENABLED=true`, `IOS_BUNDLE_ID=com.negahadan.deliverystat`,
   `IOS_EXPORT_METHOD=ad-hoc` (or `app-store`).
3. **Settings → Secrets**: add `APPLE_TEAM_ID`, `ASC_KEY_ID` (the key's ID),
   `ASC_ISSUER_ID`, and `ASC_KEY_P8_B64`.
4. On Windows, produce the base64 secret:

   ```powershell
   ./scripts/encode-asc-key.ps1 -Path "$HOME\Downloads\AuthKey_ABC123.p8" | Set-Clipboard
   ```

5. Run the workflow: **Actions → iOS build → Run workflow**.

For **Ad Hoc** installs, register your iPhone's UDID first (Developer portal →
Devices → +; find the UDID with Apple Configurator, Xcode, or a UDID finder site
for personal use), because Ad Hoc profiles only include registered devices.

---

## Route E — sideload with a free Apple ID (no Mac, no paid account)

If you only need the app on your own phone and do not want to pay for the
Developer Program, the CI can hand you an **unsigned** `.ipa` that a Windows PC
signs with a **free Apple ID**.

### Build it

Just push the branch to GitHub, or run **Actions → iOS build → Run workflow**
for a manual build. Every push automatically runs the `unsigned-ipa` job, which
produces the `unsigned-ipa` artifact with one file:

| File | Contents |
|---|---|
| `DeliveryStat-unsigned.ipa` | app + Live Activity extension |

The embedded extension is required for the Live Activity card and Dynamic Island.
For a feature branch, download the artifact from that branch's latest run,
sideload it with Sideloadly, and test on the phone before merging to `main`.

```powershell
gh run download <run-id> -n unsigned-ipa -D .\ipa
```

No signing secrets are involved: the archive is built with
`CODE_SIGNING_ALLOWED=NO`.

The job writes `Config/Secrets.xcconfig` from **repository secrets** before
building, because the file is gitignored and CI would otherwise produce a
guest-only bundle (no Supabase sign-in, no cloud sync). Add them once:

```powershell
# from your local Config/Secrets.xcconfig, without printing the values
$cfg = "Config\Secrets.xcconfig"
Get-Content $cfg | ForEach-Object {
  if ($_ -match '^\s*([A-Z_]+)\s*=\s*(.+)$') {
    $name = $matches[1]
    $value = $matches[2].Trim().Replace('https:/$()/', 'https://')
    if ($value -and $value -notmatch 'YOUR') { gh secret set $name --body $value }
  }
}
```

Required: `SUPABASE_URL`, `SUPABASE_ANON_KEY`, `GOOGLE_WEB_CLIENT_ID`,
`GOOGLE_IOS_CLIENT_ID`, `GOOGLE_REVERSED_CLIENT_ID`, `HCAPTCHA_SITE_KEY`,
`HCAPTCHA_DOMAIN`. Without `SUPABASE_URL` the job logs
`guest-only bundle` and still succeeds.

The job also verifies the built bundle: `UIBackgroundModes` must contain
`location`, and the log prints the **length** of each injected value (never the
value itself).

### Install it (Windows)

1. Install **iTunes from apple.com** (not the Microsoft Store build) — this
   provides the USB driver.
2. Install **Sideloadly** (<https://sideloadly.io>).
3. Connect the iPhone, tap **Trust this computer**.
4. On the iPhone: **Settings → Privacy & Security → Developer Mode → on**, then
   restart the phone. (iOS 16 and newer requires this for a development-signed
   app.)
5. Sideloadly: drop the `.ipa` in, enter your **Apple ID + password**, press
   *Start*. It creates a free provisioning profile and installs the app.
6. First launch: **Settings → General → VPN & Device Management → Trust** the
   developer.
7. Turn on Sideloadly's **Automatic Refresh** so its background daemon re-signs
   the app before the profile expires.

### What the free membership means

- The profile expires after **7 days**; the app then refuses to launch until it
  is re-signed. Re-installing over the **same bundle ID** is an upgrade, so the
  app's local data survives. Sideloadly's daemon can do this automatically while
  the PC is on.
- At most **3 App IDs** per free Apple ID (the app + extension use 2).
- **App Groups** and **Background modes** are listed as supported for free
  memberships in Apple's "Supported capabilities (iOS)" reference. In practice
  the free provisioning profile that Sideloadly creates does **not** include App
  Groups (the in-app Diagnostics block shows `App Group: NEM érhető el`), and a
  free account cannot open Certificates, Identifiers & Profiles to add it - the
  app then falls back to its `UserDefaults` state mirror.
- **Live Activity** needs no capability at all: only the
  `NSSupportsLiveActivities` Info.plist key. The app pushes the current state
  into the activity (`Activity.update`), the card renders that state, and the
  extension never reads the app's store - so it works on a free profile without
  an App Group.
- Cloud sync is unaffected: it uses Supabase, not an Apple service.

---

## Windows-side checks before you push

These catch problems without a Mac:

```powershell
# JSON/plist assets parse
Get-ChildItem -Recurse -Filter *.json | ForEach-Object {
  Get-Content $_.FullName -Raw | ConvertFrom-Json | Out-Null; "ok $($_.Name)"
}

# every source file referenced by the project exists
$p = Get-Content DeliveryStat.xcodeproj\project.pbxproj -Raw
$names = [regex]::Matches($p, 'path = "?([^";]+\.swift)"?;') |
  ForEach-Object { $_.Groups[1].Value.Trim('"') }
$onDisk = Get-ChildItem -Recurse -Filter *.swift | Select-Object -ExpandProperty Name
$names | Where-Object { $onDisk -notcontains (Split-Path $_ -Leaf) } |
  ForEach-Object { "MISSING: $_" }

# entitlements and extension Info.plist are valid XML
Get-ChildItem -Recurse -Include *.entitlements,Info.plist | ForEach-Object {
  [xml](Get-Content $_.FullName -Raw) | Out-Null; "ok $($_.Name)"
}

# interactive design reference
start preview\index.html
```

---

## App Store submission (only if you want it public)

Not required for personal use. The app is functional, so the review work is
mostly metadata and privacy:

- Add a **privacy policy URL** explaining that location and shift data stay on
  the device by default and are uploaded only when the user chooses cloud sync
  (the network partners below must also be disclosed).
- Explain the **Always** location request: the route is recorded in the
  background only while a shift is active.
- Prepare screenshots for the map, history, statistics and the Live Activity.
- The extension bundle ID is embedded in the app; it does **not** need a separate
  App Store Connect app record.
- Test background location and the Live Activity on a physical iPhone before
  submitting.

The app has no third-party analytics or ads. It does make these network calls,
which the App Store privacy answers must reflect:

- **Supabase** (`https://<project>.supabase.co`) — email/Apple/Google sign-in,
  session refresh and shift sync (including optional hCaptcha validation).
- **Google** (`accounts.google.com`, `oauth2.googleapis.com`) — only when the
  user chooses "Sign in with Google"; Apple's servers handle Sign in with Apple.
- **Overpass API** — street-detail lookups for the recorded route.
- **Apple MapKit** (`CLGeocoder`, `MKDirections`) — reverse geocoding and road
  routing; handled by Apple.

All shift data stays on the device unless the user signs in, in which case the
closed shifts are backed up to their own Supabase rows (RLS-scoped per user).

### Privacy manifest (`PrivacyInfo.xcprivacy`)

Both binaries ship one: `DeliveryStat/PrivacyInfo.xcprivacy` and
`DeliveryStatLiveActivity/PrivacyInfo.xcprivacy`, each in the target's **Copy Bundle
Resources** phase. Without it, uploads fail with `ITMS-91053`.

Both declare only the UserDefaults required-reason API (`CA92.1`): the sync
journal, the dev switches, the cached Apple sign-in name and the app-group state
mirror all live in `UserDefaults`. `NSPrivacyTracking` is `false` — there is no
advertising SDK and no cross-app tracking.

`NSPrivacyCollectedDataTypes` is intentionally empty: the app collects nothing
on its own. The cloud sync the user opts into (email, precise location inside the
uploaded shift) must still be declared in the **App Store Connect privacy
label**; the manifest and the label are maintained separately.

If a required-reason API is added later (file timestamps, disk space, system
boot time), its reason code must be added to both manifests.

---

## Troubleshooting

| Symptom | Cause / fix |
|---|---|
| `No signing certificate "iOS Development" found` | Add the Apple ID in Xcode → Accounts, or pass `-allowProvisioningUpdates` (CI script already does) |
| `Failed to register bundle identifier` | Bundle ID already taken by another team — pick a new one |
| `Provisioning profile doesn't include the App Groups entitlement` | Create `group.com.negahadan.deliverystat` on the Developer portal and enable the App Groups capability on **both** the app and extension targets |
| Extension target fails to sign | Give the extension the same Team and App Group as the app; its bundle ID must be `com.negahadan.deliverystat.liveactivity` |
| Live Activity card is empty or missing | Make sure the embedded extension is present in the built `.app` (`PlugIns/DeliveryStatLiveActivity.appex`) and Live Activities are allowed in iOS Settings |
| Background route stops when the screen locks | Grant **Always** location, keep the `location` background mode, and allow Background App Refresh |
| App Group container is `nil` in the simulator | Sign in with your Team and enable the App Group; the app falls back to a `UserDefaults` mirror and the Live Activity does not need the container |
| `Untrusted Developer` on launch | Trust the cert under Settings → General → VPN & Device Management |
| Phone doesn't appear in Xcode | Unlock it, tap Trust, same Wi-Fi/USB, Developer Mode on (iOS 16+) |
| App launches then dies after 7 days | Free provisioning expired — install again with a paid account or TestFlight |
| `xcodebuild: error: Unable to find a destination` | Pass `-destination 'generic/platform=iOS'` (the scripts do) |
| CI: `Resource not accessible by integration` | Repo workflow permissions: Settings → Actions → General → read/write |
