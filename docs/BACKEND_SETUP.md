# Backend setup – Supabase, Google Cloud, Apple, hCaptcha

Ez a dokumentum a Supabase Auth + sync backend kézi beállításait gyűjti össze:
a Supabase / Google Cloud / Apple Developer / hCaptcha dashboardokon
elvégzendő lépéseket, valamint a `Config/Secrets.xcconfig` kitöltését.

A repóban már megtörtént:

- a három SPM csomag hozzáadása és pinelése,
- `Config/Base.xcconfig` + `Config/Secrets.example.xcconfig` + gitignore,
- a Supabase / Google / hCaptcha kulcsok helye az `Info.plist`-ban,
- a Sign in with Apple entitlement és Xcode capability bejegyzés.

A lenti lépésekhez Supabase, Google Cloud, Apple Developer és hCaptcha
fiókok/dashboardok kellenek, ezért ezeket kézzel kell elvégezni. A DB/sync és a
migrációk üzembe helyezését lásd:
[`SUPABASE_SYNC_DEPLOY.md`](SUPABASE_SYNC_DEPLOY.md).

---

## 1. `Config/Secrets.xcconfig` kitöltése

A repóban van egy üres `Config/Secrets.xcconfig` (gitignore-olt). Töltsd ki a
`Config/Secrets.example.xcconfig` alapján:

```xcconfig
SUPABASE_URL = https:/$()/YOUR-PROJECT-REF.supabase.co
SUPABASE_ANON_KEY = sb_publishable_...

GOOGLE_WEB_CLIENT_ID = ....apps.googleusercontent.com
GOOGLE_IOS_CLIENT_ID = ....apps.googleusercontent.com
GOOGLE_REVERSED_CLIENT_ID = com.googleusercontent.apps....

HCAPTCHA_SITE_KEY = ...
HCAPTCHA_DOMAIN = https:/$()/YOUR-PROJECT-REF.supabase.co
```

Miért `https:/$()/`? Az `.xcconfig` a `//`-t kommentnek tekinti. Az üres `$()`
miatt a végeredmény helyes `https://...` lesz.

Ezek a build settingek bekerülnek az app `Info.plist`-jába:

| Info.plist kulcs | Forrás |
|---|---|
| `SUPABASE_URL` | `SUPABASE_URL` |
| `SUPABASE_KEY` | `SUPABASE_ANON_KEY` |
| `GIDClientID` | `GOOGLE_IOS_CLIENT_ID` |
| `GOOGLE_SERVER_CLIENT_ID` | `GOOGLE_WEB_CLIENT_ID` |
| `HCaptchaKey` | `HCAPTCHA_SITE_KEY` |
| `HCaptchaDomain` | `HCAPTCHA_DOMAIN` |
| `CFBundleURLTypes[0].CFBundleURLSchemes[0]` | `GOOGLE_REVERSED_CLIENT_ID` |

> A service role key **soha** nem kerülhet az appba vagy a repóba. Csak Edge
> Function secret lehet.

A `Config/Secrets.xcconfig` hiányában is buildelhető a projekt (a
`Base.xcconfig` opcionális `#include?`-tal húzza be), de a Supabase/Google
műveletek üres kulcsokkal nem fognak működni.

---

## 2. Supabase dashboard

Projekt létrehozása után (javasolt régió: EU):

### 2.1 Authentication → Providers

- **Email**: enabled.
- **Confirm email**: **OFF – kötelező.** Az app regisztrációnál azonnali
  sessiont vár; ha ez be van kapcsolva, a regisztráció hibát ad (nem küld
  megerősítő e-mailt és nem hoz létre félkész fiókot a felhasználónak).
- **Apple**: enabled.
  - Client IDs: `com.negahadan.deliverystat`
  - Natív-only flow: **nem** kell Services ID, `.p8` kulcs vagy 6 havonta
    rotált secret.
- **Google**: enabled.
  - Client IDs, **ebben a sorrendben**:
    1. a Google Cloud **Web application** client ID,
    2. a Google Cloud **iOS** client ID.
  - **Skip nonce check**: **ON** (a supabase-swift natív iOS flow-hoz).

### 2.2 Authentication → Attack Protection / CAPTCHA

- **Enable CAPTCHA protection**: ON.
- Provider: **hCaptcha**.
- Secret: a hCaptcha dashboardon kapott secret.
- Mód: **Always Challenge** (ez az ingyenes csomagban nem állítható át; az app
  ezért látható, teljes képernyős hCaptcha-challenge-et jelenít meg).
- Theme: dark, locale: `hu`.

### 2.3 Authentication → Rate limits

Állíts be ésszerű limiteket az emailes signup / signin / token request
végpontokra. A kliensoldali cooldown (3 hibás próba után ~30 mp) az appban már
megvan.

### 2.4 Project Settings → API

- **Project URL** → `SUPABASE_URL`
- **Publishable key** (vagy a régi anon key) → `SUPABASE_ANON_KEY`

A `service_role` kulcsot ne másold ki az app konfigjába.

### 2.5 URL Configuration

Az appban nincs magic link és nincs self-service jelszó-visszaállítás, ezért
app deep link / redirect URL beállítás nem kötelező. A Google Cloud redirect
URI és a Supabase provider callback ettől függetlenül kell (lásd 3. pont).

### 2.6 Data API

A `shifts` tábla, az RLS és a grantek a `supabase/migrations` alatt már
megvannak (lásd [`SUPABASE_SYNC_DEPLOY.md`](SUPABASE_SYNC_DEPLOY.md)), és a
kliens (`SyncCoordinator`) használja is őket. Indulás előtt ellenőrizni kell,
hogy a `public` séma szerepel-e a Data API exposed sémák között, és hogy az
`anon` role nem kap hozzáférést.

### 2.7 Tester fiók / DevMode

A Developer Mode (szimulált GPS, teleport, rendelésjelölés) csak bejelentkezett,
kijelölt tester fiókkal érhető el; vendég módban vagy sima fiókkal nem látszik.

1. Dashboard → **Authentication → Users** → válaszd ki a tester fiókot.
2. **App Metadata** (raw JSON) → `{ "dev_mode": true }` → mentés.
   (Alternatíva: Admin API `PUT /auth/v1/admin/users/{id}` `service_role`
   kulccsal; a `service_role` kulcs soha ne kerüljön kliensbe vagy build
   artifactba.)
3. Visszavonás: a `dev_mode` flag törlése vagy `false`-ra állítása.

Fontos:
- **Kizárólag `app_metadata`**, soha ne `user_metadata`: a kliens a saját
  `user_metadata`-jét módosíthatja (`updateUser`), így bárki magának adhatna
  DevMode-ot.
- Csak a szó szerinti JSON `true` számít; hiányzó / `false` / bármi más nem
  tester.
- A változás a következő app-indításnál (a launch egyszeri `refreshSession()`
  hívása) vagy token-frissítésnél érvényesül.
- A DevMode bekapcsolása a Beállításokban jelszó nélkül történik; a beállítás
  felhasználónként tárolódik, kijelentkezéskor kikapcsol, és csak ugyanazon
  tester fiók visszajelentkezésekor áll vissza. A Dashboardon visszavont flag
  törli a tárolt állapotot, így visszaadás után újra be kell kapcsolni.
- Supabase-konfiguráció nélküli (csak vendég módú) buildben nincs session,
  ezért ott a DevMode sem érhető el.

---

## 3. Google Cloud

1. Hozz létre / válassz egy projektet a Google Cloud Console-ban.
2. **OAuth consent screen**:
   - User type: External (tesztmódban elég test user),
   - App name: `DeliveryStat`,
   - Support email, developer contact,
   - Scopes: `openid`, `email`, `profile`.
3. **Credentials → Create OAuth client ID → Web application**
   - Név: `DeliveryStat Supabase`
   - Authorized redirect URI:
     `https://<PROJECT-REF>.supabase.co/auth/v1/callback`
   - Ez lesz a `GOOGLE_WEB_CLIENT_ID`, és ez kerül első helyre a Supabase
     Google provider Client IDs listájában.
4. **Credentials → Create OAuth client ID → iOS**
   - Bundle ID: `com.negahadan.deliverystat`
   - Ez lesz a `GOOGLE_IOS_CLIENT_ID`.
   - A reversed client ID (`com.googleusercontent.apps....`) lesz a
     `GOOGLE_REVERSED_CLIENT_ID`, ami az `Info.plist` URL scheme-je.
5. A Supabase Google providernél a web client ID legyen az **első**, utána az
   iOS client ID, és a **Skip nonce check** legyen bekapcsolva.

---

## 4. Apple Developer

1. [Apple Developer](https://developer.apple.com/account) → Certificates,
   Identifiers & Profiles → **Identifiers**.
2. App ID: `com.negahadan.deliverystat`
   → Capabilities → **Sign in with Apple** → Enable → Save.
3. Xcode-ban a **DeliveryStat** target → Signing & Capabilities:
   - válaszd ki a Team-et,
   - az App Groups mellett a **Sign in with Apple** capability már be van
     jegyezve a projektbe/entitlementbe; ha az Xcode mégis újra kéri,
     add hozzá a `+ Capability` gombbal.
4. A provisioning profile-t Xcode automatikus signing mellett újragenerálja.
   A Live Activity extension App ID-jának nem kell Apple Sign In.

Az entitlement a repóban:

```xml
<key>com.apple.developer.applesignin</key>
<array>
    <string>Default</string>
</array>
```

---

## 5. hCaptcha

1. Regisztrálj a [hCaptcha dashboardon](https://dashboard.hcaptcha.com/).
2. Hozz létre egy site-ot:
   - Hostname/domain: a Supabase projekted domainje (az email flow
     szerveroldali ellenőrzése miatt),
   - Sitekey → `HCAPTCHA_SITE_KEY`,
   - Secret → Supabase → Authentication → Attack Protection → CAPTCHA.
3. A natív iOS megjelenítéshez a `HCaptcha` SPM product készíti a widgetet;
   ezt a `Services/CaptchaService.swift` használja (a sitekey és a domain az
   `Info.plist`-en keresztül jön a `Config/Secrets.xcconfig`-ból). A hCaptcha
   ingyenes csomagjában a sitekey „always challenge” típusú, ezért a SDK
   látható, teljes képernyős WebView-ban jeleníti meg a challenge-et.

---

## 6. Kézi teendők összefoglalója

- [X] `Config/Secrets.xcconfig` kitöltése (Supabase URL + publishable key,
      Google web/iOS client ID + reversed ID, hCaptcha sitekey/domain).
- [P] Supabase: email confirm OFF, Apple + Google provider, Google skip nonce,
      hCaptcha + rate limits, API kulcsok.
- [X] Google Cloud: consent screen, web OAuth client (Supabase callback),
      iOS OAuth client (`com.negahadan.deliverystat`).
- [] Apple Developer: App ID Sign in with Apple capability engedélyezése.
- [P] hCaptcha: sitekey + secret, secret a Supabase CAPTCHA beállításban.

A kliensoldali kód (auth, sync, DB migrációk és a `delete-account` Edge
Function) már a repóban van: `SupabaseConfig`, `AccountStore`,
`LaunchGateView`, `AuthView`, a sync réteg. A futtatáshoz már csak a fenti
dashboard-beállítások és a `Config/Secrets.xcconfig` kitöltése kell. A DB/sync
üzembe helyezését lásd: [`SUPABASE_SYNC_DEPLOY.md`](SUPABASE_SYNC_DEPLOY.md).
