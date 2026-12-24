# DeliveryStat – Ötletpark

> Ötletek és fejlesztési irányok a DeliveryStathoz. Minden ötletnél jelölve van
> a **forrás** (kitől származik) és a **megvalósítási nehézség**.
>
> - **Forrás:** 🤖 Proaktív (AI javaslat) · 🙋 Saját (felhasználói ötlet) · 🤝 Vegyes
>   (a szövegben szegmensenként: `[🙋]` / `[🤖]`)
> - **Nehézség:** 🟢 Könnyű (~1 nap) · 🟡 Közepes (több nap, modell/sync/Live Activity
>   érintettség) · 🔴 Nehéz (új target, külső szolgáltatás, jelentős architektúra)
>
> Állapot: **Ötlet** (még nincs eldöntve, hogy bekerül-e) · ✅ **Kész** (implementálva) ·
> 🟨 **Részben kész** (ami elkészült, a leírásban jelezve)

## Rendelések és műszak közben

### Rendelés-párosítás és időzítés
- **Forrás:** 🤖 Proaktív
- **Nehézség:** 🟡 Közepes
- **Leírás:** Minden leadáshoz hozzárendeljük a hozzá tartozó felvételt, és a
  műszak részleteinél látszik a rendelésenkénti idő, távolság, várakozás az
  étteremben és a Ft/rendelés. A párosítási logika a `ShiftEngine`-be kerül,
  így offline is működik, és a Live Activity is ugyanazt használhatja.
- **Miért hasznos:** Az adatok már ma is megvannak (`OrderEvent` időbélyeggel,
  típushoz kötött események), csak kiaknázatlanok.
- **Nyitott kérdés:** Több nyitott felvétel esetén melyik leadás melyikhez
  tartozzon (FIFO vagy legközelebbi)?

### Élő rendelésidő a térképen és a Live Activity-ben
- **Forrás:** 🤖 Proaktív
- **Nehézség:** 🟡 Közepes
- **Leírás:** A Live Activity/Dynamic Island és a térkép mutatja a felvétel óta
  eltelt időt, és jelez, ha a várakozás túl hosszú.

### Utolsó esemény visszavonása
- **Forrás:** 🤖 Proaktív
- **Nehézség:** 🟢 Könnyű
- **Állapot:** ✅ Kész (PR #1, 2026-12-20; a #45 mentési hiba javítva
  2026-12-23)
- **Leírás:** Véletlen felvétel/leadás visszavonása (undo) a térképen és a
  Live Activity után is.
- **Megvalósítás:** Undo gomb a térképen (natív + preview); a legfrissebb
  időbélyegű eseményt vonja vissza, ha a `pickupCount >= eventDropCount`
  invariáns sértetlen marad. Megosztott store újratöltés miatt a Live
  Activityből érkezett esemény is visszavonható; a törölt esemény
  `locallyDeletedEventIDs`-ként a merge-ből is kimarad, így mentés után sem
  kerül vissza (`docs/BUGS.md` #45).

### Esemény idejének és pozíciójának szerkesztése
- **Forrás:** 🤖 Proaktív
- **Nehézség:** 🟡 Közepes
- **Állapot:** ✅ Kész (PR #1, 2026-12-20)
- **Leírás:** Az előzményekben korábban csak a hely neve (étterem / átadás
  helye) volt szerkeszthető; legyen módosítható az esemény időpontja és helye is.
- **Megvalósítás:** Előzmény műszak-részleteinél esemény-szerkesztő sheet:
  dátum/idő választó + térképes pozícióválasztás (a preview-ban lat/lng mezők
  is), validációval.

### Kézi korrekciók
- **Forrás:** 🤖 Proaktív
- **Nehézség:** 🟡 Közepes
- **Állapot:** 🟨 Részben kész (PR #1, 2026-12-20)
- **Leírás:** Műszak kezdete/vége módosítása, kimaradt műszak felvétele, esetleg
  műszakok összevonása/szétválasztása.
- **Megvalósítás:** Műszak kezdet/vége szerkesztése (aktív műszaknál csak a
  kezdete) és kimaradt műszak felvétele (kezdet/vége, bevétel, megtett km,
  kézzel megadott leadásszám) kész. A műszakok összevonása/szétválasztása
  elhalasztva, még nyitott.

### Kedvenc éttermek
- **Forrás:** 🤖 Proaktív
- **Nehézség:** 🟢 Könnyű – 🟡 Közepes
- **Leírás:** Mentett koordinátákkal és autocomplete-tel; a visszatérő rendeléseknél
  nincs szükség reverse geocodingra.

## Statisztika és pénz

### Bővebb statisztika
- **Forrás:** 🤖 Proaktív
- **Nehézség:** 🟡 Közepes
- **Leírás:** Ft/km, Ft/leadás, napszak szerinti bontás, heti trend,
  kerületenkénti hotspot-térkép (a beépített kerületi geometriával), heti cél
  és haladás. A statisztika tab legyen az app fő „visszatérő” képernyője.
- **Miért hasznos:** A jelenlegi statisztika még szűk; a meglévő adatokból
  jóval több insight kihozható.

### Költségek és nettó profit
- **Forrás:** 🤖 Proaktív
- **Nehézség:** 🟡 Közepes
- **Leírás:** Üzemanyag/költség műszakonként, Ft/km, nettó profit a bevétel után.

### Havi riport exportálása
- **Forrás:** 🤖 Proaktív
- **Nehézség:** 🟡 Közepes
- **Leírás:** PDF/CSV összegzés (műszakok, km, leadások, payout) saját nyilvántartáshoz
  vagy a diszpécsernek.

### Műszak-összehasonlítás
- **Forrás:** 🤖 Proaktív
- **Nehézség:** 🟡 Közepes
- **Leírás:** Ez a hét az előzőhöz képest, legjobb óra/nap, sorozatok (streak),
  átlag műszakonként.

### Útvonal exportálása
- **Forrás:** 🤖 Proaktív
- **Nehézség:** 🟢 Könnyű – 🟡 Közepes
- **Leírás:** GPX export vagy megosztható összegző kép egy műszakról.

## Rendszerintegráció

### Siri / Shortcuts / App Intents
- **Forrás:** 🤖 Proaktív
- **Nehézség:** 🟡 Közepes
- **Leírás:** „Felvétel”, „Leadás”, „Műszak indítása” hangvezérléssel vagy
  Shortcuts-ból, kézhasználat nélkül.

### Apple Watch companion
- **Forrás:** 🤖 Proaktív
- **Nehézség:** 🔴 Nehéz
- **Leírás:** Felvétel/leadás jelölése az órán, telefon elővétele nélkül.

## Kisebb fejlesztések és technikai

### `Localizable.xcstrings` bevezetése
- **Forrás:** 🤖 Proaktív
- **Nehézség:** 🟡 Közepes (mechanikus)
- **Leírás:** A magyar szövegek String Catalogba emelése, hogy később angol/német
  nyelvet nézetek módosítása nélkül lehessen hozzáadni.

### Polyline egyszerűsítése
- **Forrás:** 🤖 Proaktív
- **Nehézség:** 🟢 Könnyű
- **Állapot:** ✅ Kész (PR #1, 2026-12-20)
- **Leírás:** Hosszú műszakok útvonalának ritkítása az előzmények detail térképén
  a jobb teljesítmény érdekében.
- **Megvalósítás:** Douglas–Peucker egyszerűsítés (~3,5 m tolerancia, max 1500
  pont) csak az előzmény detail térkép read-only megjelenítésén (natív +
  preview); az élő térkép és a tárolt pontok változatlanok.

### Sync konfliktusok visszajelzése
- **Forrás:** 🤖 Proaktív
- **Nehézség:** 🟡 Közepes
- **Leírás:** Jelezze az app, ha egy műszakot másik eszköz felülírt vagy lehúzott.

---

## Felhasználói ötletek

> Ide kerülnek a saját ötletek (🙋 Saját), illetve a vegyes ötletek szegmensenként
> jelölve. Az alábbi tételek a 2026-12-20-i éles használat tapasztalataiból
> származnak (a kapcsolódó hibákat lásd: `docs/BUGS.md` #45–#51; közülük a #45
> és a #49 2026-12-23-án javítva).

### Rendelési életciklus: elfogadás és megérkezés
- **Forrás:** 🙋 Saját
- **Nehézség:** 🟡 Közepes
- **Leírás:** A jelenlegi modell csak felvételt és leadást ismer. Éles műszakban
  hasznos lenne az is, ha a sofőr rögzítheti, hogy a rendelést elfogadta, és
  hogy megérkezett az étteremhez (majd onnan felvette) – így látszódna a valós
  felvételi időpont és az étteremben töltött várakozás. A térkép gombjai és a
  Live Activity is ezt a folyamatot követné.
- **Nyitott kérdés:** külön eseménytípusok legyenek-e (`accepted`, `arrived`) a
  meglévő `pickup`/`dropoff` mellett, vagy csak egy „megérkeztem” időbélyeg a
  felvétel mellett?

### Undo újratervezése
- **Forrás:** 🙋 Saját
- **Nehézség:** 🟡 Közepes
- **Leírás:** Az „Utolsó visszavonása” éles használatban nem működött (a mentést
  követő visszakerülés hibája: `BUGS.md` #45, javítva 2026-12-23). A jelenlegi
  forma viszont csak a legfrissebb eseményt vonja vissza, visszajelzés nélkül
  arról, hogy pontosan melyiket. Az újratervezés: a visszavonás előtt mutassa
  meg, melyik eseményt fogja törölni (időpont + típus), legyen visszaigazolás
  vagy redo. Tetszőleges (nem csak a legutolsó) esemény visszavonása is szóba
  jöhet.

### Esemény törlése egyenként
- **Forrás:** 🙋 Saját
- **Nehézség:** 🟢 Könnyű – 🟡 Közepes
- **Leírás:** Az Előzményekben egy esemény ideje és helye szerkeszthető (PR #1),
  de önmagában nem törölhető. Legyen az esemény-szerkesztőben „Esemény
  törlése” (visszaigazolással), tetszőleges eseményre, a
  `pickupCount >= eventDropCount` invariáns megtartásával. Ez a #45-nél
  bevezetett `locallyDeletedEventIDs` alapú törlés-kezelésre épül (a törlést a
  merge-nek is tiszteletben kell tartania).

### Az esemény címszövege és a pin szétválasztása
- **Forrás:** 🙋 Saját
- **Nehézség:** 🟡 Közepes
- **Leírás:** Ma az eseményhez egy koordináta és egy szöveges név tartozik. A
  két adat legyen egymástól függetlenül szerkeszthető: a pin a valós helyet
  jelölje, a szöveges név/megjegyzés pedig kézzel írható legyen anélkül, hogy a
  pozíció szerkesztése vagy a reverse geocoding felülírná, és a név módosítása
  ne mozdítsa el a pint.

### Szünet funkció
- **Forrás:** 🙋 Saját
- **Nehézség:** 🟡 Közepes
- **Leírás:** Műszak közbeni szünet (pl. étkezés, tankolás, várakozás)
  jelölhető legyen: a műszakidő és a megtett távolság szünet alatt ne gyűljön
  (vagy külön „szünet” szakaszként jelenjen meg). A térkép és a Live
  Activity is mutassa a szünet állapotát.
- **Kapcsolódó:** a Live Activity „Leállítás” gombját eltávolítottuk (lásd
  lentebb „A »Leállítás« gomb eltávolítása a Live Activityből”), így nem lehet
  véletlenül lezárni a műszakot.

### Felvétel/leadás hangvezérléssel vagy NFC-vel
- **Forrás:** 🤝 Vegyes
- **Nehézség:** 🟡 Közepes (hang) / 🔴 Nehéz (NFC)
- **Leírás:** [🙋] Kézhasználat nélkül, vezetés közben is legyen rögzíthető a
  felvétel/leadás: hangvezérléssel (Siri / Shortcuts / App Intents – részben
  egybevág a fenti „Siri / Shortcuts / App Intents” ötlettel), illetve
  NFC-címke leolvasásával az étteremben vagy a vevőnél. [🤖] Az NFC-hez külön
  entitlements és háttérben futó olvasás kell, ezért az nagyobb munka.

### Térkép-szolgáltató váltása
- **Forrás:** 🙋 Saját
- **Nehézség:** 🔴 Nehéz
- **Leírás:** Lehessen választani a térkép forrása között (pl. Apple Maps /
  Google Maps / OpenStreetMap-alapú csempék) a Beállításokban. Az Apple Maps
  ingyenes és natív, de a házszámok/kerületnevek hiányosak (lásd a következő
  ötletet); egy másik szolgáltatóhoz kulcs, új SDK és saját attribúció kell.
- **Kapcsolódó:** a Beállítások most tévesen OpenStreetMap-attribúciót mutat
  (`BUGS.md` #51).

### Házszámok és kerületi feliratok a térképen
- **Forrás:** 🙋 Saját
- **Nehézség:** 🟡 Közepes
- **Leírás:** Az Apple Maps nagyításnál nem mindenhol mutat házszámokat, és a
  kerületnevek sem látszanak a saját kerületi rétegen. A meglévő kerületi
  geometria (`BudapestDistrictBoundaries`, `MapView.districtOverlays`) fölé
  kerüljön kerületnév-felirat, nagy zoomnál pedig jelenjenek meg a házszámok
  (saját cím-adatból vagy geocodingból).

### Ellenőrzött helyszín-lista (éttermek) lenyíló menüje
- **Forrás:** 🤝 Vegyes
- **Nehézség:** 🔴 Nehéz (új Supabase-tábla, admin jóváhagyás, sync)
- **Leírás:** [🙋] A felvételnél ne a reverse geocoding találgassa az étterem
  nevét, hanem egy lenyíló listából lehessen kiválasztani a helyszínt. [🤖] Ez
  csak bejelentkezett, szinkronizáló felhasználóknak elérhető; a lista egy
  külön, admin által jóváhagyott katalógustáblából jön (cím + név), nem
  POI-keresésből és nem offline módban. A kiválasztott helyszín neve és
  koordinátája az eseményre kerül.
- **Nyitott kérdés:** hogyan kerül be új helyszín a katalógusba (felhasználói
  javaslat → admin jóváhagyás), és mi történik offline vagy kijelentkezett
  állapotban?

### Dynamic Island: km és darabszámok
- **Forrás:** 🙋 Saját
- **Nehézség:** 🟢 Könnyű
- **Leírás:** A Dynamic Island összecsukott (compact/minimal) állapota most csak
  ikont és órát mutat (`ShiftLiveActivity.swift`), pedig a
  `ContentState` már tartalmazza a `distanceMeters`, `pickups`, `dropoffs`
  értékeket. Kerüljön ki a kompakt nézetbe is a megtett km és/vagy a
  felvétel–leadás számláló.

### A „Leállítás” gomb eltávolítása a Live Activityből
- **Forrás:** 🙋 Saját
- **Nehézség:** 🟢 Könnyű
- **Állapot:** ✅ Kész (2026-12-24)
- **Leírás:** A Live Activity kártyáján a „Leállítás” gomb
  (`StopShiftLiveActivityIntent`, `ShiftLiveActivity.swift`)
  egyetlen érintéssel, véletlenül is lezárja a műszakot – zsebben, kocsiban
  tartva a telefont. A műszak leállítása maradjon a fő appban (esetleg
  megerősítéssel), a Live Activity csak a felvétel és a leadás gombokat
  mutassa. A véletlen leállítás után a műszak újraindítása már nem ugyanaz,
  mint a folytatása.
- **Megvalósítás:** A „Leállítás” gomb kikerült a natív Live Activityből
  (`ShiftLiveActivity.swift`) és a preview Dynamic Islandjéből is; a kártya
  csak a Felvétel és Leadás gombokat mutatja. A `StopShiftLiveActivityIntent`,
  a `ShiftActivityActions.stopShift()` és a hozzá tartozó `end(finished:)`
  törölve. A műszak leállítása a fő appban marad, csúszkás megerősítéssel
  (`SlideToConfirm` a `MapView`-ban, illetve a preview csúszkája).

### Payout-bontás a műszak részleteinél
- **Forrás:** 🙋 Saját
- **Nehézség:** 🟡 Közepes
- **Leírás:** A műszak részleteinél a payout ne csak egyetlen összeg legyen,
  hanem látszódjon, miből áll össze (pl. alapdíj, km-díj, rendelésenkénti díj,
  borravaló, bónusz). Ma a `Shift.payout` egyetlen szám, ezért vagy
  rendelésenként kell rögzíteni a díjakat, vagy a bontás kézzel megadott
  tételekként vihető fel.
- **Nyitott kérdés:** a szolgáltató elszámolása milyen tételeket tartalmaz
  pontosan? Amíg ez nem ismert, a bontás kézi tételekből állna.
