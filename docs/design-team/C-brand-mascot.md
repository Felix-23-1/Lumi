# C – Marke, Maskottchen, Tonalität: „Lumi, die Perle am Rand“

Rolle: Senior Brand-/Character-Designer. Stand: 28.11.2026. Nur Recherche und Konzept, kein Code geändert.

---

## 1. Ist-Stand (aus Code, README, Anleitung, Screenshots)

### Was schon stark ist
- **Eigenständige Figur.** Die „Glasperle“ (Kugel 62×58, kein Körper, keine Arme) ist ungewöhnlich im Feld: Die Notch-Konkurrenz sind Pixel-Tiere (Notch Pet, Mac Pet, Notchi). Eine ruhige Lichtkugel hebt sich ab und passt zum dunklen Notch-Schwarz.
- **Durchdachtes Farbsystem.** `MascotSkin` hält Helligkeit (OKLCH L 0,74, Chroma 0,12) konstant, nur der Farbton wechselt. Das ergibt eine harmonische Familie: idle Blau 255°, thinking Violett 300°, alert Bernstein 75°, happy Grün 150°, love Rosa 355°, error Korall 25°, sleepy fast grau (C 0,035).
- **Echte Mikro-Persönlichkeit.** 7 Stimmungen (`idle, thinking, alert, happy, love, error, sleepy`), Einlagen (springen, lachen, fallen, drehen, niesen, winken, spähen, wackeln, nicken), Tageszeit (schläft 0–6 Uhr, gähnt 6–9, Schlafmütze ab 21), Feiertagsmützen, Kopfhörer, Briefumschlag/Laptop, Glühbirne bei Antwort, Konfetti/Feuerwerk, Streicheln, Schwindel beim Schütteln, Gummi-Ziehen, Blick folgt der Maus. Reduce Motion wird respektiert.
- **Rücksicht im Verhalten.** Anleitung: „Im Fokus, im Termin und beim Mitschreiben bleibt Lumi still.“ Das ist genau die Lektion aus Clippy (siehe Quellen).
- **Tonfall der Texte ist überwiegend gut:** kurz, du-Form, konkret („Heute: 2 Aufgaben offen, 1 überfällig.“, „Erledigt – ich erinnere dich morgen um 08:00.“, „Genieß den Tag!“).

### Was schwach ist
1. **Icon und Figur passen nicht zusammen.** `AppIconArt` zeigt ein dunkles Squircle mit zwei weißen Augen-Pillen und Lächeln; die Marke im Produkt ist aber eine leuchtende, farbwechselnde Perle. Das Icon gehört optisch zu „irgendeinem Roboter-Smiley“, nicht zu Lumi. Es nutzt auch nichts von der eigenen Farbwelt. Das Menüleisten-Icon (Squircle mit Ausstanzung) hat dasselbe Problem.
2. **Die Figur fehlt in der Doku.** In keinem der 10 Screenshots (`docs/images/*.png`) ist Lumi sichtbar; die Insel-Ansichten zeigen nur UI. README und Anleitung erklären die Figur mit keinem Wort. Wiedererkennbarkeit nach außen: gleich null.
3. **Stimmungen sind „Ereignis-Reaktionen“, kein Beziehungsmodell.** Es gibt keine Zustände für Fokus (läuft, ruhig), Zuhören (Mitschrift, Sprache), Tagesausklang. Farbe codiert Stimmung, aber nicht „wie dringend“. Rosa (`love`) und Rot (`error`) haben fast dieselbe Helligkeit, daher ist „Fehler“ schwer vom Streicheln zu unterscheiden, wenn die Perle klein ist (Notch, 18–24 pt).
4. **Tonfall ist uneinheitlich.** Persönliche Nähe („Feierabend! Alles erledigt.“, „Genieß den Tag!“) steht neben Entwicklerprosa („Kein API-Schlüssel gesetzt.“, „Keine Antwort von Lumi (Zeitüberschreitung oder Verbindungsabbruch)“, „Kein Zugriff auf Kontakte – Systemeinstellungen → Datenschutz → Kontakte.“). Fehler nennen die Ursache, aber nicht den nächsten Schritt und nie in Lumis Stimme. Leerzustände sind meist nackte Negationen („Keine Aufgaben“, „Keine Dauer“).
5. **Rest-Altlast im Namen.** Daten liegen unter `de.felix.taby`, Code heißt `Taby*`. Für die Marke irrelevant, aber ein Hinweis, dass „Lumi“ als Name noch nicht überall angekommen ist.
6. **„Feierabend!“ mit Ausrufezeichen** wirkt eher wie ein Zuruf als wie ein Ausklang. Im Screenshot „Tagesstart“ ist der Ton dagegen gut (Frage statt Befehl, „Heute nicht“ als gleichwertige Option).

---

## 2. Recherche (Stand Ende 2026)

Methode: WebSearch (Standard) plus gezieltes Abrufen. **Nicht erreichbar:** Reddit (Abruf vom Tool blockiert), Pinterest (liefert nur den Titel, JavaScript-Seite), Behance (nicht abgefragt), Dribbble nur als Tag-/Farbseiten in Suchtreffern, keine eigenen Shots geprüft. Der Creative-Bloq-Artikel kam nur als Anriss an. Mehrere Treffer sind Freelancer-Selbstvermarktung; das ist unten vermerkt.

| # | Quelle | Erkenntnis für Lumi |
|---|---|---|
| 1 | Rive, [Duolingos Lily](https://rive.app/blog/duolingo-s-ai-powered-video-call-brings-lily-to-life) | Ausdruck per Zustandsautomat statt vorgefertigter Clips. Kopf und Körper getrennt animieren, Denkpausen als gespielte „Nachdenk“-Phase statt Ladezeit zeigen. Zu weit aufgerissene Augen machten Lily „off-brand“: Ausdrucksstärke an die Persönlichkeit anpassen. Passt zu Lumis `MascotScene` (reine Funktion aus Zeit und Zustand). |
| 2 | [DEV: Rive State Machine & Runtime-Architektur](https://dev.to/uianimation/engineering-interactive-mascots-with-rives-state-machine-and-runtime-architecture-4e2h) (Praktikerblog, Eigenwerbung) | App setzt nur Zustand, die Animationslogik liegt im Maskottchen. Typische Zustände: idle, listening, thinking, confused. Bestätigt die Trennung Store → Mood → Szene, die Lumi schon hat. Kein Wechsel auf Rive nötig: SwiftUI-Canvas reicht. |
| 3 | [Finch – Deconstructor of Fun](https://www.deconstructoroffun.com/blog/x0hd2ssr80y5n7gv0w967pg7hwd7tl) und [Pratt-Kritik](https://ixd.prattsi.org/2025/09/design-critique-finch-ios-app-2/) | Bindung entsteht, weil das Tier **sichtbar und dauerhaft** da ist (Widget) und Aufgaben zu „dem Tier zuliebe“ werden. Kritik: überladenes Onboarding, Bezahlschranke, Kinder übernutzen. Lumi hat den Vorteil der Dauerpräsenz in der Notch, braucht aber **keine** Belohnungsökonomie. |
| 4 | [AP/Euronews: Mico vs. Clippy](https://www.euronews.com/2025/10/26/microsoft-hopes-mico-succeeds-where-clippy-failed-as-tech-companies-warily-add-personality) und [The Register](https://www.theregister.com/2025/10/24/microsoft_clippy_copilot_update/) | Clippys Makel: Unterbrechen und Kontextblindheit. Mico: abschaltbar, optional. Lehre: Persönlichkeit ja, aber **nie unaufgefordert Aufmerksamkeit fordern**. Lumis „still im Fokus“ ist richtig und gehört als Markenversprechen sichtbar gemacht. |
| 5 | [ServiceNow Knowledge 2026: „Your AI needs a vibe check“](https://www.servicenow.com/community/user-experience-sig/knowledge-2026-session-recap-your-ai-needs-a-vibe-check/m-p/3527790) | Fester Kern, flexible Tonlage. Eine einzige „locker und lustig“-Einstellung wird cringe; Wärme ohne Leitplanken erhöht Fehler und senkt Vertrauen. Direkt übernommen: Lumi hat eine feste Stimme (Haltung) und vier Tonlagen je Situation. |
| 6 | [Atlassian Rovo Voice and Tone](https://atlassian.design/rovo-ui/voice-and-tone) | Stimme muss „Urteilsvermögen zeigen, Vertrauen aufbauen, nach vorn helfen“. Zeigt, wie KI-Texte Haltung statt Witz tragen. |
| 7 | [Duolingo: „AI-first“-Gegenwind](https://uxdesign.cc/ai-first-did-duolingo-make-a-fatal-mistake-ed610df666d5) und [Fortune: Duo „stirbt“](https://dc.fortune.com/2025/02/12/duolingo-kills-duo-owl-mascot/) | Ein sehr lauter, frecher Maskottchen-Ton ist ein Hebel – und ein Klumpenrisiko, wenn Marke und Verhalten auseinanderlaufen. Lumi (lokal, privat, Daten auf dem Mac) soll leise Glaubwürdigkeit statt Lautstärke aufbauen. |
| 8 | [CTV: Warum Tamagotchi 2026 noch relevant ist](https://www.ctvnews.ca/lifestyle/article/why-is-a-1990s-virtual-pet-toy-still-relevant-in-2026/) und [Domus](https://www.domusweb.it/en/news/2026/01/22/tamagotchi-story-design-90s.html) | Bindung kam aus **Verhalten und Routine**, nicht aus Grafik; dazu Verpflichtung und Verlust. Spätere Modelle bauten einen „Babysitter“ ein, weil Dauerpflicht belastet. Lumi nimmt das Routinegefühl (Tagesstart, Feierabend), streicht Schuld und Strafe komplett: Lumi „verhungert“ nie. |
| 9 | [Rogue Amoeba: Free the icons](https://weblog.rogueamoeba.com/2026/06/26/free-the-icons/) und [TidBITS: macOS 27 schärft Tahoes unscharfe Icons](https://tidbits.com/2026/06/22/macos-27-golden-gate-sharpens-tahoes-blurry-icons/) | Tahoe erzwingt das Squircle und Liquid-Glass-Ebenen; Kritik an unscharfen, detailarmen Icons; in der macOS-27-Beta (Juni 2026) mehr Schärfe, weniger Glaseffekt. Clear/Tinted-Stile werden kaum genutzt, **Farbe unterscheidet Icons**. Konsequenz: Icon mit einer klaren Silhouette und einer kräftigen Farbe, in Ebenen (Icon Composer) gebaut, nicht von Effekten abhängig. |
| 10 | [BUCK Prognosen 2026](https://pencilsdown.buck.co/p/looking-ahead-bucks-2026-predictions) | Marken rücken Figuren ins Zentrum; im KI-Zeitalter „geben Charaktere der Technik Persönlichkeit“. Stützt die Entscheidung, Lumi als Marke vor die Funktionsliste zu stellen. |
| 11 | [Creative Bloq: Illustrationstrends 2026](https://www.creativebloq.com/art/illustration/messy-meaningful-and-made-by-humans-the-biggest-illustration-trends-for-2026) (nur Anriss gelesen) und [Textur, Wärme](https://www.creativebloq.com/design/graphic-design/texture-warmth-and-tactile-rebellion-the-big-graphic-design-trends-for-2026) | Gegenbewegung zum glatten KI-Look: Wärme, Unvollkommenheit, „nicht so ernst nehmen“. Für Lumi: Perle ja, aber mit kleinen Unschärfen (leicht schiefes Lächeln, ungleiche Augen beim Blinzeln), keine Hochglanz-Chromkugel. |
| 12 | [SAP Fiori: Empty States](https://www.sap.com/design-system/fiori-design-web/v1-148/foundations/best-practices/global-patterns/designing-for-empty-states) und [Salesforce Lightning](https://v1.lightningdesignsystem.com/guidelines/empty-state) | Leerzustand = Aussage + nächster Schritt; Illustration nur, wenn sie etwas erklärt; keine Illustrationen in winzigen UI-Elementen. Für Lumi: Perle nur im großen Leerzustand, in Listen nur Text. |
| 13 | [Notch Pet (App Store)](https://apps.apple.com/us/app/notch-pet/id6455990267?mt=12), [Notchi](https://korben.info/en/notchi-pixel-art-mascot-macbook-notch-claude-code.html), [Boring Notch](https://korben.info/en/boring-notch-macbook-notch-finally-useful.html) | Wettbewerb in der Notch: Pixel-Tiere und Utility-Hubs. Nische „ruhiger, lichtartiger Begleiter mit echtem Nutzen“ ist frei. |

Zusammengefasst die drei Thesen, die das Konzept tragen: (a) **Dauerpräsenz ohne Dauerforderung** (Finch, Clippy/Mico, Tamagotchi); (b) **feste Stimme, flexible Tonlage** (ServiceNow, Rovo); (c) **Icon = eine Silhouette, eine Farbe, saubere Ebenen** (Rogue Amoeba, TidBITS).

---

## 3. Konzept

### 3.1 Name und Leitidee

**Lumi – die Perle am Rand.** (Name bleibt; „Perle“ wird zum Kosenamen in Doku und Marke, „Glasperle“ intern.)

**Leitidee:** *Ein ruhiges Licht am Rand deines Tages.* Lumi sitzt am Rand des Bildschirms, nicht im Weg. Sie leuchtet, wenn etwas zählt, und wird dunkel, wenn du konzentriert bist. Sie treibt nicht an, sie leuchtet mit.

**Persönlichkeit in vier Wörtern:** aufmerksam, trocken-warm, zurückhaltend, verlässlich.

**Haltung (fester Kern, nie verhandelbar):**
1. Lumi **fordert nie Aufmerksamkeit**, die du nicht gerufen hast – außer bei Terminen und Fristen, die du selbst gesetzt hast.
2. Lumi **straft nie** (keine Schuld, kein „du hast schon 3 Tage nicht…“, kein Verhungern).
3. Lumi sagt, **was sie getan hat und was als Nächstes möglich ist**.
4. Lumi **übertreibt nie**: kein „Wow, fantastisch!!!“, höchstens ein ruhiges „Gut.“

**Abgrenzung (Anti-Cringe-Regeln):**
- Keine Ausrufezeichen-Ketten, keine Emojis in Lumis Sätzen (die Perle selbst ist das Emoji).
- Kein Kindchenschema-Sprech („Hihi“, „Juhu“), keine Selbstniedlichung in der dritten Person.
- Humor nur trocken und einmalig (ein Augenzwinkern), nie wiederholt am selben Tag.
- Lumi spricht von sich in der **Ich-Form**, den Nutzer **duzt** sie. Ausnahme: Entwürfe für Dritte (Antwort entwerfen) bleiben in der Sie-Form, wie schon umgesetzt.

**Vier Tonlagen (Tonlage wechselt, Stimme bleibt):**

| Situation | Tonlage | Satzbau |
|---|---|---|
| Alltag, Ruhe | trocken-warm | kurz, ein Gedanke |
| Fokus, Termin | still | gar nicht oder ein Wort |
| Fehler, Rechtliches, Berechtigungen | klar, sachlich, freundlich | Ursache + nächster Schritt |
| Tagesstart/Feierabend | ruhig-feierlich | Rückblick in einer Zeile |

### 3.2 Stimmungssystem

Prinzip: **Farbe = Art der Stimmung, Glimmen = Dringlichkeit.** Heute trägt die Farbe beides. Neu: die Farbfamilie bleibt (OKLCH L 0,74), zusätzlich wird die **Leuchtstärke** (Glow/Atemtempo) als zweite Achse genutzt. Dadurch ist auch eine kleine Perle in der Notch lesbar, ohne dass man Rosa von Korall unterscheiden muss.

**Rangfolge bei gleichzeitigen Ereignissen:** Ziehen > Streicheln > Schwindel > Klick-Einlage > Zustandsstimmung > Tageszeit (wie heute) – und neu: **Ruhe-Zustände (Fokus, Zuhören, Termin) unterdrücken alle Reaktionen außer error.**

| Zustand | Status | Auslöser | Farbe (Hex) | Verhalten | Dauer |
|---|---|---|---|---|---|
| **idle** | vorhanden | Standard, App läuft | `#75AEF5` Blau | langsames Atmen (4,8 s), gelegentlich Blick, Lidschlag | dauernd |
| **thinking** | vorhanden | Anfrage an Modell läuft, Werkzeugaufruf | `#B699EB` Violett | Augen schauen nach oben links, Atem schneller; nach > 4 s zusätzlich kleiner Punkt-Reigen (Denkpause als Spiel, siehe Lily) | bis Antwort |
| **alert** | vorhanden | Termin in ≤ 10 Min, Aufgabe überfällig neu, ungelesene Nachricht aus bestätigtem Kanal | `#D79F4C` Bernstein | einmal aufleuchten + „Ping“-Ring, danach ruhiges Glimmen; **kein** Dauerblinken | 2,6 s, dann dezent |
| **happy** | vorhanden | Aufgabe erledigt, Fokus-Runde geschafft | `#6FC082` Grün | kurzer Hüpfer, Lächeln; Konfetti nur bei **letzter** Aufgabe des Tages | 2,6 s |
| **love** | vorhanden | Streicheln (Maus ruht > 0,8 s), 3. Klick | `#E68AAF` Rosa | Augen zu, leichtes Schwingen; nie als Systemantwort | 1,9 s |
| **error** | vorhanden | Aktion fehlgeschlagen, Modell nicht erreichbar | `#ED8C84` Korall | Perle „zuckt“ einmal ein, Blick nach unten, Abzeichen ✗; **keine** Schadenfreude-Animation | 2,6 s |
| **sleepy** | vorhanden | 5 Min Ruhe, Insel zu; nachts 0–6 Uhr | `#9BADC1` Graublau | Perle wird flach, Atem sehr langsam, kleines „z“ | bis Interaktion |
| **fokus** | **neu** | Fokus-Timer läuft | `#54BBD2` Türkis | halb gesenkte Lider, Atem im Takt der Restzeit (ein Atemzug pro Minute-Zehntel), Fortschrittsring statt Gesicht-Mimik; **keine** Einlagen, kein Blick zur Maus | Timerlaufzeit |
| **zuhoeren** | **neu** | Mitschrift, Sprachfrage, Einkreisen | `#75AEF5` + roter Punkt (bleibt) | Perle neigt sich leicht Richtung Zuhörer, Augen groß-ruhig; roter Punkt wie heute als Aufnahmehinweis | Dauer der Aufnahme |
| **dusk** | **neu** | Feierabend (von dir bestätigt) | `#A4A3E2` Dämmerviolett (bei `DayEndView` bereits `rest` nahe) | Perle dimmt über 3 s, Mütze (ab 21 Uhr), Augen zu, Licht „geht an den Rand“; bei leerer Liste ein einzelnes Glühen | bis nächster Tag |

**Regeln gegen Aufdringlichkeit (aus Clippy/Mico-Lektion):**
- Höchstens **eine ungebetene Reaktion je 10 Minuten**; alert nur für selbst gesetzte Termine/Fristen.
- Fokus, Termin, Mitschrift: **nur error** darf die Ruhe brechen.
- Reaktionen lassen sich unter Einstellungen → Notch in drei Stufen drosseln: *Lebhaft · Ruhig (Standard) · Nur Hinweise*. Bei „Bewegung reduzieren“ bleibt es bei Farbwechsel plus Abzeichen.
- **Kein Streak, kein Zähler, keine Strafe.** Ein verpasster Tag verändert Lumi nicht.

### 3.3 Farbwelt

Leitfarbe ist **Perlenblau**, die Welt darum ist Notch-Schwarz mit warmem Papier-Weiß für Text. Alle Hex-Werte aus `MascotSkin` (L 0,74, C 0,12) berechnet; neue Töne (Türkis, Dämmerviolett) folgen derselben Helligkeit.

| Rolle | Name | Hex |
|---|---|---|
| Marke / idle | Perlenblau | `#75AEF5` |
| Notch-Fläche | Notch-Schwarz | `#0A0A0C` |
| Karte (erhöht) | Tiefgrau | `#1B1B20` |
| Text primär | Perlweiß | `#F4F1EA` |
| Text sekundär | Nebelgrau | `#A9ABB3` |
| Hinweis, alert | Bernstein | `#D79F4C` |
| Erfolg, happy | Salbei | `#6FC082` |
| Fehler | Korall (sanft) | `#ED8C84` |
| Fokus | Lagune | `#54BBD2` |
| Denken | Flieder | `#B699EB` |
| Nähe, love | Rosenperle | `#E68AAF` |
| Ruhe, Feierabend | Dämmerviolett | `#A4A3E2` |

Hinweise: Fehlerfarbe bewusst **Korall statt Alarmrot** (kein Anschreien). Kontrast Text auf Notch-Schwarz mindestens 4,5:1 prüfen; die Stimmungsfarben sind Flächen/Glow, keine Textfarben (Text bleibt Perlweiß).

### 3.4 Illustrations- und Icon-Stil

**Stil: „Weiches Licht“** – Perle als Glaskörper mit Randlicht, kleinen Augen-Pillen und einem leicht schiefen Lächeln (Unvollkommenheit als Wärme, siehe Creative Bloq). Keine Chromkugel, keine Verläufe über 3 Stufen, keine Konturlinien. Alle Illustrationen sind **Perle + eine Kulisse aus 2–3 Formen** in den Stimmungsfarben auf Notch-Schwarz.

**Regeln:**
- Illustration nur in **großen Leerzuständen und im Einrichtungs-Assistenten**, nie in Listenzeilen oder Toasts (SAP/Salesforce).
- Dieselbe Perle in 4 Größen: Punkt (≤ 18 pt, nur Farbe + Glow), Notch (22–28 pt, Augen), Karte (48–64 pt, Mimik), Hero (160 pt, Requisiten).
- Requisiten bleiben die vorhandenen (Kopfhörer, Brief, Laptop, Mützen); neu nur: Kaffeetasse (Pause), Mond (Feierabend), Stift (Notiz). Maximal **ein** Requisit zur Zeit.
- Weiche Körnung (1–2 %) auf großen Flächen statt Glanz, gegen den KI-Hochglanz-Look.

**App-Icon (Ersatz für den „Roboter-Smiley“):**
- Squircle mit tiefem Notch-Schwarz als Hintergrundebene, **eine** Perle in Perlenblau mittig, zwei dunkle Augen-Pillen, kleines schiefes Lächeln, ein Lichtpunkt oben links.
- In **Icon Composer** als Ebenen: Hintergrund, Perle, Highlight. Die Perle trägt die Silhouette; der Effekt darf entfallen (macOS-27-Beta schwächt Liquid Glass ab), die Wiedererkennung bleibt.
- Varianten Hell/Dunkel/Getönt: in Hell sitzt die Perle auf `#E9EEF8`; getönt übernimmt die Perle die Systemfarbe.
- Menüleiste: **Kreis** (nicht Squircle) mit zwei ausgestanzten Augen, Template-Bild; Zustand `alert` als kleiner Punkt oben rechts.
- Dock-Badge nie. Lumi zählt keine Zahl ins Dock.

**Dokumentation:** In jedes Screenshot der Anleitung kommt die Perle (Notch-Ausschnitt oben) und im README ein Hero-Bild „Lumi in sieben Stimmungen“.

### 3.5 Micro-Copy (10 Beispiele, Deutsch)

1. **Leerzustand Aufgaben:** „Nichts offen. Schreib etwas auf, wenn dir etwas einfällt.“ + Knopf „Aufgabe anlegen“.
2. **Leerzustand Notizen:** „Hier ist noch Platz. Eine Zeile reicht zum Anfangen.“
3. **Leerzustand Kalender (heute):** „Keine Termine heute. Der Tag gehört dir.“
4. **Leerzustand Meetings:** „Kein Termin in Sicht. Spontan mitschreiben geht trotzdem.“
5. **Tagesstart:** „Guten Morgen. Soll ich dir den Tag zusammenstellen?“ – Knöpfe „Ja“, „Später“, „Heute nicht“ (gleichwertig, wie im Ist-Stand).
6. **Aufgabe erledigt:** „Erledigt: Zahnarzt anrufen.“ (bei letzter Aufgabe zusätzlich, einmalig: „Das war die letzte für heute.“)
7. **Fehler Modell (nicht erreichbar):** „Ich erreiche das Modell gerade nicht. Deine Daten sind sicher. Prüf die Verbindung oder wechsle in den Einstellungen auf Apple Intelligence.“
8. **Fehler Berechtigung:** „Dafür brauche ich Zugriff auf deine Kontakte. Du kannst ihn in den Systemeinstellungen → Datenschutz → Kontakte erlauben. Ohne bleibt alles andere wie gehabt.“
9. **Feierabend (alles erledigt):** „Feierabend. Drei Aufgaben erledigt, nichts mehr offen. Gute Nacht.“
10. **Feierabend (Offenes übrig):** „Zwei Dinge sind noch offen. Soll ich sie auf morgen legen?“ – Knöpfe „Auf morgen“, „Lass sie da“.

Bonus-Regeln: Fehlertexte nennen Ursache **und** Weg weiter; Entwicklerdetails (Fehlercode, Zeitüberschreitung) hinter „Details“. Lumi entschuldigt sich höchstens einmal je Fehler („Das hat nicht geklappt“ reicht, kein „Tut mir sooo leid“).

### 3.6 Sound und Haptik

Grundsatz: **Alles aus bzw. leise als Standard**, aus Rücksicht auf Büro und Meetings. Nie während Fokus, Termin, Mitschrift.

**Sound (optional, Einstellungen → Notch → Töne, Standard aus):**
- *Tick* – ein weiches Glasklicken (30 ms) beim Abhaken.
- *Aufgehen* – kurzer ruhiger Zweiklang (Quinte aufwärts) beim Öffnen der Insel.
- *Ausklang* – tiefer Einzelton mit langem Abklingen beim Feierabend.
- Fehler: **kein** Fehlerton, nur ein tieferer, kürzerer „Tick“. Töne nie lauter als die Systemlautstärke −12 dB.

**Haptik (nur Trackpad, `NSHapticFeedbackManager`, nur wenn Zeiger im Notch-Bereich):**
- Öffnen/Schließen der Insel: `.alignment`.
- Aufgabe erledigt: `.levelChange`.
- Perle streicheln: ein sehr leises `.generic` je 0,8 s.
- Fehler, alert: **keine** Haptik, damit Hinweise nicht „anstoßen“.

### 3.7 Wireframes (ASCII)

**W1 – Notch zu (Perle links, Zahl rechts)**

```
 ┌──────────────────────── MacBook-Bildschirm ────────────────────────┐
 │            ╭─────────────────────────────────────╮                 │
 │            │ (◕‿◕)   ☁ 14°  ·  Meeting 14:00   ③ │  Notch (schwarz)│
 │            ╰──┬──────────────────────────────┬───╯                 │
 │               ▲ Perle 24 pt                   ▲ offene Aufgaben      │
 │               Farbe = Stimmung, Glow = Dringlichkeit                 │
 │                                                                      │
 │  Fokus läuft:   (‿)  türkis, Lider halb zu     Timer-Ring um die Perle│
 │  Alert:         (◉‿◉)• bernstein, einmal Ping, dann ruhiges Glimmen   │
 └──────────────────────────────────────────────────────────────────────┘
```

**W2 – Leerzustand Aufgaben (Insel offen)**

```
 ╭──────────────────────────────────────────────╮
 │  Aufgaben                          [Ansicht ▾]│
 │                                                │
 │                    ◕‿◕                          │
 │                  ( Perle, 96 pt, blau, ruhig ) │
 │                                                │
 │        Nichts offen.                            │
 │        Schreib etwas auf, wenn dir             │
 │        etwas einfällt.                          │
 │                                                │
 │            [ + Aufgabe anlegen ]                │
 │        oder sag es mir im Chat:  ⌥Leertaste     │
 ╰──────────────────────────────────────────────╯
 Perle nur hier (großer Leerzustand); in Listenzeilen nur Text.
```

**W3 – Feierabend**

```
 ╭──────────────────────────────────────────────╮
 │  Feierabend                           So. 11. Okt.│
 │                                                │
 │        ( ◡ ‿ ◡ )  violett, Mond-Requisit       │
 │          Licht dimmt über 3 s                   │
 │                                                │
 │   Heute geschafft            3 Aufgaben        │
 │   Fokus                      1 h 15 Min         │
 │   Noch offen                 2 Dinge           │
 │                                                │
 │   „Zwei Dinge sind noch offen.                  │
 │    Soll ich sie auf morgen legen?“              │
 │                                                │
 │        [ Lass sie da ]   [ Auf morgen ]        │
 │                                                │
 │   Gute Nacht.                                   │
 ╰──────────────────────────────────────────────╯
 Bei leerer Liste: nur die Zeile „Nichts mehr offen. Gute Nacht.“ und ein Glühen.
```

---

## 4. Begründung (mit Quellen)

1. **Perle behalten, Beziehung schärfen.** Die Figur ist im Notch-Feld einmalig (Wettbewerb: Pixel-Tiere, Quelle 13) und mit OKLCH-Familie schon professionell gebaut. Der größte Hebel ist nicht neue Grafik, sondern **Icon-Anpassung** (Quelle 9: Farbe und klare Silhouette unterscheiden Icons) und **Sichtbarkeit in Doku und Marke** (Quelle 10: Figur als emotionaler Anker).
2. **Dauerpräsenz ohne Dauerforderung.** Finch zeigt, dass ein sichtbarer Begleiter bindet (Quelle 3), Clippy/Mico zeigen, dass Unterbrechung ihn ruiniert (Quelle 4), Tamagotchi zeigt, dass Pflicht belastet (Quelle 8). Deshalb: Fokus-Stille, Drosselung, **keine Strafe, keine Streaks**.
3. **Feste Stimme, flexible Tonlage.** Quelle 5 und 6 belegen, dass ein Dauer-„locker“ cringe wirkt und Vertrauen kostet. Das Tonlagen-Raster (3.1) macht aus „Persönlichkeit“ eine prüfbare Regel, auch für Texte, die das Modell erzeugt (Systemprompt kann Stimme und Anti-Cringe-Regeln übernehmen).
4. **Zustandsautomat statt Clips.** Quelle 1 und 2 bestätigen die Architektur, die Lumi schon hat. Neu hinzu kommen nur drei Zustände (fokus, zuhoeren, dusk) und die zweite Achse Glimmen; Denkpausen werden als Spiel statt als Wartezeit gezeigt (Quelle 1).
5. **Illustration sparsam und warm.** Quelle 12 (Leerzustände: Aussage + nächster Schritt, Illustration nur wo sie erklärt) und Quelle 11 (Gegenbewegung zum glatten KI-Look) ergeben: Perle groß nur im Leerzustand, leichte Unvollkommenheit, Körnung.
6. **Dein Alleinstellungsmerkmal ist Datenschutz.** Quelle 7 zeigt das Risiko lauter Marken-Persona gegen leise Fakten; Lumis Ruhe ist stimmig zu „Daten bleiben auf dem Mac“.

### Umsetzungsreihenfolge (nur Empfehlung, für das Dev-Team)
1. Icon und Menüleisten-Icon neu (höchster Sichtbarkeitsgewinn, geringe Kosten).
2. Tonfall-Pass über Fehler- und Leerzustände (Kapitel 3.5 als Vorlage).
3. Zustände `fokus`, `zuhoeren`, `dusk` und Glimmen-Achse.
4. Perle in Screenshots/README; Sounds und Haptik zuletzt (optional).

### Offene Punkte und Grenzen
- Reddit, Pinterest und Behance waren nicht auswertbar; Dribbble nur über Suchtreffer. Visuelle Referenzen für 3D-/Glas-Figuren sind daher indirekt belegt (Quelle 10/11).
- Rive-Quellen 1/2 sind teils Praktiker-Eigenwerbung; sie stützen das Muster, nicht konkrete Zahlen.
- Hex-Werte der Stimmungen aus den OKLCH-Parametern des Codes gerechnet (sRGB-Näherung); die zwei neuen Töne (Lagune, Dämmerviolett) sind Vorschläge und gehören mit echten Pixeln auf Notch-Schwarz geprüft.
- Haptik/Sound-API-Verhalten (nur Trackpad) aus Plattformwissen, nicht am Gerät getestet.
