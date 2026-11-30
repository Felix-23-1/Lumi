# Themen für Lumi

Mockup zum Ausprobieren: `mockups/themes.html` (Themenwahl über der Insel, Seiten Heute, Aufgaben und Chat über die Seitenspalte, Kontrast-Tabelle unten aufklappbar).

## Worum es geht

Rückmeldung: alles zu dunkel, die Gruppen-Überschriften (Überfällig, Heute, Später, Ohne Datum) gehen unter, es darf farbiger und freundlicher sein.

Die Themen ändern **nur Farben, Flächen und die Überschriften**. Aufbau, Abstände, Schrift (Systemschrift, nur 400 und 600) und alle Funktionen bleiben gleich.

## Neue Überschrift: der getönte Balken

- Gruppen-Überschriften sind ein Balken über die ganze Breite, Ecken mit Radius 8, Höhe 28, Großbuchstaben 11 pt in 600, dahinter die Anzahl und der Pfeil zum Zuklappen.
- Jede Gruppe hat eine Farbe mit Bedeutung, in jedem Thema passend abgestimmt:
  - **Überfällig**: sanftes Rosé bis Koralle
  - **Heute**: die Akzentfarbe des Themas
  - **Später**: Flieder bis Blau
  - **Ohne Datum**: neutrales Sand
- In **Heute** bekommen die Zeitabschnitte dieselben Balken: „Überfällig“, „Vorbei“ (Sand), „Jetzt“ (Heute-Farbe), „Später“ (Flieder/Blau). So lassen sich beide Stellen vergleichen.
- Farbe ist nie das einzige Zeichen: Der Balken trägt immer den Text, Status bleibt Punkt plus Text („überfällig seit Fr.“).

## Tokens (gleiche Namen in jedem Thema)

Reihe 1 (ruhig):

| CSS | SwiftUI | Ruhig dunkel | Morgentau | Pfirsich | Lavendel | Pastell Nacht | Bonbon | Salbei |
|---|---|---|---|---|---|---|---|---|
| --isl | island | #050506 | #F3FAF8 | #FFEFE4 | #F7F4FC | #1E1A2E | #FFF7FB | #EFF2E4 |
| --s1 | surface1 | #101114 | #FFFFFF | #FFF8F3 | #FFFFFF | #26213A | #FFFFFF | #FAFBF3 |
| --s2 | surface2 | #17181C | #E4F2EE | #FFDCC8 | #ECE6F7 | #2E2845 | #FBE8F1 | #DFE8CF |
| --s3 | surface3 | #202228 | #D2E8E3 | #FCC9AE | #DDD3F0 | #3A3354 | #F3D7E6 | #CEDCB9 |
| --text | text | #F4F1EA | #15302B | #3A2219 | #251D3A | #F3EEFA | #2E1F2A | #1F2A1B |
| --t2 | t2 | #B4B8C0 | #3C5853 | #5E3A2A | #4C4266 | #CFC6E2 | #5B4354 | #42503A |
| --t3 | t3 | #8E939C | #52706A | #7A4632 | #645A80 | #ACA2C6 | #7A5D71 | #56644B |
| --hair | hairline | Weiß 8 % | Schwarz 8 % | Schwarz 8 % | Schwarz 8 % | Weiß 9 % | Schwarz 8 % | Schwarz 8 % |
| --accent | accent | #7EA6E8 | #23727A | #B0452A | #6548AE | #BBA9FF | #B53A76 | #3F6A3F |
| --on-accent | onAccent | #0B0C0E | #FFFFFF | #FFFFFF | #FFFFFF | #1E1A2E | #FFFFFF | #FFFFFF |
| --warn | warn | #D9958B | #B0443A | #A12F2A | #A93F55 | #FFADA3 | #B0352E | #94432C |
| --g-over | groupOverdue | #2C1B1A | #FCE0DB | #FFC9C2 | #F9DCE3 | #4A2B3E | #FFD6D1 | #F5D3C4 |
| --g-over-t | groupOverdueText | #EFAEA4 | #8A2C22 | #8A2420 | #8E2D47 | #FFC6CC | #962B23 | #7F3420 |
| --g-today | groupToday | #16223A | #CFEDE7 | #FFCBA4 | #E2D8F7 | #3A3366 | #FFD6EA | #CBE2BD |
| --g-today-t | groupTodayText | #A8C6F4 | #165A60 | #83360F | #4E3697 | #D6CCFF | #932A62 | #2F5530 |
| --g-later | groupLater | #221C33 | #DBE5FA | #E0D0F7 | #D7E3F8 | #233A57 | #D6E7FF | #D5DDF0 |
| --g-later-t | groupLaterText | #C3B2F0 | #2F4C8C | #523889 | #2C4F91 | #B2D7FF | #2B5193 | #3A4A7B |
| --g-none | groupNone | #1F1D19 | #F0E9DA | #F5E3C2 | #F1EADB | #3B3433 | #FFF0C7 | #F0E2C0 |
| --g-none-t | groupNoneText | #D4C8AD | #64512C | #65491F | #625336 | #EAD9C0 | #6A5015 | #5F4D24 |
| --glow | listeningGlow | #7EA6E8 | #6FCFC1 | #FF9E6E | #B59EF0 | #C7B4FF | #F59AC6 | #9FC98F |

Reihe 2 (bunter):

| CSS | SwiftUI | Himbeer-Sorbet | Sommerwiese | Meerjungfrau | Erdbeer-Milch | Mango |
|---|---|---|---|---|---|---|
| --isl | island | #FFF0F4 | #FFFBE8 | #EEFAFA | #FFF3F4 | #FFF5E6 |
| --s1 | surface1 | #FFF9FB | #FFFEF6 | #F8FEFE | #FFFBFB | #FFFCF6 |
| --s2 | surface2 | #FFDDE7 | #FFF1BF | #D3F2F2 | #FFE0E4 | #FFE6C2 |
| --s3 | surface3 | #FCC8D8 | #FBE49A | #B9E8E8 | #FDCCD3 | #FDD69E |
| --text | text | #3A1426 | #2C2610 | #10302F | #3A1A20 | #33240F |
| --t2 | t2 | #62304A | #554A20 | #2F5452 | #613540 | #5A4120 |
| --t3 | t3 | #7C4361 | #6B5E28 | #3F6A68 | #7C4752 | #75542A |
| --hair | hairline | Schwarz 8 % | Schwarz 8 % | Schwarz 8 % | Schwarz 8 % | Schwarz 8 % |
| --accent | accent | #B02A5E | #2C6AA8 | #137A80 | #BC3550 | #B4531A |
| --on-accent | onAccent | #FFFFFF | #FFFFFF | #FFFFFF | #FFFFFF | #FFFFFF |
| --warn | warn | #A8302A | #B03A2A | #A8344F | #A3302A | #A3302A |
| --g-over | groupOverdue | #FFC7D6 | #FFD0C4 | #FFD1E3 | #FFD2C2 | #FFCDB8 |
| --g-over-t | groupOverdueText | #8E1F45 | #8E2E1E | #912A5C | #8C2E1C | #8C2F14 |
| --g-today | groupToday | #C9F0DE | #CDE6FF | #BFF0EA | #FFCAD6 | #FFDA8F |
| --g-today-t | groupTodayText | #1F6046 | #1F5089 | #0F5E5A | #932A48 | #744A06 |
| --g-later | groupLater | #D8D4FA | #E4D6FA | #D3E4FF | #D2E6FF | #D3EDC6 |
| --g-later-t | groupLaterText | #463C96 | #55389A | #2D4F94 | #2B5290 | #2E5A26 |
| --g-none | groupNone | #FFF0B3 | #FFEC9C | #E9DDF7 | #FBEDD2 | #F2E6D2 |
| --g-none-t | groupNoneText | #68520F | #5E4C0A | #56407F | #66512A | #65512E |
| --glow | listeningGlow | #FF8FB5 | #8CC8FF | #7FE3DC | #FF9FB4 | #FFB65C |

Seitenspalte, aktiver Tab (Fläche s2 plus Akzent-Strich), Knöpfe, Fokusring (Akzent, 2 px) und das Zuhören-Leuchten (glow) folgen automatisch diesen Tokens. `--desk` im Mockup ist nur der Schreibtisch dahinter, kein App-Token.

## Die Themen

1. **Ruhig dunkel** – das heutige Design als Vergleich: fast schwarz, ein gedämpftes Blau. Neu sind nur die dunkel getönten Balken.
2. **Morgentau** – hell und frisch: Minze-Weiß als Grund, Petrol als Akzent, Himmelblau für „Später“.
3. **Pfirsich** – warm und hell, jetzt satter: kräftigere Pfirsich-Flächen, Koralle als Akzent, Aprikose für „Heute“.
4. **Lavendel** – sanftes Flieder auf fast Weiß, Violett als Akzent, sehr ruhig.
5. **Pastell Nacht** – für den Abend: tiefe Pflaume statt Schwarz, Flieder als Akzent, pastellige Balken auf dunklem Grund.
6. **Bonbon** – verspielt: Rosé-Weiß, Himbeere als Akzent, jede Gruppe ein eigenes kräftigeres Pastell (Koralle, Rosa, Babyblau, Vanille).
7. **Salbei** – natürlich, jetzt satter: grünlicher Creme-Grund, tieferes Salbeigrün als Akzent.

### Reihe 2: bunter

Deutlich farbiger als Pfirsich und Salbei: getönter Grund, kräftige Pastell-Flächen, und die Gruppenbalken tragen die Leitfarben des Themas (statt Heute = Akzent).

8. **Himbeer-Sorbet** – Himbeere als Akzent; Balken Himbeere (Überfällig), Minze (Heute), Flieder (Später), Butter-Gelb (Ohne Datum).
9. **Sommerwiese** – hell und fröhlich auf Zitronen-Grund; Himmelblau als Akzent; Balken Koralle, Himmelblau, Flieder, Zitrone.
10. **Meerjungfrau** – schimmerndes Aqua als Grund, Türkis als Akzent; Balken Rosa, Türkis, Aquablau, Perlmutt-Flieder.
11. **Erdbeer-Milch** – Erdbeer-Rosa als Akzent auf Sahne-Rosa; Balken Koralle, Erdbeere, Babyblau, Sahne.
12. **Mango** – Mango-Creme als Grund, Aprikose als Akzent; Balken Aprikose, Mango, zartes Grün, Sand.

## Kontrast (WCAG, gerechnet aus den Tokens)

Ziel: 4,5 : 1 für Text, 3 : 1 für große Schrift, Ringe und Symbole. Alle Themen erfüllen alle geprüften Paare.

| Thema | Text | t3 (Meta) | t3 auf s2 | Akzent-Link | Knopf | Balken (Überf./Heute/Später/Ohne) |
|---|---|---|---|---|---|---|
| Ruhig dunkel | 18,1 | 6,6 | 5,7 | 8,3 | 7,9 | 8,8 / 9,1 / 8,5 / 10,1 |
| Morgentau | 13,3 | 5,1 | 4,7 | 5,3 | 5,6 | 6,8 / 6,3 / 6,6 / 6,3 |
| Pfirsich | 13,2 | 6,8 | 5,9 | 5,0 | 5,6 | 6,1 / 5,7 / 6,4 / 6,6 |
| Lavendel | 14,7 | 5,8 | 5,2 | 6,2 | 6,8 | 6,3 / 6,7 / 6,2 / 6,2 |
| Pastell Nacht | 14,8 | 7,0 | 5,8 | 8,2 | 8,2 | 8,3 / 7,6 / 7,7 / 8,8 |
| Bonbon | 14,8 | 5,5 | 4,9 | 5,2 | 5,5 | 5,9 / 5,8 / 6,2 / 6,7 |
| Salbei | 13,2 | 5,6 | 5,0 | 5,5 | 6,3 | 6,2 / 6,2 / 6,3 / 6,4 |
| Himbeer-Sorbet | 14,5 | 6,7 | 5,9 | 5,7 | 6,3 | 5,9 / 6,0 / 6,3 / 6,6 |
| Sommerwiese | 14,5 | 6,2 | 5,7 | 5,4 | 5,6 | 5,9 / 6,4 / 6,3 / 7,1 |
| Meerjungfrau | 13,3 | 5,7 | 5,1 | 4,8 | 5,1 | 5,8 / 6,1 / 6,1 / 6,6 |
| Erdbeer-Milch | 14,4 | 6,7 | 5,9 | 5,1 | 5,6 | 6,0 / 5,5 / 6,1 / 6,5 |
| Mango | 13,9 | 6,4 | 5,7 | 4,6 | 5,0 | 5,8 / 5,8 / 6,4 / 6,1 |

Hinweise:
- In den hellen Themen sind die Akzente bewusst etwas kräftiger als reines Pastell (z. B. Petrol statt Minze), damit Links und Knöpfe lesbar bleiben. Das Pastell steckt in Flächen, Balken und dem Leuchten.
- Knapp an der Grenze: t3 auf s2 in Morgentau (4,7), Akzent-Link in Mango (4,6) und Meerjungfrau (4,8). Diese Werte beim Bauen nicht heller machen.
- Das Leuchten (glow) ist Dekoration, kein Textträger; der Zustand „hört zu“ steht zusätzlich als Text und am gefüllten Mikrofon-Knopf.
- Bewegung: bei „Bewegung reduzieren“ entfallen Puls und Übergänge.

## Empfehlung: zuerst ausliefern

1. **Ruhig dunkel** (bleibt Standard, jetzt mit getönten Balken)
2. **Pfirsich** (gefällt, warm und hell)
3. **Salbei** (gefällt, natürlich)
4. **Himbeer-Sorbet** oder **Sommerwiese** als erstes richtig buntes Thema
5. **Pastell Nacht** für abends

Danach die übrigen bunten (Meerjungfrau, Erdbeer-Milch, Mango), dann Lavendel, Morgentau und Bonbon.
