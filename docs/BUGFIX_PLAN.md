# DeliveryStat – hibajavítási terv (docs/BUGS.md, 21 tétel)

> **Történeti dokumentum.** Ez a fájl a 2026-12-15-i javítási kör (#1–#41)
> terve és naplója; azóta a `docs/BUGS.md` tovább bővült (#42–#51). A
> naprakész állapot mindig a `docs/BUGS.md`-ben van. A lezárás óta felülírt
> részeket a fájl végén a „Frissítés (2026-12-22)” és „Frissítés (2026-12-23)”
> szakaszok sorolják fel.

Forrás: `DeliveryStat/docs/BUGS.md`. A doksi sorszámai a valós útvonalakra:
`DeliveryStat/DeliveryStat/...` (az app), `DeliveryStat/DeliveryStatLiveActivity/...` (Live Activity extension).

## Állapot: mind a 7 fázis végrehajtva (2026-12-15)

| Fázis | Tételek | Állapot |
|---|---|---|
| 0 | #17 DevMode `#if DEBUG`*, #14 MapView precedencia, #21 dupla dismiss, #18 minta-konfig | kész* |
| 1 | #2, #1, #9, #10, #11, #16 + preview mock | kész |
| 2 | #6, #5, #12, #13 + `DeliveryStatTests` cél + CI `xcodebuild test` | kész |
| 3 | #7 egy óra (`uploadedUpdatedAt`), #8 `pendingSync` sor | kész |
| 4 | #3 `AccountSwitchPolicy` + karantén + fióktörlés journal-ürítés | kész |
| 5 | #4 `reconcileLocalShifts()` | kész |
| 6 | #15 `bestDays`, #20 dokumentáció | kész |

(*) A **#17** később, terméktulajdonosi döntésre módosult: a DevMode
Release-ben is elérhető marad, jelszóval védve (sózott SHA-256 digest, nyílt
jelszó nélkül) – lásd `BUGS.md` #17 megjegyzése (2026-12-16) és „Frissítés
(2026-12-22)” lent.

## Fő döntések

- **#7 (órák):** nincs DB-séma változás. A journal a felhőben lévő
  `updatedAt` értéket tárolja (`uploadedUpdatedAt`), a merge ezt hasonlítja a
  helyi `syncTimestamp`-hoz – azonos értéktér, nincs gépóra vs. szerveróra.
- **#4 (cold-start):** ugyanez az érték adja a cold-start felismerést: dirty, ha
  `uploadedUpdatedAt[id] != shift.syncTimestamp`.
- **#3 (fiókváltás):** `AccountSwitchPolicy` – migráció csak az első fióknál.
  Más fióknál a helyi műszakok kezdetben `localOnlyShiftIDs`-be kerültek: soha
  nem töltődnek fel, a Beállításokban törölhetők. **Később felülírva:** a
  `BUGS.md` #23/#43 a karantént a közös állapotba tette
  (`SharedState.quarantinedShifts`, `AccountSwitchPlan`,
  `journal.quarantineOwners`), és visszalépéskor a korábbi fiók sorai
  visszakerülnek. A `localOnlyShiftIDs` / `AccountSwitchPolicy` csak örökölt
  megoldás.
- **#5/#6 (tárolás):** `NSFileCoordinator` + `.bak` + `loadResult()`; sérült
  fájl esetén az app nem ír (read-only mód), és figyelmeztet.
  `SharedStateMerge` nem támaszt fel törölt műszakot
  (`locallyDeletedShiftIDs`; később a #45 az eseményekre is bevezette a
  `locallyDeletedEventIDs`-t).

## Nyitott pont (nem kód)

- A `.gitignore` már kizárja a `Secrets.xcconfig`-ot; a helyi Supabase /
  Google / hCaptcha kulcsok rotálása továbbra is javasolt, mert a minta-fájl
  korábban valódi értékeket tartalmazott (a git-előzményben is). Lásd még:
  `BUGS.md` #18.
- Supabase: a „Confirm email” **kötelezően OFF**. Az app nem támogat
  megerősítéses folyamatot; ha a szerver mégis session nélküli usert ad vissza,
  a regisztráció hibát jelez (log: „Confirm email must be OFF”). Lásd még:
  `BUGS.md` #29 és a Supabase-bekezdés a „Javítások állapota (2026-12-15)”
  szakaszban.

## Ellenőrzés

- Lokálisan (Windows) nincs Swift-fordító: a CI (`ios-ci.yml`) adja a jelet.
- JS szintaxis: `node --check` a preview `<script>` blokkjára – OK.
- `project.pbxproj`: zárójel- és ID-konzisztencia ellenőrizve (minden hivatkozott
  ID definiált, nincs duplikáció).

## Újraátvizsgálás (2026-12-15)

A teljes projekt újbóli átnézése 21 új tételt talált (BUGS.md 22–41). A
legfontosabbak:

- **#22** hiányzó `PrivacyInfo.xcprivacy` (App Store-blokkoló),
- **#23** a fiókváltás karanténja nem oldódik fel (A→B→A), a korábbi fiók
  sorai látszanak a B felületén,
- **#24** GPS-batch: csak az utolsó minta kerül a műszakba,
- **#26** egy olvasási hiba miatt az egész munkamenet írásvédett lesz,
- **#25** a minta-konfig kötőjeles helyőrzőit valódi értéknek veszi.

A tételek a BUGS.md-be javítási javaslattal kerültek be. Ez a szakasz a
felmérés állapotát rögzíti; a javítások többsége még aznap megtörtént (lásd
lent: „Javított új tételek”, „Lezárás”).

## CI beüzemelése (2026-12-15)

- Repó: `viktoreory/delivery-stat-ios-build` (public → a standard macOS runner
  ingyenes és korlátlan).
- A `macos-15` (arm64) pool telített volt: két futás 15 perc után
  „The job was not acquired by Runner of type hosted” hibával esett el.
  Átállítva `macos-15-intel`-re (külön x64 pool, ugyanaz az Xcode 16.x /
  iOS 18 szimulátor-készlet) → a gép 8–11 másodperc alatt megjön.
  (Később a CI tovább bővült: `workflow_dispatch`-nál választható futatópool
  és rotáció a `scripts/ci-auto-retry.ps1` scripttel – lásd
  `.github/workflows/ios-ci.yml`.)
- A teszt destination már nem név szerinti: `simctl` választ UDID-t, a lépés
  kilistázza a szimulátorokat.
- A teszt lépés szándékosan nem `-quiet`, hogy az `XCTAssert` hibák a logban
  legyenek.
- Első zöld futás: `49518790421` (22m44s). A CI által feloldott verziók
  alapján a GoogleSignIn (10.1.0) és a HCaptcha (4.1.0) `exactVersion`-re
  állítva, a `Package.resolved` commitolva (`.gitignore`-ból kivéve).

## Javított új tételek (2026-12-15)

- **#22** privacy manifest: `DeliveryStat/PrivacyInfo.xcprivacy` +
  `DeliveryStatLiveActivity/PrivacyInfo.xcprivacy`, mindkettő a target
  Copy Bundle Resources fázisában; UserDefaults `CA92.1`, nincs tracking.
- **#24** GPS-batch: `ShiftEngine.appendPoints(state:samples:)`, a teljes batch
  időrendben, a műszak kezdete előtti minták kiszűrve.
- **#23 + #41** karantén a közös állapotban (`SharedState.quarantinedShifts`),
  pull-oldali auto-gyógyítás, és egyszeri `schemaVersion`-migráció (nem tölti
  fel újra az előzményt). Az A→B→A feloldáshoz akkor
  `journal.localOwnerUserID` került be; ezt később a `BUGS.md` #43 váltotta
  fel (`journal.quarantineOwners`, schemaVersion 3).

Hátralévő új tétel ekkor: **#37** (main-thread persist I/O, szándékosan nyitva
– a #36 utáni állapotban mérni kell). A **#34** dokumentáció-frissítés már a
lenti „Lezárás” szakaszban, javítottként szerepel.

## Lezárás (2026-12-15)

Minden tétel javítva a #37 kivételével:

- #22 privacy manifest, #23 karantén+owner, #24 GPS-batch, #25 helyőrzők,
  #26 sérült tár, #27 fókusz, #28 semleges vendég-buborék, #29 e-mail
  megerősítés kivéve, #30 formatter-cache, #31 inkrementális szegmentálás,
  #32 StreetDetail cache, #33 átfedés-alapú statisztika + órabér, #34 docs,
  #35 POST-only edge function, #36 felesleges írás kihagyva, #38 közös
  számformázó, #39 őszinte preview, #41 egyszeri migráció.
- Tesztek bővítve: batch, karantén-merge, migráció, sérült tár, config
  validáció, payout formázás.
- Nyitva: **#37** – csak mérés után érdemes aszinkron író sort bevezetni.

## Frissítés (2026-12-22)

A fenti lezárás (2026-12-15) óta a `docs/BUGS.md` tovább bővült; ez a fájl
történeti napló marad, a naprakész állapot a `BUGS.md`-ben van:

- **#17** – nem `#if DEBUG` lett: terméktulajdonosi döntésre a DevMode
  Release-ben is elérhető, jelszóval védve (BUGS #17 megjegyzés, 2026-12-16).
  A `BUGS.md` ezért #17-et „Részben” állapotúnak jelöli.
- **#23** – a `localOwnerUserID`-t a BUGS #43 váltotta fel
  (`journal.quarantineOwners`, schemaVersion 3); a karantén végleges modellje:
  `SharedState.quarantinedShifts` + `AccountSwitchPlan`.
- **#42–#44** – 2026-12-16-i javítások, amelyek már nem szerepelnek ebben a
  tervben: `UIBackgroundModes` a buildelt bundle-ben (#42), B→A fiókváltás
  RLS 42501 (#43), App Group megjelenésekor történő migráció (#44).
- **#37** – változatlanul szándékosan nyitva.
- **#45–#51** – a 2026-12-20-i éles használat hibái; 2026-12-22-én mind
  **nyitva** volt. 2026-12-23-án a **#45** és a **#49** javítva lett, a többi
  nyitva (lásd lent).
- A **#1–#41** tételek sorszáma és a fenti javítási leírások ettől függetlenül
  érvényesek, kivéve a fent jelzett #17-et és #23-at.

## Frissítés (2026-12-23)

- **#45 – javítva:** az `undoLastEvent()` által törölt esemény többé nem jön
  vissza. Az `AppState` mostantól `lastObservedStoreToken`-nel különbözteti meg
  a saját helyi módosítást az idegen (Live Activity) store-írástól, a
  visszavont esemény id-je pedig `locallyDeletedEventIDs`-ként kimarad a
  `SharedStateMerge.merge` / `mergeActive` stored oldaláról. Tesztek:
  `testMergeDoesNotResurrectALocallyUndoneEvent`,
  `testUndoLastEventDoesNotComeBackAfterPersist`,
  `testUndoRemovesAnEventRecordedByLiveActivity`.
- **#49 – javítva:** az esemény alatti hely-mező felirata és ikonja típus
  szerinti (felvétel: „Étterem neve” / `fork.knife`, leadás: „Átadás helye” /
  `house`), a natív `HistoryView`-ban és a `preview/index.html`-ben is, az
  accessibility feliratokkal együtt. Teszt:
  `testEventPlaceFieldCopyFollowsTheEventKind`.
- **Nyitva:** #46–#48, #50–#51; #37 változatlanul; #17 részben.
