# Plan for spillet

## a) Hvad gør optagelserne sjove?

Jeg har kun set stillbilleder, så lyd og tempo er gæt.

1. **Roblox-spillet, første optagelse:** Man vælger mellem dæktønder med +1 soldat og zombierne. Mønter flyver ud, og rekorden går fra 14 til 19 %. "Prøv igen" er én stor knap.
2. **Samme spil, anden optagelse:** Opgraderinger står som skilte, man går hen til. Der er en gratis kiste, og man når 28 %. Fremskridtet er tydeligt.
3. **Kingshot-reklamen:** En blå strøm vokser gennem x3-porte og møder en rød hær. Mønter køber kæmpe armbrøster, og til sidst ser man en hel by.
4. **Skydereklamen:** En lille trup sender en lysende strøm ind i et rødt mylder. +5 giver straks flere folk, og en kæmpe boss venter bagved.

## b) Det har vores spil allerede (ifølge koden)

Træk truppen til siden, skyd på kasser og horder, porte (+, x2, skade, hurtig skydning), op til 40 soldater, 6 våben, 4 opgraderinger, fem bosser på skift med hvert sit trick, 4 slags omgivelser, ædelsten ved 25, 50, 75 og 100 %, gratis kiste hvert 10. minut, daglig belønning, tårne eller flere mænd under kampen, x3-port med strømme af soldater og serverkontrol mod snyd.

## c) Køreplan

### Næste 2 uger
| Opgave | Hvorfor kommer spillere igen? | Sværhed |
|---|---|---|
| Test på telefon og gør første bane let | En tidlig sejr giver lyst til mere | lille |
| ✅ Mere "juice": mønter, lyd, tal, rystelser | Hver træffer føles god | lille |
| Mål tallene i afsnit f | Vi ser, hvor folk stopper | lille |
| ✅ Daglig belønning (tydelig næste opgradering mangler) | Der er et mål i morgen | lille |
| ✅ x3-porte med strømme af soldater | Det store øjeblik fra reklamen | mellem |

### Næste måned
| Opgave | Hvorfor | Sværhed |
|---|---|---|
| ✅ Flere bosser med hvert sit trick (fem på skift) | Man vil se den næste | mellem |
| ✅ Tårne og armbrøster, man vælger under kampen | Flere valg i hver runde | mellem |
| ✅ Base mellem runderne (første version: mine, kaserne, laboratorium, værksted) | Man bygger noget, der bliver stående | stor |
| Skins til soldater og våben | Samling og stil | mellem |
| Rangliste med venner | Man vil slå hinanden | mellem |

### Senere
| Opgave | Hvorfor | Sværhed |
|---|---|---|
| Co-op for 2 til 4 | Venner trækker hinanden ind | stor |
| Prestige: start forfra med en fast bonus | Nyt mål til de bedste | mellem |
| Sæson-events (påske, sommer, halloween) | Nyt indhold i en begrænset periode | mellem |

## d) Fem idéer fra optagelserne

1. **Gate Castle:** Du står på en mur og bygger tårne. Din blå hær løber gennem x3-porte og presser den røde tilbage.
2. **Beam Boss:** Din trup står stille, og du styrer strålen forbi mure, så du rammer bossen, før hordens front når dig.
3. **Bridge Friends:** Fire spillere holder hver sin bane på en bred bro. Man kan sende hjælp til en ven.
4. **Zombie Town:** Mønter fra kampene bygger en by, som giver nye soldater. Byen kan vises frem til venner.
5. **Daily Bridge:** Alle får samme bane hver dag og ét fælles scoreboard.

**Nummer to:** Jeg ville lave **Gate Castle**. Den ser stærk ud i korte klip og kan genbruge porte, horder og opgraderinger (gæt). Lav den først som en ekstra bane i samme spil.

## e) Penge på en fair måde

- Sælg skins og nogle få faste fordele, hvor man ser præcis, hvad man får. Alt vigtigt skal også kunne optjenes ved at spille.
- ✅ Første butik er bygget, men intet er sat til salg endnu. Forslaget er: startpakke 99 Robux (én gang), dobbelt mønter for altid 199, pose mønter 79, 20 diamanter 49 og 120 diamanter 199. Priser og indhold står i `Config.Shop`.
- Når en vare er oprettet på Roblox, skrives dens id i `Config.Shop`. Varer uden id er skjult for spillere og gratis at prøve i Studio.
- Ingen lootbokse eller lykkehjul til betaling. Roblox kræver [viste odds og tjek med PolicyService](https://create.roblox.com/docs/production/monetization/paid-random-items.md), også når man betaler med spilmønter købt for Robux.
- Ingen falske nedtællinger og ingen købsvindue lige efter et tab. Det er vores eget valg.
- Ikon og billeder skal [vise det rigtige spil](https://create.roblox.com/docs/production/promotion/thumbnails). Ingen våben mod seeren, voldsomt blod eller uhyggelige figurer. Vi må altså ikke lokke med scener som i reklamerne, hvis spillet ikke har dem.

## f) Det skal vi måle

- **D1:** Hvor mange nye kommer igen næste dag ([Roblox' forklaring](https://create.roblox.com/docs/production/analytics/retention.md)).
- **Gennemsnitlig spilletid.**
- **Første runde:** Hvor mange spiller den færdig, og hvor mange trykker "igen".

[GameAnalytics' Roblox-rapport for 2025](https://www.gameanalytics.com/reports/2025-roblox-report) viser en median spilletid på 6,62 minutter. For spil med 7 til 12 minutters spilletid er median-D1 7,91 %. For 13 til 18 minutter er den 10,24 %. Tallene gælder spil i deres data, ikke kun vores genre.

Mit gæt på et første mål er D1 over 8 % og 8 minutters spilletid. Jeg har ikke fundet et pålideligt tal for første runde.
