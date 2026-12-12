MJ WP12 - walec okolkowany 12 t (Dirt Town)            wersja 0.8.0
Wariant fabrycznego walca jednobebnowego (klasa compactor). Dane: karta producenta walca okolkowanego klasy 12 t (2023).

ZMIANY 0.8.0
- WP12, WP20, WP25: w 0.7.4 beben z prostymi klockami; w 0.8.0 klocki okolkow zwezone, ze sfazowanym wierzcholkiem (te same srodki, ta sama wysokosc czubkow)
- w 0.7.4 plaskie czola bebna; w 0.8.0 czola z wglebieniem, pierscieniem srub i sfazowana obrzeza (promien toczenia bez zmian)
- WG20: w 0.7.4 gladki beben bez spoin; w 0.8.0 plytkie rowki spoin i sfazowane krawedzie czol (promien bez zmian)
- w 0.7.4 piasta bebna golo; w 0.8.0 pokrywa silnika wibracji z szescioma srubami na obu koncach osi
- w 0.7.4 zgarniacze i wsporniki z ostrymi krawedziami; w 0.8.0 sfazowane plyty i wsporniki, sruby na wspornikach
- w 0.7.4 przednia belka bez srub; w 0.8.0 rzad srub i dwa gumowe odboje z przodu
- w 0.7.4 okno w plycie widelca bez ramki; w 0.8.0 ramka w kolorze plyty z czterema srubami (ten sam lakier)

ZMIANY 0.7.4
- README: gra w buildzie 9b728dc85f75 to wersja publiczna (nie galaz staging). Siatki i dane bez zmian.

ZMIANY 0.7.3
- cena w sklepie 160 000: cena z tabeli ekonomii MJ (jedna cena w sklepie i w modzie MJ Ekonomia).

ZMIANY 0.7.2
- krotsza nazwa wiersza sklepu: compactor_wp12 -> mj_wp12, compactor_wp20 -> mj_wp20, compactor_wp25 -> mj_wp25, compactor_wg20 -> mj_wg20. Gra trzyma nazwe maszyny w 15 znakach, a kolejny egzemplarz
  dostaje dopisek _2, _3 ...; ze stara nazwa drugi egzemplarz (albo nawet pierwszy przy 17 znakach) sie nie spawnowal
  (loader 2.3.0: "no name left for another one (the game takes 15 letters)").
- maszyny tego modu kupione / zespawnowane przed aktualizacja moga zniknac z zapisu - zespawnuj je od nowa.

ZMIANY 0.7.1
- walce okolkowane ubijaja szybciej niz gladki: compact_depth wrocil do 0.6 (jak fabryczny i wszystkie maszyny gry).
  W 0.3-0.7 bylo 1.0 / 1.4 / 2.0 i w tescie gladki WG20 walcowal lepiej niz okolkowane, nawet ziemie.
  pack_s bez zmian (WP12 0.06 / WP20 0.035 / WP25 0.02, gladki 0.2).

ZMIANY 0.7
- ciezsze walce poszerzone wedlug masy, wzorcem jest WP12 (12,4 t, prowadzi sie stabilnie): szerokosc x (masa / 12 360 kg)^(1/3)
  = x1.000. Beben 2140 -> 2140 mm, rozstaw kol 1.90 m, szersze opony i rama.
  Wysokosc i dlugosc bez zmian (jak na karcie). To ustepstwo dla fizyki gry - prawdziwe walce 20-25 t maja beben ok. 2,14-2,22 m.

ZMIANY 0.6
- stabilnosc: walce wywracaly sie w koleinach przy wlaczonej wibracji. Rozstaw kol tylnych 1,67 -> 1.90 m
  (kola odsuniete na zewnatrz), wahanie przegubu 10 -> 12 st. (karta), drgania bebna jak w fabrycznym (12 mm).

ZMIANY 0.5
- walce okolkowane wyrownuja koleiny i grzbiety (level_s: WP12 0.30, WP20 0.20, WP25 0.15; w 0.2-0.4 bylo 10 = prawie bez
  wyrownywania). WG20: level_s 0.20 (fabryczny 0.3). Ciezszy walec wyrownuje szybciej.

ZMIANY 0.4
- nowy MJ WP25 (25 t, najciezsza klasa walcow jednobebnowych): ubija najmocniej (pack_s 0.02, compact_depth 2.0).

ZMIANY 0.3
- WP20 ubija mocniej niz WP12 (pack_s 0.035 vs 0.06, compact_depth 1.4 vs 1.0); w 0.2 oba mialy te same wartosci.

ZMIANY 0.2
- opony tylne okragle (w 0.1 w wersjach 20 t byly rozciagniete razem z dlugoscia modelu)
- krotszy i podciety nos ramy przedniej (12 cm przed bebnem zamiast 48 cm), nizsza skrzynia kolizji (front_half)
- okolkowane: mocniejsze ubijanie, brak wygladzania (level_s 10)

WYMAGANIA
- Dirt Town Mod Loader 2.0 (veilednet), gra w buildzie 9b728dc85f75 (wersja publiczna) (maszyny z modow).

INSTALACJA
- Rozpakuj zip do folderu gry (Dirt Town\mods\mj_wp12\...). W sklepie: "MJ WP12", spawner F10.

DANE (karta producenta -> gra)
- masa robocza 12360 kg (os przednia 6935 / tylna 5425 kg)
- beben 1684 x 2140 mm, okolkowany
- silnik 85 kW, predkosc 0-12 km/h
- amplituda 1.9 / 0.8 mm, sila odsrodkowa 246 / 136 kN, 30 / 36 Hz (gra: tylko wyglad drgan)
- szerokosc modelu x1.000 wzgledem WP12 (v0.7, stabilnosc; karta: beben 2140 mm)
- dlugosc modelu x1.000 wzgledem fabrycznego (karta: 5960 mm, rozstaw osi 3149 mm)

ZNANE OGRANICZENIA
- Kolki (140 szt., 100 mm) sa TYLKO wizualne. Gra liczy beben jako gladki walec o promieniu do czubkow kolkow.
- Efekt walca okolkowanego przyblizony: szybsze ubijanie (pack_s 0.06, compact_depth 0.6)
  i wyrownywanie kolein (level_s 0.3).
  Po nim teren zostaje ubity, ale nierowny - wyrownuje go dopiero walec gladki (fabryczny albo MJ WG20).
- Rama, kabina i kola z fabrycznego walca (przedluzone / podniesione nad bebnem), nowy beben i zgarniacz.
- Sila uciagu i moment skretu skalowane masa wzgledem fabrycznego (80 kN / 11 625 kg) - nie z karty.

CO SPRAWDZIC W LOGACH
- modloader.log: "compactor_wp12" zaladowany, brak bledow siatki (czesci jak w fabrycznym compactor.mesh).
- run.*.log: brak "fatal"/"cannot be spawned"; czy beben stoi na ziemi i czy kola nie wisza.
