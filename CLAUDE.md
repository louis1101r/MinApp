# MinApp: opsætning og arbejdsgang

## Maskine og begrænsninger
- Intel MacBook Pro på macOS Sequoia 15.8. Kan ikke opgradere til macOS 26, derfor ingen lokal Xcode.
- Homebrew virker ikke (understøtter ikke Intel). Kun Apples Command Line Tools, git og gh (installeret manuelt i /usr/local/bin).
- Du kan IKKE bygge, køre simulator eller type-checke Swift lokalt. Vær ekstra omhyggelig med at koden kompilerer.
- Brug ikke swift-lsp: den mangler iOS SDK og melder falske fejl.

## Build
- Projektet genereres med XcodeGen ud fra project.yml. Der er intet .xcodeproj i repoet.
- GitHub Actions (.github/workflows/build.yml) bygger på runner macos-26 med Xcode 26.6, uden code signing, og uploader MinApp.ipa som artifact.
- Repo: github.com/louis1101r/MinApp (offentligt, main-branch).
- Arbejdsgang: ret kode → commit → push → gh run watch → ved fejl: gh run view --log-failed, ret og push igen, indtil grønt.
- Ren logik (MinApp/Catalog*.swift, Values.swift, Logic.swift, Backup.swift) har kun Foundation og kan testes lokalt: `tools/logic-tests/run.sh` (progression, migrate v2/v3/v4, 3.000-træningers ydelse, og at webappen kan læse en v4-backup). Kør den før push, når logikken ændres.

## Installation på iPhone
- iPhone kører iOS 26.6.2.
- Den usignerede .ipa installeres med SideStore og et gratis Apple ID. LocalDevVPN skal være tændt.
- Gratis Apple ID: max 3 aktive app-ID'er (SideStore bruger 1, MinApp + widget bruger 2) og max 10 nye app-ID'er pr. uge.
- Tilføj derfor IKKE nye targets/extensions uden at spørge mig først, og ændr ikke bundle ids.
- Bundle ids: com.louis.MinApp og com.louis.MinApp.MinAppWidget (widget-id skal starte med app-id).
- Apps udløber efter 7 dage uden fornyelse i SideStore.
- Brug ikke funktioner, der kræver betalt Apple Developer-konto, fx push-notifikationer, iCloud/CloudKit eller HealthKit.

## Design ("Porcelæn")
- Valgt af brugeren ud fra tre skitser (claude.ai-artifact "MinApp: tre designretninger"). Lys baggrund #F4F4F2, hvide kort (Sec) med radius 24 og blød skygge, marineblå accent #1F2A44 (T.blue), overskrifter med serif (New York via design: .serif), tynde tal, knapper og valg som piller (PillSegments), svævende menu i bunden med SF Symbols.
- Kan ikke ses lokalt: tjek altid på telefonen.

## Appen
- Målet er en træningsapp til styrke og hypertrofi. Brugeren har 5+ års erfaring og træner 3 til 6 gange om ugen.
- Nuværende version er kun en test: én knap starter en 5-minutters countdown som Live Activity i Dynamic Island. Det virker på telefonen.
- Live Activities kører lokalt med Text(timerInterval:), ingen push.
- Widget og app deler data via App Group.

## Reference
- `docs/webapp.html`: den oprindelige webapp. Sandheden for datamodel, øvelser og progressionslogik.
- `docs/traeningsapp-kontekst.md`: beskrivelse af webappen. Afsnit 8 er forældet (ingen Xcode/simulator); opsætningen i denne fil gælder.
- `MinApp/Catalog+Builtin.swift` er genereret fra `docs/webapp.html` og skal ikke rettes i hånden.
- Datamodel v4: to profiler (Louis og makker). Backupformatet er webappens v3 for Louis + feltet `buddy`. Ændres formatet, skal `Backup.parse` udvides og testene opdateres.

## Belastning (strain)
- Strain kommer automatisk fra pulsen (Fitbit Air via Google Health), ikke fra en karakter. Brugeren vil ikke indtaste noget.
- MinApp/Strain.swift (ren logik, testes lokalt): heart-rate hentes med dataPoints:rollUp i 60 s-vinduer (højst 14 dage per kald), gemmes som histogram per dag (HealthDaily.hrHist) og regnes om til Edwards' TRIMP. Maks-puls = højeste puls målt i mindst 2 minutter. Feltnavnene i HeartRateRollupValue er ikke dokumenteret; Strain.average læser dem fleksibelt og fejler tydeligt.
- Kalibreret mod Bevel (Bevels AI oplyste dagstal 8.–11. dec. 2026; formlen er hemmelig): point = skridt × 0,0019 + puls (minutter × 0,35 × (zone − 1), zone 1 tæller 0) + sæt (1 × 1,25 store grupper / 0,8 små × indsats: reps i tanken 0 → 1, −0,12 per rep, mindst 0,4; ≤ 6 reps × 1,1, > 12 reps × 0,9). Strain % = 100 × (1 − e^(−point/100)), loft 99. Normal dag = gennemsnit af hele dage (≥ 600 min puls eller ≥ 2.000 skridt) de sidste 14 dage, mindst 5. Mål = normal dag × parathedsfaktor × 0,9 til × 2,6 (Bevel viste fx 29–63 %).
- MinApp/Load.swift: ugeoverblik (monotoni og strain, Foster 1998) og dagens mål (se ovenfor). Skalaen er beskrevet ovenfor (kalibreret mod Bevel).
- Feltet `rpe` på logposten findes stadig (ældre data og backup), men spørgsmålet efter træningen er fjernet.

## Google Health
- MinApp/GoogleHealth.swift: login (ASWebAuthenticationSession + PKCE, iOS OAuth-klient uden hemmelighed), kø i UserDefaults og afsendelse til Google Health API. Refresh-token i Keychain.
- MinApp/GoogleHealthCore.swift: den rene del (JSON-kroppen), testes lokalt.
- Google Cloud-projekt: minapp-513409, testtilstand, testbruger louis.raben11@gmail.com, scopes activity_and_fitness.writeonly, sleep.readonly og health_metrics_and_measurements.readonly. Login bruger prompt=consent. Client ID er ikke hemmeligt.
- MinApp/Readiness.swift (ren logik, testes lokalt): læser søvn (sleep, reconcile), daily-resting-heart-rate og daily-heart-rate-variability og regner parathed (HRV 50 %, hvilepuls 30 %, søvn 20 % mod 60-dages niveau, 50 % = normal) og søvn mod gennemsnit. Data caches i UserDefaults og hentes højst hver 10. min.
- Kun Louis' træninger sendes. Over 4 timer spørger slutskærmen først.

## AI-coach, morgenbesked og rekorder
- MinApp/Coach.swift + CoachView.swift (fanen Coach): chat med Claude via rå HTTP (POST /v1/messages, anthropic-version 2026-10-21, model claude-opus-5-5, effort medium, adaptiv tænkning ved at udelade `thinking`). Refusal-fallbacks er slået til: header `anthropic-beta: server-side-fallback-2026-07-01` og `"fallbacks": "default"`. Kun tekst sendes tilbage i historikken (ingen tænkeblokke), fordi systemteksten ændrer sig med nye data.
- Fravalgt for nu (API'et koster penge): Coach-fanen og nøglefeltet er skjult; fanen vises kun, hvis en nøgle allerede ligger i Keychain. Koden er bevaret.
- Brugerens egen API-nøgle ligger kun i Keychain (konto anthropic-api-key). Aldrig i koden: repoet er offentligt.
- Hukommelse: coachen foreslår "HUSK:"-linjer; de gemmes kun, når brugeren godkender, og kan ses og slettes under Hukommelse.
- MinApp/CoachCore.swift (ren logik, testes lokalt): kroppen, svaret, HUSK-linjer og morgenbeskeden uden AI.
- MinApp/Morning.swift: morgenbesked som lokal notifikation via BGAppRefreshTask (com.louis.MinApp.morning, Info.plist UIBackgroundModes fetch). Ingen push. Sendes én gang om dagen mellem 05:30 og 11:00, når nattens søvn er hentet. Test-knap under Program.
- MinApp/Records.swift (ren logik, testes lokalt): rekorder = højeste estimerede 1RM per øvelse. Vises i Udvikling og på slutskærmen (første gang med en øvelse tæller ikke).
- MinApp/FitScore.swift (ren logik, testes lokalt): Fit Score = parathed 50 %, søvn 30 % (normal nat = 100), balance i ugens strain 20 % (80–130 % af de 3 forrige uger = 100). Manglende dele fordeles på de andre. Vises øverst i forsidens kort.
- Vægt (weight) og fedtprocent (body-fat) hentes med dataPoints:dailyRollUp under health_metrics-scopet; skridt (steps) og aktive zoneminutter (active-zone-minutes) kræver scopet activity_and_fitness.readonly, som skal være tilføjet under Data Access i Google Cloud. Feltnavnene i rollup-værdierne er ikke fuldt dokumenteret; Readiness.parseDailyRollup læser dem fleksibelt.
- Widgetten viser endnu ikke Fit Score: det kræver en App Group (entitlement), som skal aftales med brugeren først.

## Kommunikation
- Svar på dansk, kort og direkte.
