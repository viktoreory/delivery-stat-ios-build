# Ismert hibák

> Teljes projektátvizsgálás: 2026-12-13. A lista a bejelentett hibákkal kezdődik,
> majd a kód, a Supabase-oldal, az előnézet és a dokumentáció átnézésekor talált
> hibák következnek. Minden tételnél külön javítási javaslat szerepel.
>
> **Állapot (2026-12-24):**
> - **Javítva:** #1–#50. Ahol a tételnél
>   `**Állapot:** javítva (dátum)` és `**Javítás:**` blokk szerepel, ott a
>   javítás meg is történt (a CI `xcodebuild test` futtatja a hozzá tartozó
>   teszteket). A #1–#21 tételeknél a részletes állapot a lenti
>   „Javítások állapota (2026-12-15)” táblázatban van.
> - **Nyitva:** #51 – a 2026-12-20-i **éles használat** hibái a fájl végén,
>   az „Éles használat” szakaszban.
>
> A „Javasolt javítási sorrend” és a „Megjegyzés a teszteléshez” szakasz a
> javítások előtti állapotot rögzíti (történeti dokumentum); a
> `docs/BUGFIX_PLAN.md` a #1–#41 2026-12-15-i javítási terve és naplója.

---

## 1. Bejelentett hiba – a regisztráció gomb nem regisztrál, a gombok felcserélődnek

**Tünet:** bejelentkezés nélküli (vendég) használatnál, ha a beállításokból próbál
bejelentkezni a felhasználó, a regisztráció gomb megnyomása után kijelentkezett
állapotban marad. Újbóli próbálkozás esetén a login és a register gombok
felcserélődnek.

**Érintett hely:**
- `DeliveryStat/Views/Auth/AuthView.swift` – `signInButton` (338–349. sor),
  `switchModeButton` (351–361. sor), `submitEmail()` (479–522. sor)
- `DeliveryStat/Views/SettingsView.swift` – a `.settings` módú sheet (90–95. sor)
- `preview/index.html` – `#mockAuthPrimary` / `#mockAuthToggle` (2538–2539. sor),
  `renderMockAuth()` (4762–4772. sor), `toggleMockSignUp` kezelés (4959–4962. sor)

**Ok:**
1. A két gomb (`signInButton`, `switchModeButton`) **teljesen egyforma méretű és
   stílusú**, ezért a másodlagos gomb is valódi műveletnek látszik. Valójában a
   „Regisztráció 🔐” gomb csak átbillenti az `isSignUp` kapcsolót, és nem küldi
   be az űrlapot – ezért a felhasználó továbbra is kijelentkezett marad.
2. A módváltás után a két gomb felirata felcserélődik (`isSignUp ? … : …`), ami
   pontosan a bejelentett „gombok felcserélődnek” jelenséget adja.
3. Ha a Supabase projektben a *Confirm email* be van kapcsolva, a regisztráció
   `.user` eredménnyel tér vissza, amit az `AccountStore.signUp` hibaként dob
   (`AccountStore.swift` 176–177. sor) – a felhasználó a formon marad, hibaüzenettel,
   de a fiókja létezik. Ez erősíti a „nem történt semmi” élményt.
4. Az előnézet mockja ugyanezt a hibás mintát másolja: a
   `toggleMockSignUp` csak feliratot cserél, nem regisztrál.

**Javítási javaslat:**
- Egyetlen elsődleges művelet-gomb maradjon (ami tényleg beküld), a módváltás
  legyen szöveges link: „Még nincs fiókod? Regisztrálj” / „Már van fiókod?
  Jelentkezz be”.
- A kártya tetején legyen egyértelmű cím: „Bejelentkezés” / „Új fiók
  létrehozása”, és a gomb ne legyen önmagát felcserélő.
- A regisztráció sikerét ne a formon maradással jelezzük: `AccountStore.signUp`
  `.user` esetén állítson be egy külön „erősítsd meg az e-mailt” állapotot
  (vagy kapcsold ki a Supabase-ben a Confirm emailt, és dokumentáld).
- Az auth sheet csak akkor záródjon be, ha `accountStore.isSignedIn == true`
  (lásd a 2. hiba javítását is).

---

## 2. Bejelentett hiba – bejelentkezés bármilyen adattal sikeresnek tűnik

**Tünet:** a bejelentkezés mindenfajta regisztráció nélkül, bármilyen adattal
sikeresnek tűnik: a felhasználó „bejelentkezett” státuszba kerül, és az email
formátumát sem ellenőrzi kötelezően.

**Érintett hely:**
- `DeliveryStat/Views/Auth/AuthView.swift` – `canSubmit` (52–58. sor),
  `submitEmail()` (479–522. sor)
- `DeliveryStat/Services/AccountStore.swift` – `signIn` (136–156. sor),
  `signUp` (158–187. sor), `signInWithApple` (191–213. sor),
  `signInWithGoogle` (215–237. sor)
- `preview/index.html` – `mockEmailAuth()` (4841–4852. sor),
  `completeMockSignIn()` (4829–4839. sor), Apple/Google gombok (2518–2530. sor)

**Ok:**
1. **Az előnézet mockja tényleg bármit elfogad.** A `mockEmailAuth()` csak azt
   nézi, hogy az e-mail és a jelszó nem üres, majd azonnal `completeMockSignIn()`-t
   hív, ami beállítja a „bejelentkezett” állapotot, és elmenti a localStorage-ba.
   Az Apple/Google mock gombok szintén azonnal sikeresnek jelölnek. A bejelentett
   jelenség tehát az előnézetben reprodukálható; a natív appban a mock nem fut.
2. A natív appban **nincs kliensoldali e-mail-formátum és jelszóhossz ellenőrzés**:
   a `canSubmit` csak azt nézi, hogy nem üres. Bármilyen karaktersorozat eljut a
   hálózati hívásig.
3. A `signIn`/`signUp`/`signInWithApple`/`signInWithGoogle` elején
   `guard !isBusy else { return }` áll (`AccountStore.swift` 138., 160., 193.,
   217. sor). Ez a `throws` függvényből **hiba nélkül, csendben visszatér**, így
   a `submitEmail` sikeresnek hiszi a műveletet, és `finish(skipped: false)`-jal
   bezárja az auth képernyőt – rossz esetben bejelentkezés nélkül.
4. A siker kritériuma a UI-ban nem az, hogy létrejött-e session, hanem hogy a
   hívás nem dobott hibát (`AuthView.swift` 511–512. sor).

**Javítási javaslat:**
- Validáld az e-mailt (pl. `NSDataDetector` vagy szigorú regex) és a jelszót
  (legalább 8 karakter) **a hálózati hívás előtt**, soron belüli hibaszöveggel.
- A `guard !isBusy` ágak dobjanak `AccountError`-t (pl. `.busy`), ne csendes
  `return`-nel lépjenek ki.
- A `finish` csak `accountStore.isSignedIn == true` esetén fusson le; egyébként
  maradjon nyitva a képernyő és mutasson hibát.
- Az előnézet mockjában is legyen ugyanaz a validáció, és a mock egyértelműen
  jelezze, hogy nem valódi bejelentkezés (pl. „előnézet – szimulált auth”).
- Ellenőrizd a Supabase Auth beállításokat: *Confirm email* és az anonim
  bejelentkezés ne adjon váratlan „sikeres” választ.

---

## Újonnan feltárt hibák

### 3. Más felhasználó helyi műszakjai feltöltődnek az új fiókba (adatkeveredés)

**Súlyosság:** kritikus (adatbiztonság)
**Hely:** `DeliveryStat/Services/SyncCoordinator.swift` – `handleSessionChange`
(123–149. sor), `syncAfterSignIn` (151–159. sor), `markAllClosedShiftsDirty`
(161–166. sor)

**Ok:** kijelentkezéskor a helyi műszakok szándékosan megmaradnak. Ha ezután egy
**másik** felhasználó (B) jelentkezik be ugyanazon az eszközön, a B UUID-je még
nincs benne a `journal.migratedUserIDs`-ben, ezért lefut a
`markAllClosedShiftsDirty()`, és az **A fiókhoz tartozó összes lezárt műszak**
is feltöltődik B felhőfiókjába. Ugyanez igaz a törölt fiók után maradt
`SyncJournal`-ra is (a `deleteAccount` nem üríti).

**Javítási javaslat:**
- Csak az első, vendég → fiók migrációt engedélyezd (`journal.lastUserID == nil`),
  illetve a műszakokon tárold a tulajdonos `user_id`-t, és szűrd a feltöltést.
- Fiókváltáskor kérdezz rá a korábbi fiók helyi adataira (törlés vagy megtartás),
  és a `SyncJournal`-t (`dirtyShiftIDs`, `deletedShiftIDs`, `lastUserID`)
  törléskor is ürítsd.
- Teszteset: A lezár egy műszakot → kijelentkezik → B bejelentkezik → B
  felhőjében nem jelenhet meg A műszaka.

---

### 4. A Live Activityből rögzített/leárt műszak hidegindítás után nem szinkronizálódik

**Súlyosság:** kritikus (néma adatvesztés a felhőben)
**Hely:** `DeliveryStat/Services/AppState.swift` – `init` (50–68. sor),
`reloadFromStore()` (466–508. sor); `SyncCoordinator.swift` 151–159. sor;
`DeliveryStat/Shared/ShiftActivity.swift` – `ShiftActivityActions`

**Ok:** az app indításkor a memóriába már a közös állapotot tölti be. A
`reloadFromStore()` a memóriabeli állapothoz hasonlít, ezért a Live Activity
által **az app leállítása alatt** létrehozott vagy lezárt műszak `syncTimestamp`-ja
„nem változott”, így nem kap `syncShiftChanged` jelölést. A `syncAfterSignIn`
csak felhasználónként egyszer jelöl mindent piszkosnak, tehát a Live Activityből
rögzített műszak soha nem kerül fel a felhőbe (legfeljebb ha a felhasználó később
szerkeszti).

**Javítási javaslat:**
- Induláskor jelöld piszkosnak az összes lezárt műszakot, amelynek
  `syncTimestamp > journal.lastSyncedAt` (vagy vezess be műszakonkénti
  `syncedAt`/revízió mezőt).
- Alternatív megoldás: a Live Activity action az App Groupban írjon egy „outbox”
  bejegyzést, amit az app induláskor feldolgoz és töröl.
- Teszt: Live Activityből lezárt műszak → app force-quit → app indítás → a műszak
  jelenjen meg a felhőben és egy másik eszközön.

---

### 5. Az app és a Live Activity actionjei felülírják egymás teljes állapotát (versenyhelyzet)

**Súlyosság:** magas (adatelvesztés)
**Hely:** `DeliveryStat/Shared/SharedStore.swift` – `load()` / `save()`
(23–53. sor); `DeliveryStat/Services/AppState.swift` – `persist()` (449–462. sor);
`DeliveryStat/Shared/ShiftActivity.swift` – `ShiftActivityActions`

**Ok:** a teljes `SharedState` egyetlen JSON-fájlba íródik, írási zár / merge
nélkül, két folyamatból (app + Live Activity action). Ha a Live Activity közben
leadást rögzít, az app egy `force: true` mentése (pl. műszak indítás/leállítás,
rendelés) figyelmen kívül hagyja a `changeToken` ellenőrzést, és felülírja a Live
Activity friss változását. Ugyanez fordítva is megtörténhet.

**Javítási javaslat:**
- Használj `NSFileCoordinator`-t (vagy app-group szintű lockot) az olvasás/írás
  körül, és írás előtt mindig töltsd be és merge-eld a tárolt állapotot.
- Műszak/esemény szintű tárolás (külön fájlok rekordonként) kiküszöböli a teljes
  állapot felülírását.
- Rövid távon: a `force` mentés is ellenőrizze a `changeToken`-t, és ha eltér,
  előbb `reloadFromStore()`, majd a strukturális változtatás újraalkalmazása.

---

### 6. Sérült vagy olvashatatlan állapotfájl → néma adatvesztés

**Súlyosság:** magas (adatelvesztés)
**Hely:** `SharedStore.swift` – `load()` (23–36. sor), `save()` (38–53. sor);
`AppState.swift` – `reloadFromStore()` (466–508. sor), `persist()`

**Ok:** a `load()` `try?`-tal dekódol, hiba esetén **üres `SharedState()`-et** ad
vissza. A `reloadFromStore()` ezt átveszi memóriába, majd a következő mentés
felülírja az eredeti fájlt és a UserDefaults tükröt. Egy pillanatnyi olvasási
hiba, félkész fájl vagy formátumváltás így az összes műszak elvesztéséhez vezet,
figyelmeztetés nélkül. A `save()` is `try?`-tal ír, így a sikertelen mentés sem
látszik.

**Javítási javaslat:**
- A `load()` adjon vissza opcionálist / `Result`-ot; hiba esetén az app **ne**
  írja felül a memóriabeli állapotot, és jelezze a felhasználónak.
- Őrizz meg `deliveryStat-state.bak` másolatot az utolsó sikeres mentésről, és
  próbáld visszaállítani; a `save()` hibáit naplózd.
- A `reloadFromStore()` csak sikeres betöltés után cserélje le a `state`-et.

---

### 7. Két különböző óra dönt a last-write-wins konfliktusban

**Súlyosság:** magas (rossz győztes, elveszett módosítás)
**Hely:** `Shared/SharedModels.swift` – `syncTimestamp` (264. sor);
`Services/RemoteShift.swift` (40–54. sor); `Services/SyncCoordinator.swift` –
`merge()` (303–348. sor); `supabase/migrations/20261212000000_create_shifts.sql`
– `touch_updated_at()` trigger (27–40. sor)

**Ok:** a push a kliens `updated_at` értékét küldi, de a DB trigger minden
insert/update esetén `now()`-ra írja át (szerveróra). A merge viszont a
**szerveres** `updated_at`-et hasonlítja a helyi `syncTimestamp`-hoz, ami a
**készülékórából** származik. Eltérő órák esetén a frissebb helyi módosítás
„régebbinek” látszódhat, és a régi remote sor nyer.

**Javítási javaslat:**
- Egy óra legyen a forrás: a merge kizárólag a szerver `updated_at`-jét
  használja (lokális összehasonlításnál is a legutóbbi ismert szerver-időbélyeg),
  vagy vezess be külön `revision`/`client_updated_at` mezőt.
- Optimista zárolás: a push csak akkor írjon, ha a remote `updated_at` megegyezik
  a pull során látottal; konfliktusnál explicit merge.

---

### 8. Párhuzamos szinkronkérés csendben elveszik

**Súlyosság:** közepes (késleltetett szinkron)
**Hely:** `SyncCoordinator.swift` – `performSync()` (170–171. sor)

**Ok:** `guard !isSyncing else { return }`. Ha épp fut egy szinkron, a közben
keletkező kérés (pl. két műszak gyors egymás utáni lezárása, vagy lezárás +
étterem szerkesztés) nem kerül sorba, csak a következő foreground/manual
triggerre fut le. Adat nem vész el (a dirty ID megmarad), de a felhő sokáig
elavult lehet.

**Javítási javaslat:**
- Vezess be `pendingSync` jelzőt vagy egy `Task`-queue-t: a futó szinkron
  végén, ha közben érkezett kérés, fusson le még egy kör.
- Indíts szinkront a `markDirty`/`markDeleted` után is (ne csak a hívónál).

---

### 9. Lejárt vagy visszavont session „bejelentkezve” marad

**Súlyosság:** közepes
**Hely:** `Services/AccountStore.swift` – `restoreSession()` (93–102. sor)

**Ok:** ha a `client.auth.session` hívás bármilyen okból hibázik, a kód
megtartja a korábbi `currentSession`-t (hogy offline ne jelentkezzen ki). Ez
azonban a **visszavont / lejárt refresh token** esetén is így történik: a UI
bejelentkezettnek látszik, de minden szinkron `.error` lesz, és a felhasználó nem
kap útmutatást.

**Javítási javaslat:**
- Különböztesd meg a hálózati hibát (`URLError`) az auth hibától
  (`AuthError`): utóbbi esetén töröld a sessiont, és jelenjen meg
  „A munkamenet lejárt, jelentkezz be újra”.
- Ismételt szinkronhiba esetén a Beállításokban legyen „Újra bejelentkezés” CTA.

---

### 10. E-mail-formátum és jelszóhossz ellenőrzés hiánya; nincs jelszó-megerősítés

**Súlyosság:** közepes
**Hely:** `AuthView.swift` – `canSubmit` (52–58. sor), `submitEmail()`
(479–522. sor); `AccountStore.swift` 136–187. sor

**Ok:** a bemenet csak „nem üres” szinten van ellenőrizve. Regisztrációnál nincs
„Jelszó megerősítése” mező, így egy elírt jelszó után – mivel 1.0-ban nincs
önkiszolgáló jelszó-visszaállítás – a fiók gyakorlatilag elveszik. A jelszó
minimális hossza (8) csak szerveroldalon érvényesül.

**Javítási javaslat:**
- Kliensoldali e-mail-regex / `NSDataDetector`, és legalább 8 karakteres jelszó.
- Regisztrációnál második jelszómező + egyezés-ellenőrzés.
- Hibaüzenet a mezők alatt, ne csak a form alján; a gomb addig maradjon
  letiltva, amíg a bemenet érvénytelen.

---

### 11. A Google gomb akkor is aktív, ha a Google nincs beállítva

**Súlyosság:** közepes (rossz hibaüzenet)
**Hely:** `AuthView.swift` – `providerButtons` (189–223. sor); a
`SupabaseConfig.isGoogleConfigured` / `GoogleSignInCoordinator.isConfigured`
sehol nincs használva a nézetben

**Ok:** a Google gomb csak a Supabase konfigurációtól és a `isBusy`-tól függ.
Hiányzó `GIDClientID` esetén a felhasználó egy értelmetlen „nincs beállítva”
hibát kap egy olyan gombra, amit el sem kellett volna érnie.

**Javítási javaslat:**
- `GoogleSignInCoordinator.isConfigured` alapján rejtsd el vagy tiltsd le a
  gombot, esetleg magyarázó szöveggel.
- Ugyanezt fontold meg az Apple gombra, ha az entitlement hiányzik.

---

### 12. Payout és étteremnév minden leütésre mentődik és szinkronizál

**Súlyosság:** közepes (felesleges írás/hálózat, hibás „utolsó módosítás”)
**Hely:** `Views/HistoryView.swift` – payout `onChange` (336–340. sor),
`onAppear` (333–335. sor), `restaurantBinding` (541–550. sor);
`Services/AppState.swift` – `setPayout` (224–232. sor),
`setEventRestaurant` (211–222. sor)

**Ok:** a payout mező minden karakterre `setPayout`-ot hív, ami
`persist(force: true)`-t és (lezárt műszaknál) `syncShiftChanged`-et indít.
Ráadásul a detail nézet megnyitásakor az `onAppear` beállítja a `payoutText`-et,
ami `onChange`-et vált ki akkor is, ha az érték nem változott – így egy
előzmény megnyitása máris módosítja az `updatedAt`-et és újra feltölti a
műszakot. Az étteremnévnél ugyanez karakterenként: minden leütés egy
pull+push szinkront indít.

**Javítási javaslat:**
- Különítsd el a szerkesztés alatti szöveget a modelltől; mentés
  `onSubmit`/fókuszvesztéskor, esetleg 0,5–1 s debounce-szal.
- A `setPayout`/`setEventRestaurant` legyen no-op, ha az érték nem változott
  (mélyebb összehasonlítás), és ne növelje a `changeToken`-t feleslegesen.
- Az `onAppear` ne írjon vissza a modelbe.

---

### 13. Payout túlcsordulás és formázatlan érték

**Súlyosság:** alacsony
**Hely:** `HistoryView.swift` 336–340. sor; `ShiftEngine.setPayout`
(137–151. sor)

**Ok:** `Int(digits)` túl hosszú bemenetnél `nil`-t ad, amire a kód **törli** a
payoutot. A `ShiftEngine` 100 000 000-ra csonkol, de ezt a szövegmező nem tükrözi,
így a megjelenített és a tárolt érték eltérhet; vezető nullák is megmaradnak.

**Javítási javaslat:**
- Max. 8 számjegy engedélyezése, a bemenet és a modell azonos csonkolása,
  ezres elválasztásos megjelenítés szerkesztés közben is.

---

### 14. Térkép: engedélykártya precedenciahiba

**Súlyosság:** alacsony
**Hely:** `Views/MapView.swift` 34–35. sor

**Ok:** `if !appState.isDevMode, status == .denied || status == .restricted`
Swiftben `(!isDevMode && denied) || restricted`-ként értékelődik, tehát
`.restricted` esetén DevMode-ban is megjelenik a „Helyhozzáférés kikapcsolva”
kártya.

**Javítási javaslat:**
`if !appState.isDevMode, [.denied, .restricted].contains(appState.authorizationStatus) { … }`

---

### 15. Statisztika: a „Legjobb napok” nem követi a kiválasztott időszakot

**Súlyosság:** alacsony (félrevezető adat)
**Hely:** `Views/StatisticsView.swift` – `bestDays` (86–109. sor) vs.
`filteredShifts` (28–43. sor), `dailyStats` (72–84. sor)

**Ok:** a Hét/Hónap/Összes választó a felső kártyákat szűri, de a
`bestDays` az `appState.state.allShifts`-ból dolgozik, a napi grafikon pedig
mindig az utolsó 7 napot mutatja. „Hét” kiválasztásakor is egy teljesen más
időszak rangsora látszik.

**Javítási javaslat:**
- A `bestDays` a `filteredShifts`-ből számoljon, vagy a kártya címkéje
  egyértelműen „Összes idő” legyen; a grafikonnál jelezd, hogy „Utolsó 7 nap”.

---

### 16. hCaptcha: párhuzamos hívásnál `nil` token, csendben captcha nélkül

**Súlyosság:** közepes (biztonság)
**Hely:** `Services/CaptchaService.swift` 23–27. sor

**Ok:** `guard !isPresenting else { return nil }` – ha épp fut egy ellenőrzés,
a második hívás `nil` tokent ad, amit az auth „nincs captcha” esetként kezel.
Gyors dupla koppintásnál így a CAPTCHA-védelem kikerülhető; a hiba ráadásul nem
jelenik meg a felhasználónak.

**Javítási javaslat:**
- Párhuzamos hívásnál dobj hibát (pl. `.inProgress`), vagy várd meg a futó
  validációt (`inFlight Task`).
- A `nil` tokent csak akkor add vissza, ha a buildben tényleg nincs
  hCaptcha-konfiguráció.

---

### 17. DevMode jelszó a release binárisban

**Súlyosság:** magas (biztonság / App Store)
**Hely:** `Services/AppState.swift` – `DevControl`
(11–18. sor), `unlockDevMode` (299–304. sor)
**Állapot:** javítva (2026-12-24)

**Ok:** a régi DevMode-jelszó a forráskódban, ezáltal a kész binárisban volt; a
DevMode bárki számára elérhető volt, szimulált GPS-t, teleportot és hamis
rendelésrögzítést tett lehetővé, és a `UserDefaults`-ban tartósan bekapcsolva
maradt. Éles/App Store buildben ez nem maradhatott.

**Megjegyzés (2026-12-16):** terméktulajdonosi döntésre a Developer Mode az
éles (Release) buildben is elérhető, hogy a sideloadolt appban ugyanaz a
tesztműködés legyen (szimulált GPS, teleport, útvonal-igazítás, szín/vonal
elkülönítés, teleport kihagyása a távolságstatisztikából). A hozzáférés jelszóhoz
kötött; a binárisban csak sózott SHA-256 digest szerepel, nyílt jelszó nem.
Ez tudatos eltérés a korábbi „csak `#if DEBUG`” javítástól.

**Megjegyzés (2026-12-24):** a jelszavas védelem kikerült. A DevMode továbbra
is Release-ben marad, de hozzáférése kizárólag bejelentkezett, Supabase
`app_metadata.dev_mode == true` flaggel jelölt tester fiókhoz kötött; vendég és
sima fiók nem látja. A Supabase oldalon nincs séma-/RLS-/migrációs változás, a
flag beállítása Dashboardról történik (lásd `docs/BACKEND_SETUP.md`).

**Javítás:**
- `DevModePolicy` (`AccountStore.swift`): csak bejelentkezett tester
  (`userID != nil && isTester`) eligible; a mentett bekapcsolt állapot csak
  ugyanazon user visszatérésekor és még érvényes eligibility mellett áll vissza.
- `AccountStore.isDevModeTester`: kizárólag szó szerinti JSON `true` az
  `app_metadata.dev_mode` kulcsban (`AnyJSON.boolValue == true`), session nélkül
  `false`.
- `AccountStore.restoreSession()` a sikeres `auth.session` után egyszeri
  `refreshSession()`-t hív, hogy a Dashboardon adott/visszavont flag már a
  következő indításnál érvényesüljön; hiba esetén a cached session marad.
- `AppState`: a `DevControl` jelszó-só/digest/passwordMatches és a régi
  `enabledDefaultsKey` törölve; a legacy `deliveryStat.devMode.enabled` kulcsot
  az `init` takarításként törli, a DevMode mindig kikapcsolva indul. Új
  `isDevModeEligible`, `applySessionDevModeAccess(userID:isTester:)`,
  per-user `enabledForUserID` tárolás (`deliveryStat.devMode.enabledForUserID`),
  `enableDevMode()`/`quitDevMode()` és csendes aktiváló/deaktiváló helperek.
  Sign-out / fiókváltás kikapcsol GPS-indítás és engedélykérés nélkül, a tárolt
  owner megmarad; nem-tester fiók nem örökli; a Dashboardon visszavont flag
  törli a tárolt ownert, így visszaadás után újra be kell kapcsolni.
- `DeliveryStatApp`: `syncDevModeAccess()` az `onAppear`-ban, valamint
  `onChange(of: accountStore.session?.user.id)` és
  `onChange(of: accountStore.isDevModeTester)` eseményekre.
- `SettingsView`: a jelszavas `DevModePasswordSheet` és a hozzá tartozó
  állapot/sheet törölve; a „Developer Mode” gomb csak eligible (bejelentkezett
  tester), nem aktív állapotban látszik, és közvetlenül `enableDevMode()`-ot hív.
- Preview (`preview/index.html`): nincs benne valódi auth, ezért a DevMode itt
  login és jelszó nélkül érhető el; a `#devPasswordDialog`, a `DEV_PASSWORD`
  konstans, a jelszó-függvények és -listenerek törölve, a gomb közvetlenül
  `enableDevMode()`-ot hív, a `ds-mock-devmode` localStorage perzisztencia marad.
- Tesztek: `DevModePolicyTests`, AppState DevMode tesztek a
  `SharedStoreTests`-ben; a régi jelszó-digest teszt törölve.
- Maradék kockázat: a gate kliensoldali, a védelmet a tester fiók hitelesítő
  adatai adják. Supabase-konfiguráció nélküli (csak vendég módú) buildben nincs
  session, ezért ott DevMode sem érhető el.

**Javítási javaslat (elavult, 2026-12-24):**
- Csak `#if DEBUG` buildben legyen elérhető a DevMode és a jelszó; Release-ben
  a menüpont se jelenjen meg.
- Ha release-ben is kell tesztmód, kapjon szerveroldali, egyszer használatos
  kódot, ne fix jelszót a kliensben.
- *(A fenti javaslatot a 2026-12-24-i, fiókhoz kötött `app_metadata.dev_mode`
  alapú megoldás váltotta fel; a DevMode Release-ben marad, jelszó nélkül.)*

---

### 18. Valódi kulcsok a `Secrets.example.xcconfig` sablonban

**Súlyosság:** közepes (konfiguráció-higiénia)
**Hely:** `Config/Secrets.example.xcconfig` 9–25. sor; ugyanezek élő értékkel
szerepelnek a `Config/Secrets.xcconfig`-ban is

**Ok:** a „minta” fájl a valódi Supabase projekt URL-t és publishable kulcsot,
Google OAuth client ID-kat és hCaptcha sitekey-t tartalmaz (a példa és az élő
konfiguráció gyakorlatilag azonos). A projekt jelenleg nem git repó, de a
`.gitignore` csak a `Secrets.xcconfig`-ot zárja ki; a minta commitolása a projekt
azonosítóit rögzíti, és ha a fájl valaha nyilvánosságra került, a kulcsokat
érdemes rotálni.

**Javítási javaslat:**
- A `Secrets.example.xcconfig`-ban `YOUR-PROJECT-REF`, `sb_publishable_...`,
  `....apps.googleusercontent.com`, `YOUR-SITEKEY` helyőrzők legyenek.
- Ellenőrizd, hogy a `Config/Secrets.xcconfig` valóban kimarad minden
  megosztásból; ha bizonytalan, rotáld a publishable kulcsot és a hCaptcha
  sitekey-t, valamint a Google iOS kliens azonosítót.

---

### 19. Live Activity pickup/dropoff némán nem csinál semmit, ha nincs pozíció

**Súlyosság:** alacsony (UX)
**Hely:** `DeliveryStat/Shared/ShiftActivity.swift` – `ShiftActivityActions.record`;
`Shared/ShiftEngine.swift` `addEvent` (110–133. sor)

**Ok:** a gombok csak `isActive`/`canDropoff` alapján engedélyezettek. Ha az aktív
műszakhoz még nincs `lastLocation`, az `addEvent` `nil`-t ad vissza, a Live
Activity pedig nem jelez vissza semmit.

**Javítási javaslat:**
- A Live Activity action adjon vissza `dialog`-ot („Nyisd meg az appot, hogy legyen
  GPS-pozíció”), és a gomb legyen letiltva `lastLocation == nil` esetén.

---

### 20. Dokumentációs pontatlanságok

**Súlyosság:** alacsony
**Hely:** `docs/IOS_BUILD_SHIP.md` 239. sor; `docs/PHASE0_SETUP.md` 125–129. és
190–191. sor

**Ok:**
- Az IOS_BUILD_SHIP azt írja: „The app contains no third-party analytics, ads or
  network calls.” Valójában van hálózati forgalom: Supabase auth/sync, Overpass
  (utcarészletek), `CLGeocoder` és `MKDirections`. Ez az App Store adatvédelmi
  leírásnál is félrevezető.
- A PHASE0_SETUP szerint a `shifts` tábla „a 4. fázisban készül”, és a hCaptcha
  kapcsán „itt még nincs Swift kód” – mindkettő elavult, a kód már a repóban van.

**Javítási javaslat:**
- Pontosítsd a hálózati partnerek listáját és az adatkezelési szöveget.
- Frissítsd a fázis-táblázatot és a hCaptcha bekezdést a jelenlegi állapotra.

---

### 21. Auth sheet dupla bezárása

**Súlyosság:** alacsony
**Hely:** `AuthView.swift` – `finish()` (596–606. sor); `SettingsView.swift`
90–95. sor

**Ok:** `.settings` módban a `finish` maga hívja a `dismiss()`-t, majd az
`onFinished` closure-ben a `SettingsView` is `showAuth = false`-ra állítja. Ez
két bezárást indít ugyanarra a sheetre (SwiftUI warning, néha nem záródik be
megbízhatóan).

**Javítási javaslat:**
- Egyetlen felelős legyen: vagy a `dismiss()`, vagy a `showAuth = false` (a
  `finish` csak a closure-t hívja).

---

## Javasolt javítási sorrend

1. **2. hiba** (hamis sikeres bejelentkezés + validáció) – biztonsági és
   bizalmi kérdés, a mockban is.
2. **1. hiba** (auth gombok / regisztráció) – ugyanaz a felület.
3. **3. hiba** (más fiók adatainak feltöltése) – adatszivárgás.
4. **4. hiba** (Live Activity-műszak nem szinkronizál) – néma adatvesztés.
5. **6. hiba** (sérült állapot → teljes adatvesztés) és **5. hiba**
   (app/Live Activity versenyhelyzet).
6. **7. hiba** (LWW órák), **8. hiba** (sync sor), **9. hiba** (lejárt session).
7. A többi közepes/alacsony tétel, majd a dokumentáció és a konfigurációs
   higiénia.

## Megjegyzés a teszteléshez

A projektben nincs tesztcél. A `ShiftEngine` (tiszta állapotátmenetek) és a
`SyncCoordinator` merge/tombstone logikája unit-teszttel jól lefedhető lenne;
ezek a fenti 3., 4., 5. és 7. hibák regresszióit is elkapnák.

---

## Javítások állapota (2026-12-15)

A fenti tételek javítása megtörtént (a #17 végleges javítása 2026-12-24-én
készült el – lásd a táblázatot és a 17. tételt). A részletek:

| # | Állapot | Hol |
|---|---|---|
| 1 | Javítva – egy elsődleges gomb, szöveges módváltó, cím, jelszó-megerősítés | `AuthView.swift`, `preview/index.html` |
| 2 | Javítva – kliensoldali validáció, `busy` dob hibát, a sheet csak valódi sessionre zárul | `AuthValidator` (`AccountStore.swift`), `AuthView.swift` |
| 3 | Javítva – `AccountSwitchPolicy`: migráció csak az első fióknál; fiókváltásnál a korábbi műszakok „quarantine" állapotba kerülnek (soha nem töltődnek fel), a Beállításokban törölhetők; fióktörléskor a journal és a helyi másolatok törlődnek | `ShiftEngine.swift`, `SyncCoordinator.swift`, `SettingsView.swift` |
| 4 | Javítva – `reconcileLocalShifts()`: a műszak akkor dirty, ha a `syncTimestamp` eltér a felhőben lévő értéktől (nincs óra-összehasonlítás) | `SyncCoordinator.swift` |
| 5 | Javítva – `NSFileCoordinator` minden olvasás/írás körül, `force` mentés előtt merge a tárolt állapottal | `SharedStore.swift`, `SharedStateMerge` (`ShiftEngine.swift`), `AppState.swift` |
| 6 | Javítva – `loadResult()` megkülönbözteti az „üres" és a „sérült" állapotot, `.bak` visszaállítás, olvashatatlan fájl esetén a mentés szünetel | `SharedStore.swift`, `AppState.swift` |
| 7 | Javítva – a merge a `journal.uploadedUpdatedAt` értékkel hasonlít (azonos értéktér), nem keveredik gépóra és szerveróra; DB-séma változatlan | `ShiftMerge` (`ShiftEngine.swift`), `SyncJournal.swift` |
| 8 | Javítva – `pendingSync`: a futó kör alatti kérés a kör végén újra lefut | `SyncCoordinator.swift` |
| 9 | Javítva – csak visszavont/lejárt refresh token jelentkeztet ki; offline indulás megtartja a sessiont; a Beállításokban „munkamenet lejárt" kártya | `AccountStore.swift`, `SettingsView.swift` |
| 10 | Javítva – e-mail/konszenzus validáció, min. 8 karakter, megerősítő mező, mezőnkénti hiba | `AuthValidator`, `AuthView.swift` |
| 11 | Javítva – a Google gomb csak beállított kliens mellett jelenik meg | `AuthView.swift` |
| 12 | Javítva – debounce + fókuszvesztéskori mentés, a setterek no-op-ok változatlan értékre | `HistoryView.swift`, `AppState.swift`, `ShiftEngine.swift` |
| 13 | Javítva – `Payout.parse`: 8 számjegy, csonkolás, ezres elválasztás | `Payout` (`ShiftEngine.swift`), `HistoryView.swift` |
| 14 | Javítva – zárójel + `contains` a precedenciahiba helyett | `MapView.swift` |
| 15 | Javítva – `bestDays` a szűrt műszakokból, a grafikon „Utolsó 7 nap" címkével | `StatisticsView.swift` |
| 16 | Javítva – párhuzamos hívás a futó validációt várja meg, nem ad `nil` tokent | `CaptchaService.swift` |
| 17 | Javítva – DevMode csak bejelentkezett tester fiókkal (`app_metadata.dev_mode == true`), jelszó/digest/salt törölve; `enabledForUserID` per-user tárolás, launch `refreshSession` | `AccountStore.swift`, `AppState.swift`, `DeliveryStatApp.swift`, `SettingsView.swift`, `preview/index.html` |
| 18 | Javítva – a minta-konfig helyőrzőket tartalmaz | `Config/Secrets.example.xcconfig` |
| 19 | Nyitva – a Live Activity action pozíció nélkül csendben visszatér | `ShiftActivity.swift`, `ShiftEngine.swift` |
| 20 | Javítva – hálózati partnerek, fázis-táblázat, hCaptcha bekezdés | `docs/IOS_BUILD_SHIP.md`, `docs/PHASE0_SETUP.md` |
| 21 | Javítva – egyetlen felelős zárja a sheetet (`onFinished`), nincs `dismiss()` | `AuthView.swift` |

**Tesztcél:** létrejött a `DeliveryStatTests` target
(`AuthValidatorTests`, `PayoutTests`, `ShiftEngineTests`, `SharedStoreTests`,
`SyncJournalTests`), a CI (`ios-ci.yml`) `xcodebuild test`-tel futtatja.

**Supabase oldal:** a „Confirm email” **kötelezően OFF** – az app nem támogat
megerősítéses folyamatot. Ha a szerver mégis session nélküli usert ad vissza
(`.user`), a regisztráció hibát jelez, és a logban megmondja, hogy a Confirm
email be van kapcsolva. A `shifts` tábla sémája nem változott.

---

# Újabb átvizsgálás (2026-12-15)

A javítások utáni teljes újraátvizsgálás. A tételek egy része a javított kódon
talált hiba (regresszió vagy hiányos javítás), a többi a korábban nem
részletesen nézett részeken (SQL/Edge Function, CI, dokumentáció). A
kód ezekben a tételekben **nincs** módosítva, mindegyiknél javítási javaslat
szerepel.

### 22. Nincs `PrivacyInfo.xcprivacy` – App Store elutasítás

**Súlyosság:** magas (App Store)
**Hely:** a projektben nincs privacy manifest; `UserDefaults` használat:
`Services/SyncJournal.swift` 55., 64. sor, `Services/AppState.swift` 86., 358.,
369. sor, `Views/Auth/LaunchGateView.swift` 10. sor (`@AppStorage`),
`Shared/SharedStore.swift` 49-50. sor
**Állapot:** javítva (2026-12-15)

**Ok:** 2024 májusa óta a feltöltéshez kötelező a privacy manifest az ún.
required-reason API-khoz; a `UserDefaults` ebbe tartozik (`CA92.1`). Enélkül a
feltöltés `ITMS-91053` hibát ad. A Live Activity extension szintén ér
`UserDefaults`-ot, tehát neki is kell saját manifest.

**Javítási javaslat:**
- Vegyél fel `DeliveryStat/PrivacyInfo.xcprivacy` és
  `DeliveryStatLiveActivity/PrivacyInfo.xcprivacy` fájlt, vedd be mindkét target
  **Copy Bundle Resources** fázisába.
- Tartalom: `NSPrivacyTracking = false`, `NSPrivacyCollectedDataTypes` üres
  (vagy e-mail, ha a bejelentkezés kötelezővé válik), valamint
  `NSPrivacyAccessedAPITypes` → `NSPrivacyAccessedAPICategoryUserDefaults`
  = `CA92.1`.
- A privacy manifestet említsd meg az `IOS_BUILD_SHIP.md`-ben is.

**Javítás:**
- Új fájlok: `DeliveryStat/PrivacyInfo.xcprivacy` és
  `DeliveryStatLiveActivity/PrivacyInfo.xcprivacy` (külön manifest az
  extensionnek).
- Mindkettő bekerült a saját target **Copy Bundle Resources** fázisába
  (`project.pbxproj`: `CC…0035`/`CC…0036` build file,
  `AA…0036`/`AA…0037` fájlhivatkozás).
- Tartalom: `NSPrivacyTracking = false`, üres `NSPrivacyTrackingDomains` és
  `NSPrivacyCollectedDataTypes`, `NSPrivacyAccessedAPITypes` →
  `NSPrivacyAccessedAPICategoryUserDefaults` / `CA92.1`. A kódban ezen kívül
  nincs más required-reason API (végigellenőrizve: nincs fájl-időbélyeg-,
  lemezhely- vagy boot-time olvasás).
- `docs/IOS_BUILD_SHIP.md`: új „Privacy manifest” szakasz a tartalomról, arról
  hogy a felhő-szinkron adatait az App Store Connect privacy label tartalmazza
  (a manifest és a label külön él), és hogy új required-reason API esetén
  mindkét manifestet bővíteni kell.
- CI-ellenőrzés: a manifestek a Debug és a Release buildben is bemásolódnak a
  bundle-be (a `xcodebuild` ezt nem ellenőrzi külön, ezért kézi App Store
  feltöltésnél érdemes a `ITMS-91053` eltűnését megnézni).

---

### 23. Fiókváltás: a karantén nem oldódik fel, és a korábbi fiók adatai látszanak

**Súlyosság:** magas (adatkeveredés, néma szinkronhiba)
**Hely:** `Services/SyncCoordinator.swift` – `handleSessionChange`
(160–190. sor), `discardQuarantinedShifts` (247–257. sor);
`Services/SyncJournal.swift` - `localOnlyShiftIDs`; `Services/AppState.swift` -
`applySyncedShifts` (601-616. sor)
**Állapot:** javítva (2026-12-15)

**Ok:** a #3 javítása a korábbi fiók sorait `localOnlyShiftIDs`-be teszi, de
nem tárolja, melyik fiókhoz tartoznak:

1. A → B → **A** sorrendnél az „A" is a *másik fiók* ágba esik, ezért A saját
   helyi műszakjai karanténban maradnak. Amikor A visszalép, a pull a saját
   felhősoraival az id alapján egyeztet, és mivel a `uploadedUpdatedAt`
   bejegyzés fiókváltáskor törlődött, a nyers időbélyeg-összehasonlítás lép
   életbe: a helyi (esetleg szerkesztett) verzió elveszhet, miközben a
   karantén miatt a helyi változás sosem megy fel a felhőbe.
2. A karantén csak a *feltöltést* tiltja: A műszakjai továbbra is megjelennek
   B előzményeiben és statisztikájában, és szerkeszthetők — adatkeveredés a
   felületen.
3. A pull nem oldja fel a karantént akkor sem, ha a sor a jelenlegi fiók
   felhőjében létezik.

**Javítási javaslat:**
- Vezess be `journal.localOwnerUserID: UUID?` mezőt; karanténba helyezéskor
  írd be az előző fiók id-jét. Belépéskor, ha
  `signedInUserID == localOwnerUserID`, oldd fel a karantént (és a dirty
  jelölést a `reconcileLocalShifts` úgyis elvégzi).
- A pull/merge során, ha egy remote sor id-je karanténban van **és** a sor a
  jelenlegi userhez tartozik, vedd ki a karanténból.
- A karanténos sorokat rejtsd el a UI-ból (előzmények, statisztika, térkép)
  vagy tedd külön „archívum" állapotba, amíg a felhasználó nem dönt.
- Teszt: A → B → A váltás után A helyi módosítása felkerül a felhőbe, B
  felületén pedig nem jelenik meg A műszakja.

**Javítás:** a karantén kikerült a journalból a közös állapotba, így egyetlen
igazságforrás van, és a rejtés nem nézet-szűrés kérdése:
- `SharedState.quarantinedShifts: [Shift]` – új, backward-compatible mező. Mivel
  `allShifts` = `[activeShift] + shifts`, a karanténos műszakok **automatikusan**
  nem jelennek meg az előzményekben, a statisztikában, a térképen és a
  „műszakok száma" sorban sem.
- `SyncJournal.localOwnerUserID: UUID?` – a karanténba tett sorok gazdája.
  Belépéskor, ha `signedInUserID == localOwnerUserID`, a karantén **feloldódik**
  (`AppState.restoreQuarantinedShifts`), és a `reconcileLocalShifts` a helyi
  módosításokat dirty-nek jelöli, tehát felmennek a felhőbe. A döntés ilyenkor
  `.reuseCurrentAccount`, nem történik vendég-migráció.
- A pull/merge automatikusan gyógyít: ha egy karanténos id a **jelenlegi** user
  felhőjében létezik (a lekérdezés RLS-sel user-re szűrt), a sor visszakerül a
  látható listába. Ez fedi az A-ból B-be, majd C-be, majd vissza A-ba esetet is,
  ahol a `localOwnerUserID` már a B-t mutatja.
- Fiókváltáskor a futó műszak lezárul (`ShiftEngine.stopShift`) és a karanténba
  kerül, mert a régi fiókhoz tartozik; így a B fiók nem kapja meg A aktív
  útvonalát.
- A `journal.localOnlyShiftIDs` csak legacy dekódolásra maradt (schema < 2), a
  `JournalMigration` egyszer átmozgatja a state-be.
- Tesztek: `testMergeKeepsQuarantinedShiftsSeparate`,
  `testLegacyJournalMovesTheQuarantineAndSeedsTheStamps`,
  `testMigrationRunsOnlyOnce`.

---

### 24. Háttérből visszatérve csak az utolsó GPS-minta kerül a műszakba

**Súlyosság:** közepes (útvonal- és távhiba)
**Hely:** `Services/AppState.swift` - `handle(locations:)` (673-693. sor)
**Állapot:** javítva (2026-12-15)

**Ok:** a metódus kizárólag `locations.last`-ot dolgozza fel. Amikor az app
háttérben volt (vagy a rendszer késleltetve adta át a mintákat), az iOS egy
batchet ad át; a köztes pontok elvesznek. A térképen egyenes ugrás lesz, a
`distanceMeters` pedig alulmér (a `ShiftEngine.appendPoint` a szomszédos
pontokból számol).

**Javítási javaslat:**
- Iterálj végig a `locations` tömbben, pontonként alkalmazva a jelenlegi
  szűrést (accuracy ≤ 65 m, timestamp < 45 s).
- A `currentLocation`-t csak a legvégén állítsd az utolsó mintára.
- A mentést a ciklus után egyszer hívd (`persist(force: false)`).

**Javítás:**
- `AppState.handle(locations:)` már a teljes batchet feldolgozza: accuracy-szűrés
  (0 ≤ accuracy ≤ 65), jövőbeli időbélyeg kiszűrése (5 s tűrés), majd
  **időrendbe rendezés** – az iOS nem garantálja a batch sorrendjét.
- A tiszta logika új helyen van: `ShiftEngine.appendPoints(state:samples:)`.
  Ez kiszűri a műszak kezdete *előtti* mintákat (különben egy hideg indításnál
  visszajátszott cache-elt fixből lenne az útvonal első pontja), a zaj- és
  sebesség-szűrést pedig továbbra is az `appendPoint` végzi. Egy 10 perccel
  később érkező, de időrendben a legutolsó pont *utáni* minta viszont
  **bekerül** – pont ez a batch lényege.
- A 45 s frissességi küszöb már csak a `currentLocation` / `state.lastLocation`
  beállítására vonatkozik (a „jelenlegi pozíció" nem lehet egy órával korábbi
  fix), a műszak útvonalára nem.
- Mentés a feldolgozás után egyszer: `persist(force: false)`.
- Tesztek: `testBatchAppendsEverySampleNotJustTheLastOne`,
  `testBatchIgnoresSamplesFromBeforeTheShiftStarted`.

---

### 25. A minta-konfig helyőrzőit a Google/hCaptcha „valódi" értéknek veszi

**Súlyosság:** közepes (néma auth-hiba, rossz üzenet)
**Hely:** `Services/SupabaseConfig.swift` - `string(for:)` (61-66. sor)
**Állapot:** javítva (2026-12-15)

**Ok:** a szűrés csak a `YOUR_` mintát ismeri fel. A `Secrets.example.xcconfig`
helyőrzői viszont kötőjelesek:
`YOUR-IOS-CLIENT-ID.apps.googleusercontent.com`, `YOUR-WEB-CLIENT-ID…`,
`YOUR-SITEKEY`. Ezért `isGoogleConfigured` / `isCaptchaConfigured` igaz lesz,
ha valaki kitöltetlen mintával buildel: a Google gomb megjelenik és
„nincs beállítva" hibát ad, a captcha pedig hamis sitekey-jel fut, ami minden
emailes bejelentkezést elront — pontosan a #11 tünete.

**Javítási javaslat:**
- Egységes `isPlaceholder(_:)` helper: tartalmaz `YOUR`, `EXAMPLE`, `CHANGE`,
  `XXXX` vagy `$(` részt → `nil`.
- Formátumellenőrzés: Google kliens ID `…apps.googleusercontent.com` végződés,
  hCaptcha sitekey UUID alak, Supabase URL valódi host.
- A minta-fájlban használj `YOUR_` stílusú helyőrzőt a könnyebb felismeréshez.

**Javítás:**
- Új, tesztelhető `ConfigValidation` helper: `isPlaceholder` (`YOUR`,
  `CHANGE_ME`, `XXXX`, `$(`), `isGoogleClientID` (`.apps.googleusercontent.com`
  végződés), `isCaptchaSiteKey` (UUID alak: 8-4-4-4-12 hex), `isHTTPURL`
  (nem üres host).
- A `SupabaseConfig.string(for:)` a `ConfigValidation.isPlaceholder`-t használja,
  az `isGoogleConfigured` / `isCaptchaConfigured` / `isConfigured` pedig a
  formátum-ellenőrzést is.
- Így egy kitöltetlen `Secrets.example.xcconfig`-ból buildelt app pontosan úgy
  viselkedik, mint a kulcsok nélküli: nincs Google gomb, nincs hamis sitekey-jel
  induló captcha, és az e-mailes belépés nem a #11 hibáját produkálja.
- Az „example” szó **nem** helyőrző-jelölő (a `https://example.supabase.co`
  valódi konfiguráció lehet); ezt egy CI-bukás mutatta meg, a
  `testSupabaseURLNeedsAHost` teszt fogta.
- Tesztek: `ConfigValidationTests` (a `AuthValidatorTests.swift`-ben).

---

### 26. Sérült állapotfájl esetén az egész munkamenet írásvédett lesz

**Súlyosság:** közepes (a munkamenet adatainak elvesztése)
**Hely:** `Services/AppState.swift` - `init` (74-105. sor),
`reloadFromStore` (560-571. sor), `persist` (529-535. sor)
**Állapot:** javítva (2026-12-15)

**Ok:** a #6 javítása óta bármely olvasási hiba `storeIsReadOnly = true`-t
állít, és az app a továbbiakban **egyáltalán nem ment** (a `persist` azonnal
visszatér). Egy átmeneti hiba (koordinációs ütközés, félig írt fájl egy másik
processzből) így az aktuális munkamenet minden új műszakát, beállítását és
bevételét elveszíti, csak egy figyelmeztetés jelenik meg.

**Javítási javaslat:**
- Az olvasást próbáld újra néhányszor (pl. 3×, 50 ms szünettel), mielőtt
  írásvédettre váltasz.
- Ha a `.bak` vagy a UserDefaults tükör olvasható, arról indulj tovább, és a
  hibás elsődleges fájlt ne írd felül (más néven őrizd meg).
- Csak akkor tiltsd le a mentést, ha minden másolat sérült; ilyenkor kínálj fel
  "mentés új fájlba" opciót a Beállításokban.

**Javítás:**
- `SharedStore.loadResult()` most **háromszor** próbálja a teljes láncot
  (elsődleges, `.bak`, UserDefaults-tükör) 40 ms szünettel – egy pillanatnyi
  koordinációs ütközés vagy félig írt fájl nem viszi el a
  munkamenetet. A késleltetés csak a hibás ágon jelentkezik (max. 80 ms).
- Új `SharedStore.preserveUnreadableStore()`: ha mindhárom próba bukott, az
  olvashatatlan fájlokat **félreteszi** (`…-state.json.corrupt-<ISO8601>`,
  illetve a UserDefaults-tükröt `deliveryStat.sharedState.v1.corrupt-…` kulcsra
  menti) – semmi nem veszik el, kézzel még helyreállítható.
- Csak akkor lesz a munkamenet írásvédett (`storeIsReadOnly`), ha a félretétel
  **sem** sikerült (pl. csak olvasható könyvtár) – vagyis soha nem azért, mert
  egy olvasás pillanatnyira elbukott.
- `reloadFromStore()` hibája már nem kapcsol írásvédett módot: a memóriabeli
  állapot megmarad, a `persist` továbbra is ír (a merge csak akkor marad el,
  ha a tár épp nem olvasható), és a következő sikeres olvasás helyreállítja.
- A figyelmeztetés szövege megmondja, mi történt („a sérült fájlt félretettük”),
  nem azt sugallja, hogy az adat elveszett.
- Teszt: `testUnreadableStoreIsSetAsideSoSavingCanContinue`.

---

### 27. Az „Inkább bejelentkezem" gomb nem csinál semmit

**Súlyosság:** közepes (UX-zsákutca)
**Hely:** `Views/Auth/AuthView.swift` 186-190. sor (`onSignIn: {}`),
`Views/Auth/OfflineWarningSheet.swift` 35-42. sor
**Állapot:** javítva (2026-12-15)

**Ok:** a figyelmeztető sheet „Inkább bejelentkezem ✅" gombja csak bezárja a
sheetet (`dismiss()`), az `onSignIn` closure üres. A felhasználó visszakerül a
formra, de semmi nem történik (nincs fókusz, nincs magyarázat).

**Javítási javaslat:**
- `onSignIn: { focusedField = .email }` (és opcionálisan görgetés az űrlapra).
- A szövegben jelezd: „Jelentkezz be a folytatáshoz" — a gomb után a kurzor
  már az e-mail mezőben legyen.

**Javítás:**
- Az `onSignIn` closure már nem üres: ha regisztrációs módban voltunk,
  visszavált bejelentkezésre, majd 250 ms múlva (a sheet bezárása után)
  `focusedField = .email`, a kurzor az e-mail mezőben landol.
- A késleltetés azért kell, mert a sheet `dismiss()`-e aszinkron; a fókusz
  azonnali beállítása elveszne.

---

### 28. Vendég indításnál „Sikertelen bejelentkezés!" buborék

**Súlyosság:** alacsony (félrevezető üzenet)
**Hely:** `RootView.swift` – `presentLaunchBubbleIfNeeded` (89–109. sor);
`Views/Components/SyncStatusBubble.swift` 13–18. sor
**Állapot:** javítva (2026-12-15)

**Ok:** minden hideg indításnál megjelenik a buborék. Ha a felhasználó
szándékosan bejelentkezés nélkül használja az appot, „Sikertelen
bejelentkezés!" és „Mentés és szinkronizálás inaktív!" üzenetet kap, mintha
hiba történt volna — pedig a bejelentkezés opcionális.

**Javítási javaslat:**
- Három állapot: „szinkron aktív", „nincs fiók (szándékos)", „hiba/lejárt
  munkamenet". A vendégnek semleges üzenet jár (pl. „Helyi mód – jelentkezz
  be a felhőmentéshez"), a piros hibaüzenet csak tényleges hiba után.
- Vagy csak akkor mutasd a buborékot, ha az előző munkamenetben volt fiók vagy
  volt hiba.

**Javítás:**
- A `SyncStatusBubble` vendég állapota **semleges** lett: borostyán szín
  (`AppTheme.amber`), `icloud.slash` ikon, „Helyi mód – az adatok ezen az
  eszközön vannak 🔒” cím, és magyarázat arról, hogy felhőmentéshez be kell
  jelentkezni. Nincs több „Sikertelen bejelentkezés!” / piros hibaüzenet.
- A bejelentkezett állapot maradt a zöld pipa („Mentés és szinkronizálás
  aktív”).
- A hangosítás és a szövegek is átíródtak (accessibility label).
- Külön „lejárt munkamenet” állapot nem készült: azt az auth képernyő és a
  `SyncCoordinator.status` kezeli, a buborék nem hibaüzenet-csatorna.

---

### 29. „email not confirmed" üzenet a Confirm email kikapcsolását kéri

**Súlyosság:** alacsony
**Hely:** `Services/AccountStore.swift` – `message(for:)`; `.user` ág a
`signUp`-ban; `Views/Auth/AuthView.swift` – „megerősítő e-mail” UI
**Állapot:** javítva (2026-12-15)

**Ok:** a #1/#2 javítása olyan állapotot vezetett be, ami a projektben nem
létezik: a regisztráció `.user` válaszra „Elküldtük a megerősítő emailt…”
képernyőt mutatott. A Supabase projektben a *Confirm email* kötelezően ki van
kapcsolva, tehát regisztrációnál mindig sessionnek kell jönnie; a megerősítéses
ág félrevezető halott kód volt, a hibaüzenet pedig üzemeltetői utasítást adott
a végfelhasználónak.

**Javítás:** a megerősítéses folyamat teljesen kikerült:
- `AccountStore.pendingConfirmationEmail` mező és minden használata törölve,
- `.user` válasz esetén `AccountError.serverMisconfigured` dobódik, a logban
  a pontos okkal (`Confirm email must be OFF`), a felhasználó semleges
  üzenetet kap („A regisztráció nem fejeződött be. Próbáld újra, vagy jelezd a
  támogatásnak.”),
- a `message(for:)` „email not confirmed” ága semleges felhasználói üzenet +
  `NSLog` diagnosztika,
- a `AuthView` „megerősítő e-mail” jelző UI-ja és állapota törölve,
- a preview mock regisztrációja azonnal beléptet (mint élesben),
- a dokumentáció rögzíti, hogy a *Confirm email* **kötelezően OFF**.

**Javaslat a jövőre:** ha valaha mégis kell megerősítés, azt külön
állapotgéppel (pending → verified) és saját UX-szel kell bevezetni, nem a
`.user` válasz „hibaként” való kezelésével.

---

### 30. Formatter-példány minden hívásra

**Súlyosság:** alacsony (teljesítmény)
**Hely:** `Theme.swift` – `AppFormat` (55–189. sor); `Shared/ShiftEngine.swift` –
`Payout.format`
**Állapot:** javítva (2026-12-15)

**Ok:** az `AppFormat` minden hívásnál új `DateFormatter`/`NumberFormatter`
példányt készít. Az előzménylista soronként több ilyen hívást végez
(dátum, hónap, idő, összeg), hosszú listánál ez mérhető görgetési akadást okoz.
A `Payout.format` ugyanezt teszi.

**Javítási javaslat:**
- Statikus, egyszer inicializált formatterek vagy modern, `Sendable`
  `Date.FormatStyle` / `IntegerFormatStyle` használata.
- A `Payout.format` használja ugyanazt a közös formázót.

**Javítás:**
- `AppFormat` minden formattere **egyszer** jön létre (`private static let`,
  `makeDateFormatter` / `makeNumberFormatter` gyárakkal): `timeFormatter`,
  `dateTimeFormatter`, `clockFormatter`, `dayMonthFormatter`,
  `weekdayFormatter`, `monthYearFormatter`, `fullDateFormatter`,
  `weekdayLetterFormatter`, `kilometerFormatter`, `moneyFormatter`,
  `hourRateFormatter`.
- A formázó függvények ezeket használják, így az előzménylista soronként nem
  épít 4–6 új példányt.
- A formatterek csak a fő szálon futó UI-kódból használtak, ezért a megosztott
  példány biztonságos.
- A `Payout.format` saját cache-elt `NumberFormatter`-t kapott (lásd #38).

---

### 31. RouteSnapper: O(n²) újraszegmentálás és korlátlan cache

**Súlyosság:** alacsony (memória/CPU hosszú műszaknál)
**Hely:** `Services/RouteSnapper.swift` 33–36. sor (statikus cache),
38–64. sor (`update`), 76–129. sor (`makeSegments`)
**Állapot:** javítva (2026-12-15)

**Ok:** minden új trackponthoz a **teljes** track újraszegmentálódik
(`update` → `makeSegments`), így egy 2000 pontos műszaknál négyzetes a munka.
A statikus `cache`/`failures`/`inFlight` élettartama az app teljes futása, és a
cache sosem ürül — hosszú használat után memóriában marad az összes
útvonal-grafikon.

**Javítási javaslat:**
- Inkrementális szegmentálás: csak az utolsó pontot és az utolsó szegmenst
  dolgozd fel, a korábbiakat tárold.
- LRU cache felső korláttal (pl. 64 bejegyzés), a `failures` bejegyzések
  időalapú tisztítása.

**Javítás:**
- `RouteSnapper` belső `Segmentation` állapotot tart: a már feldolgozott
  pontok id-jait, a lezárt szegmenseket, a nyitott „run"-t és egy
  monoton `nextID`-t. Az `update(points:)` csak a **friss** pontokat dolgozza
  fel (`points.dropFirst(processedIDs.count)`), így a munka pontonként O(1),
  nem O(n).
- Ha a track nem a már ismert pontok folytatása (törölt pont, másik műszak,
  üres lista), teljes újraszegmentálás történik. Az ellenőrzés az id-prefix
  összehasonlítása.
- A szegmens-`id` stabil marad (a nyitott run id-je nem változik növekedéskor),
  így a SwiftUI nem építi újra a teljes polyline listát.
- A cache LRU-val **64 bejegyzésre** korlátozott (`storeRoute` + `cacheOrder`);
  a `failures` bejegyzések a `retryDelay` után törlődnek (`pruneFailures`).
- A route-érkezés már nem a szegmenst módosítja, hanem újra publikál
  (`publish()`), mert a cache-ből oldódik fel a rés.

---

### 32. StreetDetailService eldobja a lekérést, ha közben elmozdult a térkép

**Súlyosság:** alacsony (hálózat, Overpass rate limit)
**Hely:** `Services/StreetDetailService.swift` – `load` (166–199. sor)
**Állapot:** javítva (2026-12-15)

**Ok:** a `guard !Task.isCancelled, key == currentKey else { return }` a cache
írása **előtt** áll, ezért ha a felhasználó a lekérés közben elmozdítja a
térképet, az eredmény nem kerül a cache-be, és ugyanaz a cella később újra
letöltődik. Overpassnál ez gyorsan rate limithez vezet (a #20 hálózati
listájában is szerepel a szolgáltatás).

**Javítási javaslat:**
- A cache-be írást ne kösd a `currentKey`-hez: mentsd el a `key` alá, és csak
  a megjelenítést (`apply`) szűrd az aktuális kulcsra.
- Opcionálisan negatív cache a hibákra rövid lejárattal.

**Javítás:**
- A `load(box:key:)` a `fetchDetail` után **előbb** írja a cache-t (`clipped`,
  `expiresAt`, `storedAt`, `trimCache`, `persistCache`), és csak utána
  ellenőrzi a `Task.isCancelled` / `key == currentKey` feltételt. Így az
  elmozdított térkép miatt eldobott válasz is a cache-be kerül, és ugyanaz a
  cella nem indul újra Overpass-kéréssel.
- A megjelenítés továbbra is csak akkor történik meg, ha a kulcs az aktuális –
  nincs villogás a rossz cella adataival.
- Negatív cache (hiba rövid lejárattal) egyelőre nem készült: a hibaág már
  nullázza a `currentKey`-t, így a következő kameramozdulat újrapróbálhatja.

---

### 33. Statisztika: a periódus a kezdődátum alapján szűr, az átnyúló műszakok kimaradnak

**Súlyosság:** alacsony (félrevezető adat)
**Hely:** `Views/StatisticsView.swift` – `filteredShifts` (28–43. sor),
`totalDuration` (57–59. sor)
**Állapot:** javítva (2026-12-15)

**Ok:** a szűrés `startDate >= periodStart`. Egy vasárnap kezdődött, hétfőn
zárult műszak nem számít bele a „Hét" összesítésbe, pedig a munka jelentős
része oda esik. Ráadásul a `totalDuration` az **aktív** műszak idejét is
tartalmazza, ezért a „Bevétel/óra" futás közben folyamatosan csökken, ami
összevetve a lezárt műszakok adataival félrevezető.

**Javítási javaslat:**
- Döntsd el és dokumentáld a szabályt: kezdődátum szerinti besorolás **vagy**
  átfedés (metszet időtartam). Utóbbi pontosabb, de több számítást igényel.
- Az órabérnél csak a lezárt műszakokat vedd figyelembe (vagy jelezd
  „folyamatban" jelöléssel).

**Javítás:**
- A periódus-szűrés **átfedés** alapú: `overlaps(shift, from:to:)` – a műszak
  akkor számít bele, ha `endDate >= periodStart && startDate <= now`. Egy
  vasárnap kezdődött, hétfőn zárult műszak így bekerül a hét összesítésébe.
- A szabály dokumentálva a kódban: átfedés, nem kezdődátum szerinti besorolás.
- A „Bevétel/óra" csak a **lezárt** műszakokat számolja
  (`filteredShifts.filter { $0.endDate != nil }`), így futás közben nem csökken
  folyamatosan, és összevethető a lezárt műszakok adataival.
- A `totalDistance` / `totalDrops` / `totalEarnings` / `totalDuration` továbbra
  is a teljes (aktív műszakot is tartalmazó) periódust mutatja – az a „mennyit
  dolgoztam" kérdésre jó.

---

### 34. Elavult dokumentáció a javítások után

**Súlyosság:** alacsony
**Hely:** `docs/SUPABASE_SYNC_DEPLOY.md` 64–66., 70., 85. sor;
`README.md` 142–203. sor; `docs/BUGS.md` 3–6. sor
**Állapot:** javítva (2026-12-15)

**Ok:**
- A SUPABASE_SYNC_DEPLOY szerint „az app a helyi műszakokat szándékosan
  megtartja” – a fióktörlés már törli őket; a §5 „a frissebb `updated_at`
  nyer” szabálya már nem igaz (a merge a `journal.uploadedUpdatedAt`-et
  hasonlítja). A §4 Confirm email pontja közben pontosítva lett: **OFF –
  kötelező** (ld. #29).
- A README fájllistájából hiányzik a `DeliveryStatTests/`, a CI tesztlépés és a
  `docs/BUGS.md`.
- A BUGS.md fejlécében továbbra is az áll, hogy „A kódban semmi nem lett
  módosítva”, holott a javítások megtörténtek (lásd a fenti állapottáblát).

**Javítási javaslat:** frissítsd a három dokumentumot a jelenlegi viselkedésre,
és a README-ben említsd meg a tesztcélt és a `xcodebuild test` lépést.

**Javítás:**
- `docs/SUPABASE_SYNC_DEPLOY.md`: a fióktörlés pont már a valós viselkedést írja
  (a helyi műszakok is törlődnek), a §4 a *Confirm email OFF – kötelező*
  állapotot rögzíti, a §5 merge-szabálya az egy-óra elvet írja le
  (`journal.uploadedUpdatedAt`), és új bekezdés szól a fiókváltás
  karanténjáról; a §3 a POST-only + `ALLOWED_ORIGIN` viselkedést írja le.
- `README.md`: a fájllista tartalmazza a `DeliveryStatTests/` könyvtárat, a két
  `PrivacyInfo.xcprivacy`-t, a `docs/BUGS.md`-t és a
  `.github/workflows/ios-ci.yml`-t.
- `docs/IOS_BUILD_SHIP.md`: *(Route D)* a CI a teszteket is futtatja, a runner
  `macos-15-intel`, a teszt destination dinamikus; a ~15–20 perces futásidő és
  az „arm64 pool telített” tapasztalat is le van írva. Külön „Privacy manifest”
  szakasz a #22-höz.
- `docs/BUGS.md`: a fejléc már nem állítja, hogy a kód változatlan; a lista
  végén állapot-összefoglaló van (mi van javítva, mi maradt nyitva: #37).

---

### 35. `delete-account` Edge Function bármilyen HTTP-metódust elfogad

**Súlyosság:** alacsony (biztonság/higiénia)
**Hely:** `supabase/functions/delete-account/index.ts` 18-23. sor
**Állapot:** javítva (2026-12-15)

**Ok:** csak az `OPTIONS`-t kezeli külön; egy `GET`/`PUT` kérés is végrehajtja
a felhasználó törlését, ha érvényes JWT van a fejlécben. A CORS
`Access-Control-Allow-Origin: *`, és nincs semmilyen rate limit vagy naplózás.
Bár JWT kell hozzá, egy beágyazott kép/hivatkozás is kiválthatja a kérést egy
naiv kliensnél.

**Javítási javaslat:**
- Csak `POST`-ot fogadj el (egyébként 405), szűkítsd a CORS origin-t az
  app sémájára, és naplózd a törléseket (`console.log` + Supabase logs).

**Javítás:**
- A függvény csak `POST`-ot fogad el; `GET`/`PUT`/stb. `405 Method not allowed`
  (az `OPTIONS` marad a CORS preflight).
- A CORS nem `*`: `ALLOWED_ORIGIN` env nélkül nincs `Access-Control-Allow-Origin`
  fejléc (az iOS app natív kliens, nem küld Origin-t). Ha be van állítva, csak
  azzal az egy originnal egyező kérés kap engedélyt, `Vary: Origin` mellett.
  Az `Access-Control-Allow-Methods` most `POST, OPTIONS`.
- Naplózás: sikeres törlés `console.log`-gal (`event: "delete-account"`,
  `userId`, ISO időbélyeg), hiba esetén `console.error`
  (`event: "delete-account-failed"`).
- `docs/SUPABASE_SYNC_DEPLOY.md`: a §3 leírja a POST-only viselkedést és az
  opcionális `ALLOWED_ORIGIN` beállítást.

---

### 36. Minden szinkron `changeToken`-t növel és feleslegesen ment

**Súlyosság:** alacsony (akkumulátor)
**Hely:** `Services/AppState.swift` - `applySyncedShifts` (601-616. sor)
**Állapot:** javítva (2026-12-15)

**Ok:** a pull a `>= since` miatt minden lezárt műszakot visszaad, az
`applySyncedShifts` pedig feltétel nélkül `changeToken += 1`-et és
`persist(force: true)`-t végez. A force mentés a teljes állapot kiírását is
jelenti, így minden előtérbe kerülésnél (akár változatlan adatokkal) felesleges
mentés történik.

**Javítási javaslat:**
- Csak akkor növeld a tokent és persistálj, ha a merge ténylegesen módosított
  valamit (mélyebb összehasonlítás vagy a merge `changed` jelzője).

**Javítás:**
- `applySyncedShifts` a merge után `guard merged != state.shifts else { return }`
  ellenőrzést végez (`Shift` `Equatable`): változatlan pull esetén **nincs**
  `changeToken`-növelés és nincs `persist(force: true)` sem.
- Ez azért elég, mert a `SyncCoordinator.merge` a `ShiftMerge.shouldTakeRemote`
  döntés alapján a helyi példányt hagyja meg, amikor a sor nem változott, így a
  kapott lista valóban azonos a memóriabeli állapottal.
- A pull továbbra is lefut (`gte since` miatt minden sort visszaad), csak a
  felesleges írás marad el.

---

### 37. `persist` szinkron fájl-I/O a fő szálon

**Súlyosság:** alacsony (UI-akadás)
**Hely:** `Services/AppState.swift` – `persist` (529–555. sor);
`Shared/SharedStore.swift` – `loadResult`/`save`
**Állapot:** javítva (2026-12-24)

**Ok:** minden force mentés a main threaden dekódolja a tárolt JSON-t
(merge-hez), majd `NSFileCoordinator`-ral ír. Nagy útvonal esetén (több ezer
pont) ez érezhető akadást okoz műszak indításakor/leállásakor és rendelés
rögzítésekor.

**Javítási javaslat:**
- A merge-hez csak a szükséges metaadatot olvasd (token + shift id/kulcsok),
  a teljes dekódolást végezd háttérsoron.
- Írás: snapshot készítés a main threaden, tényleges I/O háttérsoron, majd
  visszahívás.

**Javítás:**
- `AppState.persist` már nem végez fájl-I/O-t a fő szálon: a fő szál csak a
  szinkronizálandó állapot snapshotját készíti el, majd egy soros
  háttérsoron (`persistQueue`) fut a store-token ellenőrzése utáni metadata
  betöltés, a JSON kódolás és a `SharedStore.save` (route fájlok, metaadat,
  `.bak`, UserDefaults tükör). A completion a fő szálon frissíti a
  `locallyDeleted*` halmazokat, a `lastObservedStoreToken`-t és a
  munkamenet-állapotot.
- Ha a mentés közben újabb módosítás történik, a `needsPersist` jelző miatt
  a kör végén egy friss snapshotból újra lefut; a törlésjelölések csak a
  ténylegesen elmentett snapshot erejéig törlődnek.
- Az idegen (Live Activity) store-változás metadata-dekódolása is
  háttérsoron történik; a merge a fő szálon, a mindenkori memóriaállapottal
  fut, így nem veszhet el a mentés közbeni helyi módosítás.
- A zárt műszakok útvonalpontjai csak akkor törlődnek a memóriából, ha
  pontosan az elmentett snapshot részei voltak (nem dobhat el közben
  keletkezett új pontokat).
- A háttérírás `UIApplication.beginBackgroundTask`-kal kap időt a
  háttérbe lépéskor; a `flushPendingPersistence()` async hook a teszteknek
  adja meg a befejezés garanciáját.
- Preview paritás: `preview/index.html` – ott nincs lemez-I/O; a lassú
  művelet a teljes DOM/térkép újrarenderelés. A műszak indítása/leállítása,
  rendelés rögzítése, undo, törlés és reset azonnal frissíti a kártyát és a
  státuszt, a nehéz paneleket (route, history, stats, settings) pedig egy
  következő frame-re halasztott, coalescalt `scheduleHeavyRender()` rajzolja.
- Tesztek (`SharedStoreTests`): `testQueuedPersistenceWritesTheLatestSnapshot`,
  `testPersistenceMergesLiveActivityEventBeforeSaving`,
  `testAsyncSaveWritesClosedRouteAndStripsPointsFromMemory`; a meglévő
  persist/undo tesztek `flushPendingPersistence()`-szel várják meg a
  háttérírást.

---

### 38. A payout ezres elválasztója eltér a többi összegtől

**Súlyosság:** alacsony (kozmetika)
**Hely:** `Shared/ShiftEngine.swift` – `Payout.format`; `Theme.swift` –
`AppFormat.money`
**Állapot:** javítva (2026-12-15)

**Ok:** a `Payout.format` normál szóközt állít be
(`formatter.groupingSeparator = " "`), az `AppFormat.money` a `hu_HU` locale
nem törhető szóközét használja. A felületen a payout „1 234”, a többi összeg
„1 234” (más karakter), másoláskor és keresésnél eltér.

**Javítási javaslat:** egyetlen közös formázó (pl. `AppFormat.money`
érték nélkül, vagy közös `NumberFormatter`), és a teszt a formázó kimenetét
ellenőrizze literál helyett.

**Javítás:**
- `Payout.format` a `hu_HU` locale-t használja (cache-elt `NumberFormatter`),
  a kézi `groupingSeparator = " "` beállítás törölve, tehát ugyanazt a nem
  törhető szóközt adja, mint az `AppFormat.money`.
- `AppFormat.grouped(_:)` lett a közös, pénzjel nélküli formázó; a `money`
  ezt használja, így a két út nem tud elcsúszni.
- A teszt (`testFormatGroupsLikeTheMoneyLabels`) már nem literál szóközt
  ellenőriz: a `Payout.format` kimenetét az `AppFormat.grouped`-hoz hasonlítja,
  és külön ellenőrzi a számjegyeket.

---

### 39. Preview: a szolgáltató gombok validáció nélkül beléptetnek

**Súlyosság:** alacsony (mock)
**Hely:** `preview/index.html` – `mockSignIn` kezelés (kb. 5128. sor)
**Állapot:** javítva (2026-12-15)

**Ok:** az Apple/Google gomb továbbra is azonnal `completeMockSignIn`-t hív,
miközben az email űrlap már validál és a regisztráció megerősítést szimulál.
A #2 javításának szellemével ellentétes, és azt sugallja, hogy a szolgáltatói
belépés bármikor működik.

**Javítási javaslat:** a szolgáltatói gombok is menjenek át egy „szimulált
fiók” lépésen (pl. legalább egy toast: „előnézet – szimulált fiók”), vagy
legyenek letiltva, ha a mock konfig nincs kitöltve.

**Javítás:**
- A `completeMockSignIn(notice)` opcionális üzenetet kap; a szolgáltatói gombok
  mostantól „Előnézet: szimulált Apple-belépés · szinkron aktív” (illetve
  Google) toastot adnak, tehát nem sugallják, hogy valódi szolgáltatói
  belépés történt.
- Az e-mail űrlap validációja továbbra is kimarad, mert a szolgáltatói
  belépésnek nincs e-mail jelszava – ez nem hiba, hanem helyes viselkedés.
- A preview `<script>` szintaxisa `node --check`-kel ellenőrizve.

---

### 41. Frissítés után minden lezárt műszak újra feltöltődik

**Súlyosság:** alacsony-közepes (adatforgalom, lassú szinkron)
**Hely:** `Services/SyncCoordinator.swift` - `reconcileLocalShifts`
(226-240. sor)
**Állapot:** javítva (2026-12-15)

**Ok:** az `uploadedUpdatedAt` új journal-mező. A korábbi verzióról frissítő
felhasználónál a mező üres, ezért a `reconcileLocalShifts` minden lezárt
műszakot dirty-nek jelöl, és az első szinkron az összeset újra feltölti —
hosszú előzménynél ez több száz kérés és nagy adatforgalom lehet.

**Javítási javaslat:**
- Egyszeri migráció: ha `lastSyncedAt != nil` és a `uploadedUpdatedAt` üres,
  tekintsd a meglévő sorokat feltöltöttnek (a `reconcile` csak a
  `lastSyncedAt` utáni módosításokat jelölje), vagy vezess be
  `journal.schemaVersion`-t.
- A migráció után a Live Activity által hidegen létrehozott műszakokat a
  `reconcileLocalShifts` úgyis megtalálja.

**Javítás:**
- Új `SyncJournal.schemaVersion` (`currentSchemaVersion = 2`); a mező nélküli
  fájl 0-ként dekódolódik, tehát a migráció pontosan egyszer fut.
- `JournalMigration.migrate(_:localShiftStamps:)` tiszta függvény: ha
  `lastSyncedAt != nil` és a `uploadedUpdatedAt` üres, a helyi lezárt műszakok
  `syncTimestamp`-jét beírja feltöltöttként – így a frissítés utáni első
  szinkron nem tölti fel újra a teljes előzményt.
- A migráció hívása a `SyncCoordinator.bind(appState:accountStore:)`-ban, egyszer
  (`didBind`), a session-kezelés előtt; utána `SyncJournalStore.save`.
- Ha még sosem volt szinkron (`lastSyncedAt == nil`), nem lesz minden „feltöltött",
  mert akkor tényleg mindent fel kell tölteni.
- A Live Activity által hidegen létrehozott műszakokat továbbra is a
  `reconcileLocalShifts` találja meg (a stamp nem egyezik a felhővel).
- Tesztek: `testLegacyJournalMovesTheQuarantineAndSeedsTheStamps`,
  `testMigrationWithoutAnySyncHistoryDoesNotPretendRowsAreUploaded`,
  `testMigrationRunsOnlyOnce`.

---

### 42. A `UIBackgroundModes` hiányzik a buildelt bundle-ből – nincs háttér-GPS

**Súlyosság:** magas (a fő funkció: háttérben rögzített útvonal)
**Hely:** `DeliveryStat/Info.plist`; `project.pbxproj`
`INFOPLIST_KEY_UIBackgroundModes`
**Állapot:** javítva (2026-12-16)

**Ok:** a háttér-helymeghatározáshoz szükséges kulcs build settingként volt
megadva (`INFOPLIST_KEY_UIBackgroundModes = location`), amit az Xcode **csendben
figyelmen kívül hagy** (nem támogatott `INFOPLIST_KEY_*` kulcs). A Release
`.app` `Info.plist`-jében emiatt nem volt `UIBackgroundModes`, amiből
`AppState.supportsBackgroundLocation` false lett, tehát
`allowsBackgroundLocationUpdates = false`, és az útvonal rögzítése az app
háttérbe kerülésekor leállt. Fordítási hiba nincs, ezért a CI build zöld volt –
a hiba csak a **buildelt bundle** vizsgálatával derült ki.

**Javítás:**
- A kulcs bekerült a `DeliveryStat/Info.plist`-be:
  `<key>UIBackgroundModes</key><array><string>location</string></array>`.
- A hatástalan `INFOPLIST_KEY_UIBackgroundModes` sorok törölve a pbxproj-ból
  (mindkét konfigurációból), hogy senki ne higgye, hogy az működik.
- A CI mostantól **ellenőrzi a buildelt `Info.plist`-et** a `compile` jobban
  (Release device build) és az `unsigned-ipa` jobban is, és elbukik, ha a
  `location` hiányzik – ez a regressziót fordítás nélkül is megfogja.
- Az `unsigned-ipa` job a repó **secretekből** állítja elő a
  `Config/Secrets.xcconfig`-ot (Supabase/Google/hCaptcha), különben a
  sideload build csak vendég módban működne; a log csak a hosszakat írja ki.

---

### 43. B fiókból visszalépve A a B műszakját próbálja feltölteni (RLS 42501)

**Súlyosság:** magas (adatkeveredés + elakadó szinkron)
**Hely:** `Services/SyncCoordinator.swift` – `handleSessionChange` (lift ág),
`pushDirtyShifts`, `merge`; `Services/SyncJournal.swift` – `localOwnerUserID`
**Állapot:** javítva (2026-12-16)

**Ok:** a #23 javítása csak az A -> B irányt kezelte: a `localOwnerUserID`
egyetlen fiókot tudott megjegyezni. A B -> A visszalépéskor a lift ág
visszahozta A karanténos műszakjait, de **a kilépő fiók (B) helyi műszakját nem
tette karanténba**. Így:

1. `state.shifts` = `[A műszaka, B műszaka]` lett,
2. a `reconcileLocalShifts` mindkettőt dirty-nek jelölte,
3. a `pushDirtyShifts(userID: A)` a B műszakának id-ját is upsertelte
   `user_id = A`-val → a sor már létezett `user_id = B`-vel → Postgres
   `42501 new row violates row-level security policy (USING expression)`.

Ugyanez a felületi tünet: B műszakja megjelent A előzményeiben is.

**Javítás:**
- `SyncJournal.quarantineOwners: [UUID: UUID]` (műszak id -> fiók id) váltja a
  `localOwnerUserID`-t; a schema verzió 3, a migráció a régi egy-gazdás jelölést
  átírja a map-be (`testLegacySingleOwnerBecomesPerShiftOwner`).
- Új tiszta `AccountSwitchPlan.plan(...)`: minden nem-vendég váltásnál a
  **kilépő** fiók látható műszakjai karanténba kerülnek (`departingIDs`), a
  **belépő** fiók karanténos sorai visszajönnek (`restoringIDs`); ha jött vissza
  sor, a döntés `.reuseCurrentAccount` → a `reconcile` feltölti őket. A
  vendég-migráció (első fiók) nem karanténoz.
- A `handleSessionChange` a `quarantineAllLocalShifts()` által ténylegesen
  átmozgatott id-ket írja be a `quarantineOwners`-be a kilépő fiókhoz.
- `pushDirtyShifts`: kihagyja a karanténos / gazdával jelölt id-ket, és
  csak akkor fut, ha `journal.lastUserID == userID`.
- **42501 öngyógyítás**: ha egy upsert RLS-hibát kap, az a sor nem tölthető fel
  ezzel a fiókkal → karanténba kerül, a dirty/uploaded jelölés törlődik, a kör
  folytatódik. Ez a korábban összekeveredett állapotot is rendbe teszi.
- `sessionEpoch` őr: minden session-váltás növeli; a `runSyncRound`,
  `pullRemoteShifts` (a `merge` előtt) és a `pushDirtyShifts` minden `await`
  után ellenőrzi, és a régi fiókra indult kör nem ír az új állapotába.
- Diagnosztika a Beállításokban: App Group elérhető-e, tároló típusa, fiók,
  karantén/dirty/feltöltött darabszámok, utolsó szinkron és hiba.
- Tesztek: `testSecondAccountQuarantinesEverythingVisible`,
  `testReturningToTheOwnerHandsItsRowsBackAndQuarantinesTheOtherAccount`,
  `testTwoOwnersInTheQuarantineStaySeparate`,
  `testFirstAccountMigratesTheGuestRowsInsteadOfQuarantiningThem`.

---

### 44. Az App Group megjelenésekor a helyi adatok „eltűnnének"

**Súlyosság:** közepes (látszólagos adatvesztés)
**Hely:** `Shared/SharedStore.swift` – `defaults`, `loadResultOnce`, `clear`
**Állapot:** javítva (2026-12-16)

**Ok:** amíg az App Group nem elérhető (pl. ingyenes aláírású sideload, amit
a Diagnosztika is jelez), a `SharedStore` a `UserDefaults.standard`-ba ment.
Ha egyszer mégis elérhetővé válik a csoport (fizetős fiók, vagy kézzel
engedélyezett App Group a developer.apple.com-on), a `defaults` hirtelen a
csoport-suite-ra vált, ami üres → az app tiszta állapotról indulna, a műszakok
„eltűnnének” (valójában a standard defaults-ban maradnának).

**Javítás:**
- `loadResultOnce`: ha a csoport-konténer elérhető, de üres (nincs fájl és
  nincs csoport-defaults bejegyzés), viszont a `UserDefaults.standard`-ban van
  dekódolható állapot → egyszer átmásolja a csoportba (fájl + csoport-suite +
  changeToken), majd törli a standard kulcsokat. Csak a valódi appban fut
  (`overrideDirectory == nil`), és sosem ír felül meglévő csoport-adatot.
- `clear()` a standard kulcsokat is törli, különben egy törlés után a régi
  másolat visszamigrálna.
- A Diagnosztika „Tároló” sora mutatja, épp melyik tár aktív.

---

## Állapot összefoglaló (2026-12-16)

**Javítva:** #1–#16, #18–#36, #38–#39, #41–#44 (a javítás leírása az egyes
tételeknél; a későbbi #45 és #49 javítását lásd lent). **Részben:** #17 – a
DevMode Release-ben is elérhető maradt, jelszóval védve (tudatos
terméktulajdonosi döntés, lásd a tétel megjegyzését).

**Nyitva:** **#37** – `persist` szinkron fájl-I/O a fő szálon. Szándékosan
nyitva maradt:
- a #36 javítása után a `persist` csak tényleges állapotváltozásra fut, és a
  merge-olvasás is elmarad, ha a store `changeToken`je nem változott (a #45 óta
  külön `lastObservedStoreToken` követi, hogy a saját helyi módosítás ne
  számítson idegen változásnak);
- a tipikus állapot (néhány száz pont) kódolása ~5–15 ms, ami nem indokol egy
  aszinkron író sort a hozzá tartozó versenyhelyzet-kockázatért (a merge
  sorrendje és a `locallyDeletedShiftIDs` törlése a fő szálhoz kötött);
- több ezer pontos műszaknál érdemes mérni (Instruments), és csak akkor
  aszinkron írni, ha tényleg látszik akadás; a méréshez a `persist` körül
  signpost kell.

A **CI** minden pushra lefuttatja a teszteket (`xcodebuild test`,
`DeliveryStatTests`), a Debug szimulátor buildet és a Release device buildet.

---

# Éles használat (2026-12-20)

Az app első valós műszakjában (2026-12-20, 16:03–22:36) tapasztalt hibák. A
műszak 12 futásból állt: 5 dupla kör (10 rendelés) + 7 egyes kör (7 rendelés) =
**17 valódi rendelés**. A szinkronizált műszak rekordjában ehhez képest 18
felvétel és 17 leadás szerepel; a többlet egy fantom felvétel (`FALS! TÖRÖLNI!`),
amit a felhasználó nem tudott eltüntetni (lásd #45). A műszak adatai: 35 060 Ft,
90,83 km mért távolság, 8 415 útvonalpont, 35 esemény. A tételek a
felhasználó éles visszajelzései alapján készültek. A #45 és a #49 javítása
megvan (lásd a tételeknél); a többi tétel kódja egyelőre nincs javítva.

### 45. Az „Utolsó visszavonása” (undo) nem működik – a `persist` visszameríti a törölt eseményt

**Súlyosság:** magas (a felhasználó nem tud javítani egy elrontott vagy fantom eseményt)
**Hely:** `DeliveryStat/Services/AppState.swift` – `undoLastEvent()` (442–458. sor),
`persist(force:)` (833–869. sor); `DeliveryStat/Shared/ShiftEngine.swift` –
`undoLastEvent` (257–282. sor), `mergeActive` (679–698. sor);
`DeliveryStat/Views/MapView.swift` – undo gomb (538–555. sor)
**Állapot:** javítva (2026-12-23)

**Tünet:** a térkép „Utolsó visszavonása” gombja lefut, és a buborék kiírja,
hogy „Felvétel visszavonva” / „Leadás visszavonva”, de az esemény rövidesen
(újratöltés vagy a következő mentés után) **újra megjelenik**. Éles műszakban az
undo gyakorlatilag minden esetben hatástalan volt; a tévesen felvett
`FALS! TÖRÖLNI!` esemény sem volt így eltávolítható.

**Ok:**
1. `ShiftEngine.undoLastEvent` kiveszi az eseményt a memóriabeli
   `activeShift.events`-ből, majd **növeli** a `state.changeToken`-t
   (280. sor).
2. `AppState.undoLastEvent` ezután `persist(force: true)`-t hív. A `persist`
   feltétele `SharedStore.currentChangeToken() != state.changeToken`
   (843. sor) most igaz, mert a token épp a visszavonás miatt nőtt – a
   `persist` azt hiszi, hogy egy másik folyamat módosított, betölti a **még mindig az
   eseményt tartalmazó** store-t, és lefuttatja a `SharedStateMerge.merge`-t.
3. A `mergeActive` a store-ból visszatesz minden olyan eseményt, amely a
   memóriában már nincs benne (689–694. sor), és a hiányzó útvonalpontokat is
   (682–687. sor) – így pontosan a most törölt esemény kerül vissza. A
   `distanceMeters = max(memory, stored)` (696. sor) ugyanígy megtartja a
   törölt pontok távolságát.
4. Mivel az esemény rögzítésekor már megtörténik a mentés (a token a store-hoz
   képest eggyel nagyobb lesz, és a store a következő íráskor megkapja), a
   visszavonás **rendszeresen** ebbe a csapdába fut, nem csak ritka
   versenyhelyzetben.

**Javítási javaslat:**
- A visszavonást is helyi törlésként kell nyilvántartani, a
  `locallyDeletedShiftIDs` mintájára (`locallyDeletedEventIDs`, illetve
  pontoknál `locallyDeletedPointIDs`), és a merge ezeket hagyja ki a stored
  oldalról.
- A `persist` merge-ágát csak akkor futtasd, ha a store tokenje **tényleg
  idegen** változásból származik (pl. a `lastSeenStoreToken`-hez képest), ne
  akkor, ha a saját memóriabeli módosítás (undo) növelte a tokent.
- A `mergeActive` ne `max`-olja a távolságot a pontok újraszámolása nélkül; a
  távolság a pontokból legyen származtatva, vagy a törölt pontok távolsága is
  vonódjon ki.
- Teszt: esemény rögzítése → mentés → `undoLastEvent()` → `persist` →
  az esemény nem tér vissza; Live Activityből rögzített esemény visszavonása is.

**Javítás:**
- `AppState` mostantól nyilvántartja, melyik store-változatot látta utoljára
  (`lastObservedStoreToken`, initkor a betöltött állapot tokene, `reloadFromStore`
  után és sikeres mentés után frissül). A `persist` csak akkor merge-el, ha a
  store `currentChangeToken()` értéke ettől **eltér** – vagyis tényleg a Live
  Activity írt közbe. A saját helyi módosítás (pl. undo) által
  megnövelt `state.changeToken` már nem számít idegen változásnak.
- A visszavont esemény id-je bekerül a `locallyDeletedEventIDs` halmazba
  (`locallyDeletedShiftIDs` mintájára), amit a `persist` és a `reloadFromStore`
  merge-e átad a `SharedStateMerge.merge`-nek. A `mergeActive` a stored oldalról
  nem teszi vissza a halmazban lévő eseményt – ez akkor is véd, ha az undo után
  a store-ba tényleg beírt a Live Activity. A halmaz csak sikeres mentés után ürül.
- `undoLastEvent()` a visszavonás után rögzíti az id-t, majd ment; a Live
  Activityből rögzített eseményt a `reloadFromStore()` hozza be
  memóriába, onnan az undo ugyanígy eltávolítja.
- Tesztek: `testMergeDoesNotResurrectALocallyUndoneEvent` (`ShiftEngineTests`),
  `testUndoLastEventDoesNotComeBackAfterPersist`,
  `testUndoRemovesAnEventRecordedByLiveActivity` (`SharedStoreTests`).
- A `mergeActive` `distanceMeters = max(...)` sorához nem kellett nyúlni: az undo
  eseményt töröl, útvonalpontot nem, így a távolság nem része ennek a hibának.

---

### 46. A Live Activity gombjai érezhetően lassan reagálnak

**Súlyosság:** közepes (használhatóság, intent-időtúllépés kockázata)
**Hely:** `DeliveryStat/Shared/ShiftActivity.swift` – `ShiftActivityActions.record`
(122–132. sor), `stopShift` (134–140. sor); `DeliveryStat/Shared/SharedStore.swift`
– `load`/`save`
**Állapot:** javítva (2026-12-24)

**Ok:** a `record` és a `stopShift` minden gombnyomásnál a **teljes állapotot**
tölti be (`SharedStore.load()`), módosítja, majd a teljes állapotot visszaírja
(`SharedStore.save`). Az éles műszakban ez 8 415 útvonalpontot és a hozzájuk
tartozó összes műszakot jelent (~1,3 MB JSON); a dekódolás + kódolás + fájl-I/O
az intent útján történik, ezért a gomb megnyomása után a kártya csak késve
frissül. Ugyanez a teljes állapot írása miatt a `record` a mentés után még a
reverse geocoding válaszára is vár (`fillRestaurantName`, 131. sor), ami tovább
nyújtja az intent futását.

**Javítási javaslat:**
- A Live Activity útvonala ne a teljes állapotot olvassa/írja: elég az aktív
  műszak (illetve egy külön, kis „aktív műszak” fájl). A lezárt műszakok és a
  teljes útvonal ne kerüljön be a gombnyomás útjába.
- Az útvonalpontokat érdemes külön fájlba tenni a műszak-metaadattól (lásd #47
  is), így a gombok csak a kis metaadat-fájlt írják.
- A geocoding ne blokkolja a kártya frissítését: a `push(state)` már a mentés
  után megtörténik, de az intent ne várja meg, ha nem szükséges.

**Javítás:**
- `SharedStore` szétválasztja a műszak-metaadatot (`deliveryStat-state.json`)
  és az útvonalpontokat (`deliveryStat-routes/<shift-id>.json`). A Live Activity
  gombjai csak a kis metaadat-fájlt olvassák/írják (`loadMetadata`,
  `saveMetadata`), az útvonalfájlok érintetlenek maradnak. A régi, pontokat is
  tartalmazó állapotfájl betöltéskor migrálódik (a pontok külön fájlba kerülnek,
  a metaadat pontok nélkül íródik újra); ha nincs App Group fájltár, a
  UserDefaults-fallback továbbra is egyben tárolja a pontokat.
- `ShiftActivityActions.record`, `stopShift` és `fillRestaurantName`
  metadata-only tárat használ; a `record` a kártya frissítése után külön
  `Task`-ban indítja a reverse geocodingot, azt már nem awaiteli, így az intent
  nem vár a geocoderre.
- Az app `persist` idegen store-változás utáni merge-e is metadata-only
  betöltést használ (az aktív útvonal a memóriában marad); a Live Activity által
  lezárt aktív műszak merge-e megőrzi a memóriabeli útvonalpontokat.
- Preview paritás: `preview/index.html` – a műszak-objektumok csak metaadatot
  tartalmaznak, az útvonalak külön `routeStore`-ban vannak; a Dynamic Island
  pickup/dropoff/stop gombjai azonnal frissítik a kártyát/állapotot, a
  route/history/stats/settings renderelés a következő frame-re halasztva; az
  async `autoNameEvent` csak a kártyát/állapotot frissíti, a history listát
  csak látható fülön rendereli.
- Tesztek (`SharedStoreTests`):
  `testMetadataLoadSkipsRoutePointsAndFullLoadRestoresThem`,
  `testSaveMetadataDoesNotRewriteTheRouteFile`,
  `testLegacyInlineStateMigratesRoutePointsOnMetadataLoad`,
  `testSavingWithoutADeletedShiftRemovesItsRouteFile`,
  `testReloadFromStoreSkipsUnchangedTokenAndAdoptsLiveActivityMetadata`;
  `ShiftEngineTests`: `testMergeKeepsActiveRouteWhenLiveActivityClosesShiftWithoutPoints`.

---

### 47. Az Előzmények lassan nyílnak / görgetnek nagy műszaknál

**Súlyosság:** közepes (UI-lassulás)
**Hely:** `DeliveryStat/Services/AppState.swift` – `handleScenePhase`
(219–230. sor), `reloadFromStore()` (874–916. sor);
`DeliveryStat/Shared/SharedStore.swift` – `loadResult()` (68–111. sor)
**Állapot:** javítva (2026-12-24)

**Ok:** a `reloadFromStore()` minden alkalommal, amikor az app aktív állapotba
kerül, a **teljes** állapotot dekódolja (`SharedStore.loadResult()`), majd a
teljes állapotot merge-öli – az összes műszakot és azok összes útvonalpontját
is. Az éles műszak 8 415 pontja (több ezer JSON-tömb-elem) mellett ez érezhető
lassulás az Előzmények megnyitásakor és a műszakok közötti váltásnál. A
token-összehasonlítás csak a dekódolás **után** történik, tehát változatlan
állapotnál is kifizetjük a teljes JSON feldolgozását.

**Javítási javaslat:**
- Előbb csak a `changeToken`-t olvasd ki (kis fájl vagy könnyű fejléc), és
  csak változás esetén dekódolj.
- Az útvonalpontokat válaszd le a műszak-metaadatról (külön fájl / külön
  tábla); az Előzmények listája ne dekódolja a pontokat, csak a részletnézet
  töltse be őket.
- A nagy dekódolást és merge-et háttérsoron végezd, a fő szálon csak a
  kész eredményt alkalmazd (kapcsolódik a #37-hez).

**Javítás:**
- `AppState.reloadFromStore()` először csak a `changeToken`t hasonlítja össze;
  változatlan token esetén nem dekódol semmit. A foreground belépés
  (`handleScenePhase(.active)`) a `reloadFromStoreInBackground`-ot hívja: a
  metadata dekódolás és merge háttérsoron történik, a fő szál csak az eredményt
  alkalmazza (generáció-védelemmel az elavult reload ellen). A
  `reloadFromStore()` szinkron marad az undo útvonalnak.
- Az app induláskor és reloadnál metadata-only töltést használ
  (`loadMetadataResult`); csak az aktív műszak útvonala kerül memóriába
  (`withActiveRouteLoaded`), a lezárt műszakok pontjai a külön route fájlban
  maradnak.
- `ShiftDetailView` megnyitáskor aszinkron tölti be az adott műszak útvonalát
  (`SharedStore.loadRoute(for:)` `Task.detached`), a `ShiftRouteMap` a betöltött
  pontokra illeszti a kamerát. A History lista nem dekódolja a pontokat.
- `SyncCoordinator.pushDirtyShifts` csak uploadnál tölti be a shift route-ját;
  `AppState.applySyncedShifts` metaadat alapján hasonlít (nem írja újra a
  változatlan shiftet a foreground pull után, #36), a hiányzó remote route-ot
  elmenti. A `SharedStateMerge` a Live Activity által lezárt aktív shiftnél
  megőrzi a memóriabeli pontokat.
- Preview paritás: `preview/index.html` – a `routeStore` leválasztva; a
  `renderHistory` csak metaadatot olvas, a részletnézet/map kérdezi le a
  route-ot; törlés/reset takarítja a `routeStore`-t.
- Tesztek (`SharedStoreTests`):
  `testAppStateLoadsActiveRouteButNotClosedRoutesOnLaunch`,
  `testReloadFromStoreSkipsUnchangedTokenAndAdoptsLiveActivityMetadata`;
  `ShiftEngineTests`: `testMergeKeepsActiveRouteWhenLiveActivityClosesShiftWithoutPoints`.

---

### 48. A mért távolság jelentősen több a valósnál – gyaloglás és GPS-sodródás

**Súlyosság:** közepes (hibás statisztika, Ft/km és útvonal)
**Hely:** `DeliveryStat/Shared/ShiftEngine.swift` – `appendPoint` (48–76. sor)
**Állapot:** javítva (2026-12-24)

**Ok:** az éles műszakban a rögzített útvonal hossza **90,83 km**, miközben az
autó km-órája **82,9 km**-t mutatott: +7,93 km, azaz kb. **+8,7%** túlmérés. Az
útvonal elemzése szerint kb. **7,4 km** olyan szakaszon történt, ahol a
sebesség 10,8 km/h alatt volt (gyaloglás az étteremtől/vevőtől), és **8,69 km**
esik az események (felvétel/leadás) 40 méteres körzetébe. A túlmérés tehát
nagyobbrészt a kiszálláskori gyaloglás és az épületek közötti GPS-sodródás
összege. A jelenlegi szűrés (`appendPoint` 62–65. sor) csak a 4 méternél
kisebb lépéseket és a 45 m/s-nál gyorsabb „ugrásokat” dobja el; a gyaloglás
tempójú, 4–10 méteres GPS-mozgásokat mind meg hozzáadja a távolsághoz.

**Javítási javaslat:**
- Vezess be sebesség szerinti szűrést: pl. a 2 km/h alatti szakaszok ne
  számítsanak bele a megtett távolságba (vagy külön „gyaloglás” kategória
  legyen, ami a statisztikában nem szerepel).
- Vagy simítsd az útvonalat a távolság számítása előtt (mozgóátlag /
  Kalman-szűrő), és a szűrt pontokból számold a `distanceMeters`-t.
- Az események környezetében (pl. 30–50 m-en belül) felvett pontok külön
  kezelhetők, ha az adatok ezt támasztják alá.
- Teszt: gyaloglás-tempójú GPS-zajt tartalmazó minta ne növelje aránytalanul
  a távolságot.

**Javítás:**
- `ShiftEngine.appendPoint` időalapú exponenciális simítást végez a nyomvonalon
  (`alpha = min(1, max(0.2, dt / 5 s))`): sűrű fixeknél erősen simít, ritka
  batch-mintáknál azonnal felzárkózik, így a háttérbatchek távja nem vész el.
- A megtett távolság külön **odometer-anchorhoz** képest számolódik: csak akkor
  nő a `distanceMeters`, ha a simított pozíció legalább **15 m**-rel eltávolodott
  az utolsó számolt ponttól, és az anchor óta mért sebesség **2 m/s (7,2 km/h) és
  45 m/s között** van. A gyaloglás tempó és a GPS-sodródás nem mozdítja az
  anchort, így nem adódik össze apró, zajos lépésekből; a 45 m/s feletti
  „ugrások” továbbra is kimaradnak (még a simítás előtt).
- A nyomvonal a simított pontokból, változatlanul ~4 m-es felbontással épül
  (`minimumRouteStep`), tehát a térkép nem veszít részletet; a gyaloglás
  látszik az útvonalon, de nem növeli a megtett (autós) távot.
- `OdometerFilterState` (`Shift.odometerFilter`) opcionális, backward-compatible
  mezőként őrzi a simított pozíciót és az anchort az aktív műszakon; régi
  állapotfájl dekódolása után az utolsó pontból indul újra, lezáráskor törlődik,
  és a `SharedStateMerge.mergeActive` a frissebb szűrőállapotot tartja meg. A
  `RemoteShift` nem küldi fel, a DB-séma változatlan.
- `appendSimulatedPoint` (DevMode) az anchorot a szimulált pontra állítja, így
  a teleport utáni valódi GPS nem számol ugrást.
- Preview paritás: `preview/index.html` – `appendTrackPoint` /
  `makeOdometerFilter` ugyanazt az időalapú simítást, 15 m-es anchort és
  2–45 m/s sebességkaput alkalmazza; a `handlePosition` ezt hívja, a DevMode
  `applyDevPosition` pedig a szimulált pozícióra állítja az anchort.
- Tesztek (`ShiftEngineTests`): `testWalkingTempoGPSJitterDoesNotInflateDistance`,
  `testWalkingPaceMovementIsNotCountedAsDrivingDistance`,
  `testDrivingDistanceIsStillMeasuredAfterFiltering`.

---

### 49. Leadásnál is „Étterem neve” a mező felirata

**Súlyosság:** alacsony (félrevezető felület)
**Hely:** `DeliveryStat/Views/HistoryView.swift` – `eventCell` (667–697. sor),
`eventRow` accessibilityLabel; `DeliveryStat/Shared/SharedModels.swift` –
`OrderKind` placeFieldTitle / placeFieldIcon; `preview/index.html` – `eventRow`
**Állapot:** javítva (2026-12-23)

**Tünet:** az Előzmények műszak-részleteinél **minden** esemény alatt ugyanaz
az étteremnév-mező jelenik meg, `fork.knife` ikonnal és „Étterem neve”
felirattal – leadás esetén is. Leadásnál viszont a név jellemzően a vevőre
vagy a címre vonatkozik, nem étteremre; a felirat így félrevezeti a
felhasználót, és a `restaurantName` mezőbe is vevőnevek kerülnek.

**Javítási javaslat:**
- Az esemény típusa szerint változzon a felirat és az ikon:
  - felvétel → „Étterem neve” (`fork.knife`)
  - leadás → „Vevő / cím neve” (`house` vagy `mappin`)
- Az `accessibilityLabel` is kövesse a típust.
- A natív és a preview felülete legyen egységes. (A mező szétválasztása külön
  ötlet – lásd `docs/IDEAS.md`.)

**Javítás:**
- `OrderKind` új, típus szerinti feliratai és ikonjai: felvétel →
  „Étterem neve” / `fork.knife`, leadás → „Átadás helye” / `house`; a hiányzó
  érték accessibility szövege is típus szerinti (`nincs étterem` / `nincs
  átadási hely`).
- A natív `HistoryView.eventCell` a mező placeholderét, az `accessibilityLabel`-t
  és a vezető ikont is ezekből veszi; az `eventRow` kombinált accessibility
  felirata szintén a típus szerinti hiányzó szöveget használja.
- A preview `eventRow`-ja ugyanazt a feliratot és ikont választja típus szerint
  (új `i-cutlery` és `i-house` SVG szimbólumokkal), a placeholder és az
  `aria-label` is típusfüggő.
- Teszt: `testEventPlaceFieldCopyFollowsTheEventKind` (`ShiftEngineTests`).

---

### 50. Szóköz elvész az étteremnév szerkesztésekor (debounce + trim)

**Súlyosság:** közepes (több szavas nevek beírhatatlanok)
**Hely:** `DeliveryStat/Views/HistoryView.swift` – `scheduleRestaurantCommit`
(432–439. sor), `commitRestaurant` (442–453. sor); `DeliveryStat/Shared/ShiftEngine.swift`
– `normalizedRestaurant` (245–249. sor)
**Állapot:** javítva (2026-12-24)

**Ok:** az Előzmények étteremnév-mezője 700 ms gépelési szünet után ment
(`scheduleRestaurantCommit`). A `commitRestaurant` a draftot törli
(`restaurantDrafts[eventID] = nil`), a mentett értéket pedig a
`ShiftEngine.normalizedRestaurant(draft)` adja, ami **levágja** a szöveg elejéről
és végéről a szóközöket (245–249. sor). Ha a felhasználó egy szó után
megáll (pl. két szó között egy pillanatra), a mentés levágja a záró szóközt, a
mező visszaolvassa a rövidebb értéket, és a következő szó már
összeolvadva kerül utána. Több szavas nevet így nem lehet természetes módon
beírni.

**Javítási javaslat:**
- A draftot csak fókuszvesztéskor / `onSubmit`-nál töröld, ne a debounce-olt
  mentéskor; amíg a mező szerkesztésben van, a felület a draftot mutassa.
- A trimmelést ténylegesen csak a szerkesztés végén alkalmazd (a mentett
  érték persze maradhat trimmelt).
- A „változott-e” összehasonlítás is a normalizált értékekre történjen.
- Teszt: „Pizza Hut” beírása szünetekkel is „Pizza Hut” marad.

**Javítás:**
- A debounce-olt mentés (`persistRestaurantDraft`) már **nem törli a draftot**:
  csak a modell értékét írja be normalizálva, a mező addig a nyers draftot
  mutatja, így a szóköz a két szó között nem vész el.
- A draft törlése és a trimmelés a szerkesztés végére került
  (`finishRestaurantEditing`): fókuszvesztéskor (`@FocusState`
  `focusedRestaurantEventID` változása), `onSubmit`-nál és `onDisappear`-nél.
  Ilyenkor a normalized érték mentődik, majd a draft törlődik, és a mező a
  tárolt trimmelt értéket olvassa vissza.
- A „változott-e” összehasonlítás mindkét oldalon
  `ShiftEngine.normalizedRestaurant(...)`-dal történik, tehát a csak szóközben
  eltérő draft nem indít felesleges mentést/szinkront.
- Preview paritás: `preview/index.html` – `setEventRestaurant` normalizált
  no-op összehasonlítást végez, és nem írja felül a beviteli mező értékét
  szerkesztés közben; a `finishRestaurantEditing` (change/blur, Enter) zárja le
  a szerkesztést és állítja a mezőt a trimmelt modellértékre.
- Tesztek (`PayoutTests`):
  `testRestaurantNormalizationKeepsInnerSpacesAndTrimsOnlyTheEdges`,
  `testRestaurantCommittedWithTrailingSpaceIsStoredTrimmed`.

---

### 51. Megtévesztő „Térkép adatok – © OpenStreetMap közreműködők” sor a Beállításokban

**Súlyosság:** alacsony (félrevezető attribúció)
**Hely:** `DeliveryStat/Views/SettingsView.swift` – `aboutSettings`
(823–833. sor)
**Állapot:** nyitva

**Ok:** a Beállítások „Névjegy” csoportjában a „Térkép adatok” sor azt írja,
hogy a térképi adatok „© OpenStreetMap közreműködők”, és az OpenStreetMap
oldalát nyitja meg. A natív app térképe viszont az Apple **MapKit** (`Map` a
`MapView`-ban), amely a saját attribúcióját automatikusan megjeleníti; az
OpenStreetMap-sor tévesen azt sugallja, hogy az app OSM-adatokat használ, és
rossz helyre irányítja az attribúciót.

**Javítási javaslat:**
- Távolítsd el a sort, vagy cseréld a valós helyre: pl. „Térkép: Apple Térkép
  (MapKit)” link nélkül, vagy az Apple saját attribúciójára mutató szöveggel –
  attól függően, hogy a preview/webfelület használ-e OSM-ot.
- Ellenőrizd, hogy a preview-ban használt térkép és a natív app attribúciója
  ne mondjon ellent egymásnak.

---

## Állapot összefoglaló (2026-12-22)

*(Történeti állapot: ekkor még #45–#51 mind nyitva volt. A 2026-12-23-i
javításokat lásd a következő szakaszban.)*

**Nyitva:** #45–#51 (az éles használat hibái). A korábbi nyitott tétel (#37)
változatlanul nyitva; #17 részben (a DevMode Release-ben is elérhető maradt,
tudatos eltérésként).

## Állapot összefoglaló (2026-12-23)

**Javítva:** #45 – az undo többé nem hozza vissza a törölt eseményt (a `persist`
csak idegen store-token esetén merge-el, a visszavont esemény pedig
`locallyDeletedEventIDs`-ként kimarad a merge-ből).

**Javítva:** #49 – az esemény alatti hely-mező felirata és ikonja típus szerinti
(felvétel: „Étterem neve” / `fork.knife`, leadás: „Átadás helye” / `house`),
natívan és a preview-ban is.

**Nyitva:** #46–#48, #50–#51; #37 változatlanul; #17 részben.

## Állapot összefoglaló (2026-12-24)

**Javítva:** #48 – a megtett távolság időalapú simítással és odometer-anchorral
számolódik; a gyaloglás tempójú mozgás és a GPS-sodródás nem növeli a távot, a
valódi vezetés és a háttérbatchek távja megmarad.

**Javítva:** #50 – az étteremnév-draft a debounce-olt mentés után is megmarad, a
trimmelés csak fókuszvesztéskor / `onSubmit`-nál / elhagyáskor történik, így a
több szavas nevek szóközei nem vesznek el.

**Javítva:** #46 – a Live Activity gombjai csak a külön tárolt műszak-metaadatot
olvassák/írják, az útvonalfájlokhoz nem nyúlnak, és a reverse geocoding nem
blokkolja az intentet; natívan és a preview-ban is.

**Javítva:** #47 – az Előzmények csak műszak-metaadatot dekódol; a foreground
reload előbb a `changeToken`t ellenőrzi, majd háttérsoron dekódol/merge-el; az
útvonalpontok külön fájlban vannak és csak a részletnézet tölti be őket;
natívan és a preview-ban is.

**Javítva:** #37 – a `persist` fájl-I/O-ja (metadata olvasás/merge, JSON
kódolás, route- és állapotfájl írás) soros háttérsorra került, a fő szál csak
a snapshotot készíti és a completiont alkalmazza; coalescalt ismétlés
`needsPersist`-tel, biztonságos route-pont törlés, háttér-task a
háttérbe lépéshez; natívan és a preview-ban is (ott a nehéz panelek
következő frame-re halasztott, coalescalt renderelése).

**Javítva:** #17 – a DevMode hozzáférése bejelentkezett tester fiókhoz kötve
(`app_metadata.dev_mode == true`); a jelszó, a sózott digest és a jelszavas
dialógus kikerült a natív kódból és a preview-ból, a launch egyszeri
`refreshSession()` hívást végez, a bekapcsolt állapot felhasználónként
tárolódik, kijelentkezéskor/fiókváltáskor/revoke-kor kikapcsol.

**Nyitva:** #51.
