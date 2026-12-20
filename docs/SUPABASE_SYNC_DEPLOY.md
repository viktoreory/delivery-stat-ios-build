# Supabase DB, sync és Edge Function – üzembe helyezés

Ez a dokumentum a kód elkészülte utáni kézi lépéseket tartalmazza. A Swift
kliens, a szinkron és az auth UI már a repóban van; itt a Supabase oldali
dolgokat kell egyszer beállítani.

## 1. Migráció alkalmazása

A migrációk (`supabase/migrations/`):

- `20261212000000_create_shifts.sql` – tábla, indexek, `updated_at` trigger, RLS, grantek,
- `20261220000000_add_manual_drop_count.sql` – kézzel felvett műszakok leadásszáma (`manual_drop_count`) és nem-negatív constraint,
- `20261220000100_harden_shifts_privileges.sql` – least-privilege grantek (`authenticated`: csak SELECT/INSERT/UPDATE/DELETE, `anon`: semmi) és a trigger függvény search_path/EXECUTE hardening.

Két lehetőség:

### Supabase CLI

```bash
supabase link --project-ref <project-ref>
supabase db push
```

### SQL Editor

Nyisd meg a Supabase dashboard **SQL Editor** oldalát, másold be a migráció
tartalmát, és futtasd le.

Ez létrehozza:

- a `public.shifts` táblát,
- a `user_id + started_at` és `user_id + updated_at` indexeket,
- az `updated_at` triggert,
- az RLS policy-ket,
- az explicit `authenticated` grantokat, és elveszi az `anon` hozzáférést.

## 2. Data API ellenőrzés

Supabase → **Project Settings → API**:

- a **public** séma legyen az exposed schemák között,
- az `anon` role **ne** kapjon hozzáférést a `shifts` táblához,
- a `service_role` kulcs ne kerüljön a mobil appba.

## 3. `delete-account` Edge Function

A függvény:

`supabase/functions/delete-account/index.ts`

Deploy:

```bash
supabase functions deploy delete-account
```

Secret beállítás (csak a szerveren):

```bash
supabase secrets set \
  SUPABASE_URL=https://<project-ref>.supabase.co \
  SUPABASE_ANON_KEY=<publishable-or-anon-key> \
  SUPABASE_SERVICE_ROLE_KEY=<service-role-key>
```

A függvény a hívó JWT-jét ellenőrzi, majd service role-lal törli az auth
usert. A `shifts.user_id` FK `on delete cascade`, ezért a felhasználó sorai is
törlődnek. A fiók törlésekor az app a **helyi** műszakokat is törli
(`AppState.clearLocalShifts`), hogy ne öröklődjenek a következő fiókhoz; a más
fióktól származó, karanténban lévő sorok szintén törlődnek.

A függvény csak `POST`-ot fogad el (minden más `405`), a CORS nem `*`:
`ALLOWED_ORIGIN` beállítása nélkül egyáltalán nincs `Access-Control-Allow-Origin`
fejléc, mert az iOS app natív kliens (nincs Origin). Böngészős kliens esetén:

```bash
supabase secrets set ALLOWED_ORIGIN=https://<sajat-origin>
```

A törlések naplózva vannak (`console.log`, `event: "delete-account"`, user id +
időbélyeg) – a Supabase Function logs-ban látszanak.

## 4. Auth beállítások (emlékeztető)

- Email provider: ON, **Confirm email OFF – kötelező.** Az app nem támogat
  megerősítéses folyamatot: regisztrációnál sessiont vár, és ha a szerver mégis
  „user without session” választ ad, hibát jelez (a logban megmondja, hogy a
  Confirm email be van kapcsolva).
- Apple provider: Client ID = `com.negahadan.deliverystat` (natív only).
- Google provider: web client ID első, iOS client ID második, **Skip nonce
  check ON**.
- hCaptcha: a sitekey a `Config/Secrets.xcconfig`-ban, a secret a Supabase
  CAPTCHA beállításában.
- Amíg a hCaptcha nincs bekötve, a Supabase CAPTCHA-t hagyd kikapcsolva, különben
  az emailes auth nem fog menni.

## 5. Sync működése röviden

- Az aktív műszak mindig device-local; lezárás után kerül fel.
- Lezárt műszak létrejötte/módosítása dirty jelölést kap.
- Törlés soft delete + tombstone.
- Sync sorrend: tombstone push → remote pull/merge → dirty push.
- Konfliktus: **egy óra, egy időskála**. A szerver `updated_at`-jét a trigger
  a saját órájával írja felül, ezért a merge nem a szerver-időbélyeget
  hasonlítja a helyihez: a journal `uploadedUpdatedAt[id]` mezője tárolja,
  milyen helyi `updatedAt`-et ismer már a felhő. Ha a helyi stamp ettől
  eltér, a helyi a frissebb; ha egyezik, a remote nyer. Óraeltérés így nem tud
  rossz győztest választani.
- A pull lapozott (40 sor), a route is a sorban utazik 1.0-ban.
- Hiba esetén a státusz `.error`, a Beállításokban látszik; foregroundon és a
  „Most szinkronizál” gombbal újrapróbálható.
- Fiókváltás: az első fióknál a vendég-adatok felmennek; minden későbbi
  fióknál a helyi műszakok **karanténba** kerülnek (`SharedState.
  quarantinedShifts`), nem jelennek meg a felületen és nem mennek fel a
  felhőbe. Ha visszalép az eredeti fiók (A → B → A), a karantén feloldódik; a
  pull akkor is feloldja, ha a sor a jelenlegi fiók felhőjében létezik.

## 6. Gyors ellenőrzés két tesztuserrel

1. Regisztrálj két emailes usert (A és B).
2. A-val hozz létre egy lezárt műszakot, várd meg a szinkront, majd jelentkezz
   be B-vel.
3. B-nek nem szabad látnia A műszakját (RLS).
4. B-vel hozz létre egy műszakot, majd A-val ellenőrizd, hogy csak a sajátját
   látja.
5. Törölj egy műszakot A-val; a remote sor `deleted_at`-et kap, és a másik
   eszközön eltűnik.
6. Másold a helyi state-et egy második eszközre / telepítésre, jelentkezz be
   ugyanazzal a userrel, és ellenőrizd a teljes restore-t.

## 7. Ha valami nem működik

- **Üres Supabase URL/key**: töltsd ki a `Config/Secrets.xcconfig`-ot, majd
  buildeld újra az appot (`Info.plist` build időben kapja az értékeket).
- **Email auth captcha hibát ad**: kapcsold ki ideiglenesen a Supabase CAPTCHA-t,
  vagy állítsd be a hCaptcha sitekey/secret párost.
- **Apple login nem indul**: az Apple Developer App ID-n engedélyezni kell a
  Sign in with Apple capability-t, és a provisioning profile-t újra kell
  generálni. A kód és az entitlement már készen van.
- **Google login nem indul**: ellenőrizd a Google Cloud iOS client bundle ID-t,
  a reversed client ID-t és a Supabase provider client ID sorrendjét.
- **Sync 401/403**: a session lejárt, vagy a migráció/RLS/grant hiányzik.
