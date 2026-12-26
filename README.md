# MacStatus

Könnyű menüsor-alkalmazás macOS-re, amely folyamatosan mutatja a gép állapotát.

- **CPU:** terheltség, hőmérséklet
- **GPU:** terheltség, hőmérséklet
- **Memória:** használat, memórianyomás, swap
- **Hálózat:** le- és feltöltési sebesség (bájtban vagy bitben), összes forgalom
- **Háttértár:** telítettség vagy szabad hely, olvasás/írás
- **Akkumulátor:** töltöttség, hátralévő idő, teljesítmény, ciklusszám, állapot

Dock-ikon nélkül, a háttérben fut, és bejelentkezéskor magától elindul. A menüsorra kattintva minden adat részletesen látszik.

## Rendszerkövetelmény

Apple Silicon Mac, macOS 14 vagy újabb. M2 MacBook Airen, macOS 27-en tesztelve; más chipeken a hőmérséklet-szenzorok eltérhetnek.

## Telepítés

1. Töltsd le a `MacStatus-….zip` fájlt a [Releases](../../releases) oldalról, és csomagold ki.
2. Húzd a `MacStatus.app`-ot az Alkalmazások (`/Applications`) mappába, és onnan indítsd el.
3. Az app nincs az Apple által hitelesítve, ezért böngészőből letöltve a macOS elsőre letiltja. Ilyenkor: **Rendszerbeállítások › Adatvédelem és biztonság › Megnyitás mindenképp**.

## Beállítások

Menüsor › **Beállítások…** (⌘,), vagy indítsd el újra az appot.

- nyelv: magyar, angol, német, francia, spanyol; alapból a rendszer nyelvét követi
- mely adatok látszanak, milyen sorrendben (húzással) és milyen felirattal
- kétsoros vagy egysoros elrendezés, a felirat erőssége, árnyék vagy körvonal
- frissítési idő (1–10 mp), figyelmeztetési határok, °C/°F

## Fordítás forrásból

Szükséges: Xcode vagy Command Line Tools (Swift 5.10+).

```bash
./build.sh            # build/MacStatus.app
./build.sh install    # az /Applications mappába másolja és elindítja
./build.sh release    # build/MacStatus-<verzió>.zip
```

A build minden alkalommal lefuttatja az önellenőrzést, és hiba esetén leáll.

## Diagnosztika

```bash
/Applications/MacStatus.app/Contents/MacOS/MacStatus --selftest   # számítások és élő mérések ellenőrzése
/Applications/MacStatus.app/Contents/MacOS/MacStatus --dump       # három részletes mérés
/Applications/MacStatus.app/Contents/MacOS/MacStatus --bench      # az egyes mérések költsége
```

## Felépítés

| Fájl | Szerep |
|---|---|
| `Sources/CSensors/` | hőmérséklet-szenzorok (SMC, HID) és hálózati számlálók olvasása, C |
| `Collectors.swift` | CPU, GPU, memória, hálózat, lemez, akkumulátor mérése |
| `RateTracker.swift` | sebesség számítása a számlálókból, tüskék nélkül |
| `SystemMonitor.swift` | háttérszálas időzítő; csak azt méri, ami látszik |
| `BarRenderer.swift` | a menüsor képe, elemenkénti gyorsítótárral |
| `StatusBarController.swift` | menüsorelem és lenyíló menü |
| `Strings.swift` | minden szöveg öt nyelven, nyelvválasztás |
| `SettingsView.swift` | beállítások ablak (SwiftUI) |

## Eltávolítás

Kapcsold ki az „Indítás bejelentkezéskor” beállítást, lépj ki, majd töröld a `MacStatus.app`-ot.

## Licenc

[MIT](LICENSE) – szabadon használható, módosítható és terjeszthető.
