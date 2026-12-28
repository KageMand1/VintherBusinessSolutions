# Bridge Blasters

Mappen hedder stadig `red-rush`, som var arbejdsnavnet. Navnet i spillet står ét sted: `Config.Title` i `src/shared/Config.luau`.

Et simpelt Roblox-spil til mobil. Du styrer en blå trup fra side til side, den skyder selv, og en rød horde løber imod dig. Skyd kasserne i venstre side for at få flere mænd, vælg den bedste port, send en strøm af soldater gennem x3-porten, byg armbrøsttårne, og slå bossen til sidst. Mellem runderne køber du våben og opgraderinger.

## Prøv spillet

1. Byg filen: `rojo build default.project.json -o RedRush.rbxl`
2. Åbn `RedRush.rbxl` i Roblox Studio og tryk Play. Du kan vælge en telefon i Studios enhedsmenu.

Styring: træk med finger eller mus. A/D, piletaster og controller virker også.

Fremgang gemmes først, når spillet er udgivet, og "Enable Studio Access to API Services" er slået til. Ellers bruger Studio en midlertidig profil.

## Blender-figurerne

Figurerne ligger i `assets/Models.rbxm` og kommer med, når spillet bygges. Hvis filen mangler, viser spillet simple klodser.

Sådan skifter du dem ud:

1. Byg modellerne med Python i Blender: `art/characters/build_characters.py`, `art/props/build_props.py`, derefter `art/combine.py` og `art/make_model_data.py`.
2. Importér `art/red_rush_models.glb` i Studio.
3. Saml alle MeshParts i en mappe, der hedder `Models`, og gem den som `assets/Models.rbxm`.

Ikonerne ligger i ét billede, `art/icons/atlas.png`. Dets id på Roblox står i `src/client/Icons.luau`. Hvis id'et er tomt, viser spillet emojis.

## Mapper

| Sted | Indhold |
|---|---|
| `src/shared` | Regler, baner, priser og alle tal. `Config.luau` styrer sværhedsgraden |
| `src/server` | Gemmer fremgang og afgør belønninger og køb |
| `src/client` | 3D-verden, menuer, styring og lyd |
| `tests` | `lune run tests/run` tester reglerne, `lune run tests/balance` spiller 12 baner med en robot |
| `docs` | Plan for fremtiden og navneforslag |

## Begrænsninger lige nu

- Selve runden kører på spillerens telefon. Serveren skærer mønter og fremskridt ned til det, der er muligt på tiden, men en snyder kan stadig påstå at have vundet, når banens tid er gået.
- Der er ingen lås mellem servere på gemte profiler. Brug et bibliotek som ProfileStore før en stor udgivelse.
- Lydene er dem, der følger med Roblox.
