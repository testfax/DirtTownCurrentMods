MJ WP25 - walec okolkowany 25 t (Dirt Town)       wersja 0.10.2
===============================================================================
Format modow gry 2 (gra 0.2.0, build 5c25db8fe242). Model wlasny, dane z karty producenta walca tej klasy.
SPRAWDZONY: Dirt Town 0.2.0 z Mod Loaderem 3.0.0 (test 12.12.2026). Bez wibracji (format 2 jej nie ma).

ZMIANY 0.10.2
- os tylna (opony) jest pierwsza i na pierwszej bryle, beben druga: w 0.10.1 gra rysowala beben z tylu, a opony z przodu
- sprezyna przechylu znow na osi tylnej (teraz to pierwsza os, jak wymaga gra)

ZMIANY 0.10.1
- sprezyna przechylu na osi bebna (pierwsza os): w 0.10.0 byla na osi tylnej i gra odrzucila walce
  ("roll_spring ... is not on the first axle line")

ZMIANY 0.10.0
- format: do 0.9.0 wariant klasy "compactor" przez loader ([[catalog]]); od 0.10.0 opis w compactor_wp25.toml (2 bryly: tyl z kabina,
  przod z bebnem), rig w compactor_wp25_rig.toml; liczby z karty te same co w 0.9.0, siatka ta sama poza podzialem bebna i kolami (nizej)
- beben = DWA kola jezdne osi 0: w siatce czesc drum podzielona w plaszczyznie x = 0 na drum_r i drum_l (kazde 1.345 m szerokosci,
  obrot wokol osi bebna); opony tylne = os 0 (pierwsza). Wyglad bebna bez zmian (powierzchnia i polozenie sprawdzone skryptem)
- opony tylne: piasta i sruby po obu stronach kola (w 0.9.0 tylko po zewnetrznej; po poprawce DL50 0.4.5 gra 0.2.0 rysuje kola inaczej niz stara)
- przegub: skret +-36 st., przechyl +-12 st. ze sprezyna przechylu
- brak wzgledem 0.9.0: WIBRACJA (format 2 nie ma wibracji bebna: pack_s, level_s, drum_mm, frame_mm, rear_mm i inne pola [vibration] odpadaja; okolkowany
  nie ubija szybciej niz gladki - zostaje tylko masa, szerokosc bebna i compact_depth), animacja kabiny (dzwignie, kierownica, klucz, wyswietlacz),
  wycieraczki i kontrolka (siatka nie ma czesci wiper), zaczep holowniczy [tow], dzwiek, kierowca
- cena: mody gry stoja w stacji za darmo (cena 300000 z 0.9.0 nie obowiazuje)

NIEPEWNE (pola formatu 2 bez dowodu; w logu gry szukaj "unknown key" z nazwa pliku i wierszem)
- [wheels] to JEDNA figura dla bebna i opon: promien 0.901 m i szerokosc 1.345 m z bebna; opony tylne (0.9.0: r 0.79 m, szer. 0.775 m) dostaja ta sama
  figure, wiec ich siatka jest mniejsza niz fizyczne kolo (ok. 11 cm przerwy pod opona), a polaczenie osi tylnej lezy na tej samej wysokosci piasty co beben
  (y 0.1492 m). rim_radius = promien - 0.02 m (beben prawie bez ugiecia), tyre_freq/tyre_damping z dawnego zawieszenia 0.9.0
- kierunek skretu: os przegubu [0,-1,0] (dzieckiem jest przod); znak to hipoteza. Jesli A skreca w prawo, zamien na [0,1,0]
- masy bryl: przod 17225 kg = masa przednia z karty 17825 kg minus 2 x 300 kg kol bebna; tyl 6205 kg; srodki masy na osiach (hipoteza):
  sprawdz w logu "axle loads" (cel z karty: os przednia 17825 kg, tylna 6805 kg)
- dolne przelozenie 5.9048 (0.9.0 ma 4 przelozenia na 5 zakresow, format 2 chce po jednym na zakres), spodziewana predkosc w zakresach = ulamek 12 km/h
- sprezyna przechylu i siedzenie na sprezynie: wartosci z DA45 (0.9.0 ich nie ma); brak climb_boost i engine_drag_downshift (0.9.0 ich nie ma, domyslne gry)
- rig: [[pinned_ram]] skretu bez tulei, beczka na tylnej bryle, tloczysko na przedniej, frame 2 (bryla rear bez przesuniecia)
- brak chase_focus kamery, [[hitch]], [[driver]], [[key_fob]], [[tell_tale]]

INSTALACJA
- Dirt Town 0.2.0 (build 5c25db8fe242). Na starej grze 9b728dc85f75 uzyj 0.9.0.
- Z loaderem 3.0.0: usun stary folder mods\mj_wp25 (w katalogu gry i w %APPDATA%\Dirt Town\<konto>\mods\), rozpakuj zip do katalogu gry; loader skopiuje
  mods\mj_wp25\official\mj_wp25 do folderu modow gry. Maszyna "MJ WP25" w stacji.
- Bez loadera: skopiuj folder official\mj_wp25 do %APPDATA%\Dirt Town\<konto>\mods\.

CO SPRAWDZIC W GRZE I W LOGACH
- kolejnosc: spawn, jazda (czy beben toczy sie na obu polowkach), skret przegubem (A = w lewo), jazda po nierownosciach (przechyl),
  ubijanie gruntu bebnem (czy ubija szerokosc bebna, nie za wiele i nie za malo), czy tylne opony nie zapadaja sie ani nie wisza.
- mods\modloader.log i log gry: wiersze z "unknown key", "names no", "pinned_ram", "axle loads", ostrzezenia o walk surface (mesh_hash) i o czesciach rigu.

DANE (zrodlo: karta producenta, "szac." = szacunek)
| Parametr                  | Wartosc                     | W grze                          |
|---------------------------|-----------------------------|---------------------------------|
| Masa robocza              | 24630 kg                  | rear 6205 + front 17225 + 4 x 300 kg kol |
| Os przednia / tylna       | 17825 / 6805 kg            | bryly front / rear              |
| Beben                     | 1802 x 2690 mm                      | r 0.901 m, 2 kola po 1.345 m    |
| Silnik                    | 160 kW                    | power = 160000                 |
| Predkosc max              | 12 km/h                | top_speed 3.333 m/s, 5 zakresow |
| Uciag                     | 161000 N                 | rimpull 161000               |
| Skret przegubem           | 36 st.                 | +-36 st.                   |
| Przechyl przegubu         | 12 st.                  | +-12 st.                    |
