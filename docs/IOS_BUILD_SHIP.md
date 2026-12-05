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
| A unique bundle identifier | Identifies *your* app to Apple | Set to `com.negahadan.deliverystat`; change it in Xcode or in `project.pbxproj` |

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
| **D. CI only** (already configured here) | $0 within free minutes | Compile check on every push; signed `.ipa` with paid account | Vibe-coding loop |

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
5. Plug in the iPhone, unlock it, tap **Trust**, enable **Developer Mode**
   (Settings → Privacy & Security → Developer Mode → restart).
6. Select the phone as the run destination and press **Run**.
7. First launch fails with "Untrusted Developer": Settings → General →
   VPN & Device Management → trust your Apple ID certificate.

Limits with a free account: **7-day** provisioning, max **3 apps** and 10 App IDs
per 7 days, no TestFlight, no Ad Hoc, no push/associated-domains entitlements.

---

## Route B — paid membership + TestFlight (recommended)

### One-time setup

1. Enroll at <https://developer.apple.com/programs/> ($99/yr, personal account is fine).
2. In **App Store Connect → Apps → +** create a new app:
   - Platform iOS, name `DeliveryStat` (must be globally unique; `DeliveryStat NHD` works),
   - Primary language, SKU (any string), **Bundle ID** = the one in the project.
3. Note your **Team ID** (Membership details page, 10 characters).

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

Pick a macOS image with **Xcode 15 or newer** preinstalled (macOS 14 + Xcode 16
is ideal; Xcode 16 supports iOS 17 deployment targets). Upload this folder with
`scp`/Git, sign in with your Apple ID in Xcode, then follow Route A or B steps.

Budget tip: do the fiddly signing setup once on a paid hour, then push commits
to GitHub and let CI archive; you rarely need the Mac afterwards.

---

## Route D — CI (already wired up here)

`.github/workflows/ios-ci.yml` does two things:

- **On every push/PR:** compiles Debug (simulator) and Release (device, unsigned)
  on a `macos-15` runner. No secrets, no Apple account needed. This is your
  "does it still build?" gate.
- **On manual dispatch, when enabled:** archives and exports a signed `.ipa`.

Free-tier math: macOS minutes bill at **10×**. Private repo allowance of
2,000 min/month ≈ **200 macOS minutes**. Public repos are free. Each run here
takes ~2–4 minutes.

### Get it onto GitHub

The project is already a git repo with an initial commit. From the project root:

```powershell
./scripts/publish-to-github.ps1
```

That signs you in with `gh` (browser), creates a **private** repo, pushes `main`,
and opens it. Then watch **Actions → iOS build** for the first compile.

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

## Windows-side checks before you push

These catch problems without a Mac:

```powershell
# JSON/plist assets parse
Get-ChildItem -Recurse -Filter *.json | ForEach-Object {
  Get-Content $_.FullName -Raw | ConvertFrom-Json | Out-Null; "ok $($_.Name)"
}

# every source file referenced by the project exists
$p = Get-Content DeliveryStat.xcodeproj\project.pbxproj -Raw
[regex]::Matches($p, 'path = ([^;]+\.swift);') |
  ForEach-Object { $_.Groups[1].Value.Trim('"') } |
  Where-Object { -not (Test-Path "DeliveryStat\$_") -and -not (Test-Path "DeliveryStat\Views\$_") } |
  ForEach-Object { "MISSING: $_" }

# design reference
start preview\index.html
```

---

## App Store submission (only if you want it public)

Not required for personal use. If you do want it listed: the app currently
contains **static placeholder content** (see README) — App Review rejects
"app appears incomplete / no real functionality". Real features, a privacy
policy URL, and screenshots are required first.

---

## Troubleshooting

| Symptom | Cause / fix |
|---|---|
| `No signing certificate "iOS Development" found` | Add the Apple ID in Xcode → Accounts, or pass `-allowProvisioningUpdates` (CI script already does) |
| `Failed to register bundle identifier` | Bundle ID already taken by another team — pick a new one |
| `Untrusted Developer` on launch | Trust the cert under Settings → General → VPN & Device Management |
| Phone doesn't appear in Xcode | Unlock it, tap Trust, same Wi-Fi/USB, Developer Mode on (iOS 16+) |
| App launches then dies after 7 days | Free provisioning expired — install again with a paid account or TestFlight |
| `xcodebuild: error: Unable to find a destination` | Pass `-destination 'generic/platform=iOS'` (the scripts do) |
| CI: `Resource not accessible by integration` | Repo workflow permissions: Settings → Actions → General → read/write |
