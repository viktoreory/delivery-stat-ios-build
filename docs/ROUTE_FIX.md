# Route eltűnés és részletnézet-görgetés javítási terv (handover)

**Dátum:** 2026-12-26
**Állapot:** terv, kód még nem módosult
**Érintett terület:** Előzmények → zárt műszak részletnézete (natív app)
**Kapcsolódó korábbi munkák:** #37 (perzisztálás háttérsorra), #46/#47 (metadata és route szétválasztása, lusta route betöltés)

---

## 1. Probléma összefoglaló

Két, a legfrissebb builden tapasztalt hiba:

1. **Egyik zárt műszaknál sem látszik az útvonal.** Csak a felvételi/leadási pinek jelennek meg, a pontokat összekötő vonal és a műszak kezdőpont jelölője nem. Három éles, zárt műszak mentése van az eszközön, mindháromnál hiányzik.
2. **A zárt műszak részletképernyőjének görgetése laggol.** Nem az Előzmények lista, hanem a `ShiftDetailView` (összefoglaló, térkép, metrikák, rendelések listája) görgetése akadozik. A vizsgált műszakban 35 esemény van.

## 2. Diagnosztika a éles eszközről

A Beállítások → Diagnosztika képernyő szerint:

- **App Group: NEM érhető el**
- **Tároló: UserDefaults (csak ez az app)**
- Fiók: bejelentkezve, 3 feltöltött jelöléssel, 0 dirty, utolsó szinkron sikeres
- Karantén: 0

Ez a kulcs: az eszköz buildjében nincs működő App Group container, ezért a `SharedStore` a UserDefaults fallbacket használja.

---

## 3. Root cause: miért tűnt el minden zárt műszak útvonala

### 3.1. A tényleges hibaút

1. `SharedStore.usesRouteFiles` értéke `routesDirectoryURL != nil`. App Group nélkül a `groupContainerURL` `nil`, tehát **nincs route fájl tároló**.
2. Ilyenkor a `SharedStore.save` szándékosan **nem** szedi ki a pontokat a perzisztált állapotból: a UserDefaultsba írt állapot inline tartalmazza a pontokat (ez helyes fallback viselkedés).
3. Az `AppState` viszont mentés után **ettől függetlenül** meghívja a `stripPersistedRoutePointsFromMemory(_:)`-t, amely a zárt műszakok `points` tömbjét kiüríti a memóriabeli `state.shifts` elemeiből.
4. A `ShiftDetailView` ezután `routePoints`-szal a `loadedRoutePoints`-ra esik vissza, és a `.task(id: current.id)` → `loadRouteIfNeeded()` → `SharedStore.loadRoute(for:)`-t hívja.
5. `SharedStore.loadRoute` App Group nélkül azonnal üres tömböt ad vissza, mert `routeFileURL(for:)` `nil`. Ugyanez igaz a `routeExists(for:)`-ra is.
6. A `ShiftRouteMap` üres `points` tömböt kap: sem `MapPolyline` szegmens, sem `StartMapPin` nincs (a kezdőpont pin is a `points.first`-ből jön), csak az `events` pinek maradnak.

vagyis a pontok nagy valószínűséggel **még mindig ott vannak a helyi UserDefaults állapotban**, csak a részletnézet nem tud hozzájuk jutni, miután az `AppState` kiürítette a memóriabeli másolatot.

### 3.2. Kapcsolódó kockázatok ugyanebből a gyökérből

- **Feltöltés:** a `SyncCoordinator.pushDirtyShifts` csak akkor olvas route fájlt, ha a memóriabeli `shift.points` üres. Fallback módban ilyenkor a `loadRoute` üres tömböt ad, így előfordulhat, hogy **üres route megy fel a felhőbe** arra a műszakra, amelynek pontjait az `AppState` már kiürítette a memóriából. (A helyi UserDefaultsban a pontok ettől még megvannak.)
- **Szinkron pull:** a `RemoteShift` tartalmazza a `route` mezőt, és az `applySyncedShifts` bizonyos ágai (új sor, vagy amikor a távoli sor nyer) a **pontokkal együtt** teszik vissza a zárt műszakot a memóriabeli `state.shifts`-be. Emellett a `SharedStore.save` ilyenkor felülírhatja a helyi route fájlt a távoli (esetleg régebbi, kevesebb pontos) route-tal. Ez sérti a #47 azon alapelvét, hogy a zárt műszakok pontjai ne legyenek benne a memóriabeli metaadat-állapotban.
- **Néma hiba:** a `SharedStore.loadRoute` minden hibát (nincs fájl, dekódolási hiba, koordinációs olvasási hiba) csendben üres tömbbel kezel, a részletnézetben nincs külön töltés/hiány/hiba állapot.

### 3.3. Amit ez a magyarázat kizár / megerősít

- Nem a szimpla „frissen lezárt műszak + háttérmentés” verseny az egyetlen ok: az minden zárt műszaknál jelen lévő hibát nem magyarázna.
- A kezdőpont jelölőjének hiánya megerősíti, hogy a `ShiftRouteMap` valóban nulla pontot kap, nem csak a polyline rajzolás romlott el.
- A javításnak nem csak a részletnézetet kell rendbe tennie, hanem a route tárolás fallbackjét és a szinkron route-kezelését is, különben a feltöltés és a következő pull újra elrontja az állapotot.

---

## 4. Root cause: miért laggol a részletképernyő görgetése

A `ShiftDetailView` egyetlen `ScrollView`-ban épül fel:

- `summaryCard`
- `ShiftRouteMap` (MapKit `Map`)
- `metricsGrid`
- `eventsSection`: sima `VStack` + `ForEach`, tehát **minden esemény azonnal felépül** (35 db a vizsgált műszaknál)
- a képernyő fölött a RootView glass tab barja és a MapKit térkép is jelen van

Az eseménylista kártyája `GlassBackground` (`.ultraThinMaterial`), és **minden esemény helymezője külön `.glassSurface` = újabb `.ultraThinMaterial`**. Egy görgetett `ScrollView`-ban ez egymásba ágyazott, élő blur rétegek tucatjait jelenti, amelyeket a görgetés minden frame-jében újra kell komponálni. Ez tipikus frame drop forrás.

További súlyosbítók:

- Az eseménysorok `restaurantBinding(for:)` closure-je minden hozzáféréskor a `current.events.first { ... }`-ben keres, és a sorok dátum/koordináta szöveget renderelés közben formáznak.
- Az `eventAddresses` szótár címfeloldás közben többször változik, ilyenkor a teljes `ShiftDetailView` teste újrafut.
- A `ShiftRouteMap` `onChange(of: points)` nagy tömböknél drága összehasonlítást végez, bár a mostani képen pontok nélkül is laggol, tehát ez nem fő ok.

---

## 5. Javítási terv

### A. Helyi route-tár App Group nélkül

**Cél:** a route fájlok mindig használhatók legyenek, akkor is, ha az App Group container nem érhető el.

- A `SharedStore.routesDirectoryURL` fallbackje legyen az app saját Application Support könyvtára alatti `deliveryStat-routes` mappa (pl. `Application Support/DeliveryStat/deliveryStat-routes`).
- A `usesRouteFiles` ennek megfelelően legyen igaz, ha a group container **vagy** a helyi fallback könyvtár használható.
- A metadata továbbra is a meglévő helyen maradhat (UserDefaults fallback), csak a route pontok kerülnek fájlba.
- A helyi fallback útvonal legyen egyértelműen elkülönítve a group container útvonalától, hogy ne keveredjenek fájlok.

**Migráció (a mostani 3 műszak helyreállításához):**

- A `migrateInlineRoutesIfNeeded` működjön a helyi fallback route-tárral is: a UserDefaults állapotból az inline pontokat kiírja a helyi route fájlokba, majd a metadata állapotból kiveszi őket.
- A migrációra már megvan a minta a `loadMetadataOnce` → `migrateInlineRoutesIfNeeded` úton, csak a route-tár feloldását kell kiterjeszteni.
- Ha egy shift route fájlja hiányzik, de a UserDefaults állapotban még inline vannak a pontjai, a migráció/önjavítás írja ki őket.
- Fontos: a migráció csak akkor írja át a metadata állapotot pontok nélkülre, ha **minden** pontot sikerült kiírni (`allMoved` minta már adott).

**Védelem az `AppState`-ben:**

- A `stripPersistedRoutePointsFromMemory(_:)` csak akkor ürítse a memóriabeli pontokat, ha a route-tár tényleg elérhető és a mentés sikeres volt (`SharedStore.usesRouteFiles` / sikeres `saveRoute`).
- Ha a route kiírása nem lehetséges, a pontok maradjanak a memóriában, hogy a térkép és a feltöltés működjön.

**Diagnosztika:**

- A Beállítások → Diagnosztika mutassa a route-tár módját is (pl. „App Group” / „helyi fallback”) és opcionálisan a route fájlok számát vagy egy zárt műszak pontszámát, hogy hasonló hiba a jövőben azonnal látható legyen.

### B. Részletnézet route-betöltése

- A `ShiftRouteMap` mindig a shift ID alapján betöltött route-ot kapja zárt műszaknál; a memóriabeli `current.points` csak addig legyen elsődleges, amíg ott vannak a pontok, de a betöltés ne maradjon el miattuk.
- A betöltési kulcs változzon meg akkor is, ha a memóriabeli pontok eltűnnek (pl. a háttérmentés befejeződik), és ilyenkor töltsön újra a route-tárból.
- A `SharedStore.loadRoute` hibáit ne nyelje el teljesen: a részletnézet tudjon „töltés…”, „nincs útvonal”, „hiba” állapotot mutatni, és legyen újrapróbálás.
- A kezdőpont pin csak akkor jelenjen meg, ha tényleg van legalább egy betöltött pont.

### C. Szinkron: route és metadata szétválasztása

- A `RemoteShift.shift` által visszaadott zárt műszakból a **pontokat el kell dobni** a memóriabeli állapotba illesztés előtt (`withoutRoutePoints()`), mert #47 óta a zárt shiftek pontjai nem a memóriabeli `state.shifts`-ben élnek.
- A pull során:
  - ha a helyi route fájl hiányzik és a távoli `route` nem üres → mentsük a route-tárba;
  - ha a távoli route újabb/teljesebb, mint a helyi (ehhez kell egy egyértelmű szabály, pl. pontszám vagy `updatedAt` alapú döntés) → frissítsük a route fájlt;
  - a metadata-merge továbbra is pontok nélkül történjen.
- A push továbbra is a route-tárból hidratálja a feltöltendő shiftet (`SharedStore.loadRoute(for:)`), de most már fallback módban is működő route-tárból.
- A `SharedStore.save` route fájl írási sorrendje maradjon: **előbb route fájlok, utána metadata** (crash esetén se vesszen el a pont).
- Érdemes átnézni a `SharedStateMerge.merge` zárt shift ágát is: ha a stored oldal nyer és nincs benne pont, a helyi route fájl ne törlődjön, és a memóriabeli shift ne veszítse el a route hivatkozást.

### D. Részletképernyő görgetésének javítása

- Az eseménylista kártyájának `.background(GlassBackground(...))` hátterét cserélni tömör felületre (`AppTheme.surface` + border), és a mezők `.glassSurface` háttérét is egyszerű tintázott/sötét felületre. A glass effektek maradjanak a kis statikus elemeken (pl. summary badge), de ne legyenek egymásba ágyazva a görgetett listában.
- Az események `LazyVStack`-ben épüljenek fel, ne sima `VStack`-ben, hogy a 35 sorból csak a láthatók környéke készüljön el.
- A sorok kapjanak előre kiszámolt, könnyű megjelenítő modellt (dátum-, koordináta-szöveg, cím, ikon, tint), és a `restaurantBinding` ne keressen soronként a `current.events`-ben.
- Az `eventAddresses` frissítései ne okozzanak felesleges újrarajzolást: érdemes batch-elni, vagy a címfeloldást a sorokhoz kötni, és csak a változott sort frissíteni.
- Ha a görgetés ezután sem folyamatos, Instruments (Time Profiler / SwiftUI) méréssel kell megnézni, hogy a MapKit térkép, a tab bar blur vagy a ScrollView layout maradt-e a szűk keresztmetszet. A Map `onChange(of: points)` nagy tömbös összehasonlítását is érdemes lehet könnyíteni (pl. pontszám + utolsó pont azonosító alapú változásdetektálás).

---

## 6. Érintett fájlok

| Fájl | Változás |
| --- | --- |
| `DeliveryStat/Shared/SharedStore.swift` | helyi fallback route-tár, `usesRouteFiles`, `routeFileURL`, `loadRoute`/`saveRoute`, migráció, esetleg explicit route-betöltési eredmény |
| `DeliveryStat/Services/AppState.swift` | pontok memóriabeli törlésének feltételhez kötése, esetleg route-betöltő API a részletnézethez |
| `DeliveryStat/Views/HistoryView.swift` | `ShiftDetailView` route-betöltés és állapotok, eseménylista lazy + könnyített háttér/modellek, címfeloldás optimalizálás |
| `DeliveryStat/Views/MapView.swift` | `ShiftRouteMap` betöltött pontokra reagálása, kezdőpont csak pontokkal, esetleg könnyebb változásdetektálás |
| `DeliveryStat/Services/SyncCoordinator.swift` | pull route-kezelés (távoli route mentése fájlba, metadata pontok nélkül), push route hidratálás ellenőrzése |
| `DeliveryStat/Shared/ShiftEngine.swift` | `SharedStateMerge` zárt shift ágának ellenőrzése, hogy ne törölje a route-ot |
| `DeliveryStat/Views/SettingsView.swift` | diagnosztika kiegészítése route-tár móddal |
| `DeliveryStatTests/SharedStoreTests.swift` | fallback route-tár, migráció, AppState strip, szinkron route tesztek |
| `preview/index.html` | csak ha a preview-ban is van párhuzamos viselkedés (a fallback App Group hiányt a preview nem modellezi, de a lazy/material változásokat érdemes szinkronban tartani) |

---

## 7. Tesztek és ellenőrzés

### Unit tesztek

- **Fallback route-tár:** App Group nélküli módban (a tesztben szükség lehet egy kapcsolóra, amivel a group container feloldása `nil`-ra kényszeríthető) a `SharedStore.save` route fájlba írja a pontokat, a metadata nem tartalmazza őket, és a `loadRoute` visszaadja a pontokat.
- **Migráció fallback módban:** UserDefaultsba írt, inline pontokat tartalmazó állapot betöltésekor a pontok a helyi route fájlba kerülnek, a metadata pontok nélkül íródik újra, és a `loadRoute` megtalálja őket.
- **AppState strip:** fallback route-tárral a mentés után a memóriabeli zárt shift pontjai kiürülnek, de a `loadRoute` visszaadja a pontokat; route-tár nélkül viszont nem szabad kiüríteni őket.
- **Szinkron pull:** a távoli, pontokat tartalmazó zárt shift nem teszi vissza a pontokat a `state.shifts`-be; ha a helyi route fájl hiányzik, a távoli pontokból létrejön a fájl.
- **Szinkron push:** fallback route-tárból is feltöltődik a route pontokkal.
- **Merge:** távoli, pontok nélküli zárt shift nem törli a helyi route fájlt és nem teszi tönkre a helyi route hivatkozást.

### Manuális ellenőrzés a készüléken

1. Friss build telepítése után a Beállítások → Diagnosztika mutassa a helyi fallback route-tárat (ha App Group továbbra sem elérhető).
2. A 3 meglévő zárt műszak közül legalább a December 22-i műszaknál: látszik a vonal és a kezdőpont pin, a kamera az útvonalra illeszkedik.
3. Újraindítás után is látszik az útvonal (nem csak az első megnyitáskor, a háttérmentés előtt).
4. A részletképernyő görgetése folyamatos, akadozás nélkül; a 35 eseményes lista aljáig is.
5. Új műszak lezárása után azonnal megnyitva, majd újraindítva is megmarad a route.
6. Szinkron után (pull/push) is megmarad a helyi útvonal, és nem kerül fel üres route a felhőbe.

### Build / CI

- A módosítás után `DeliveryStatTests` futtatása, majd a szokásos iOS CI és unsigned IPA build, telepítés a teszteszközre.

---

## 8. Nyitott kérdések / döntések a megvalósító számára

- A helyi fallback route-tár pontos helye (Application Support + alkönyvtár) és a régi UserDefaults adatok migrációs ideje: az app indulásakor, a `loadMetadataOnce`-ban, a meglévő inline migrációval egy helyen.
- Mi legyen a szabály, ha a helyi route fájl és a távoli `route` is létezik, de eltérnek (pontszám vs. `updatedAt`)? Legalább ne csökkenjen a pontszám automatikusan egy régebbi pull miatt; a legbiztonságosabb a nagyobb pontszám megtartása, vagy a helyi fájl megőrzése, ha a metadata nem változott.
- A diagnosztikában elég-e a route-tár módja, vagy kell műszakonkénti route pontszám is a gyors hibafelismeréshez.
- A részletképernyő glass elemei közül melyek maradhatnak (esztétikai döntés); a görgetett listában mindenképp kerülni kell az élő blur rétegek egymásba ágyazását.

---

## 9. Fontos figyelmeztetések

- A `SharedStore.loadMetadataResult()` App Group nélkül **nem** hívja a route fájlos utat, amíg a fallback route-tár nincs bevezetve; addig a részletnézet csak üres route-ot kaphat.
- A `stripPersistedRoutePointsFromMemory` jelenlegi működése önmagában adatvesztést okoz a **megjelenítésben**, nem feltétlenül a tárolt adatokban: a UserDefaults állapot még tartalmazhatja a pontokat. A migrációt erre alapozva kell megírni, de előtte ellenőrizni kell egy valós eszközön, hogy az adott build UserDefaults állapotában tényleg benne vannak-e a pontok.
- A szinkron pull és a helyi route fájl írása között ne legyen olyan sorrend, amely a helyi route-ot egy régebbi távoli route-tal írja felül; a metadata-mentés és a route-mentés továbbra is különüljön el.
