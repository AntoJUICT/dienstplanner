# Stap 6: de lus sluiten

## Doel

Na deze stap loopt een melding die je zelf schrijft door de hele keten: van een work item langs twee agents naar een pull request, en na jouw goedkeuring naar de draaiende applicatie. Op twee plekken beslis jij. Daartussen loopt het vanzelf.

## Wat staat klaar

- `agents/dispatch.sh`: zoekt work items met de tag `agent` en start de pipeline van de rol die in de tweede tag staat, bijvoorbeeld `rol-reproduceer`.
- De pipelines `noordlijn-reproduceer` en `noordlijn-fix` uit stap 3 en 4.
- De uitrol uit stap 5.

## Wat je bouwt

| Bestand | Naam | Doet |
|---|---|---|
| `pipelines/dispatcher.yml` | `noordlijn-dispatcher` | Draait `bash agents/dispatch.sh`, op een schema van elke vijf minuten |

Het script heeft `SYSTEM_ACCESSTOKEN` nodig. Een schema draait alleen vanaf `main`.

## Zo doe je het

1. Voeg het bestand toe via een pull request en maak de pipeline aan.
2. Laat de agents elkaar opvolgen: voeg in de variable group `noordlijn-agents` de variabele `AGENT_CHAIN` toe met de waarde `1`. Een variabele die geen secret is, komt vanzelf als omgevingsvariabele in het script terecht.
3. Open de applicatie en zoek iets wat niet werkt zoals de README beschrijft.
4. Maak daarvan zelf een work item op het bord. Schrijf zoals een gebruiker dat zou doen: wat deed je, wat zag je, wat had je verwacht. Er gebeurt nog niets.
5. Besluit jij dat een agent ermee aan de slag mag, voeg dan de tags `agent` en `rol-reproduceer` toe.
6. Volg wat er gebeurt: de dispatcher, de reproductie, opnieuw de dispatcher, de fix, de pull request. Wil je niet wachten op het schema, start `noordlijn-dispatcher` dan met de hand.
7. Review de pull request. Keur je hem goed, dan rolt de pipeline de wijziging uit. Controleer in de applicatie of je melding is opgelost.
8. Zet de dispatcher uit als je klaar bent: **Pipelines > noordlijn-dispatcher > Settings > Disabled**.

## Klaar als

- Je eigen melding is zonder verdere handelingen van jou bij een pull request uitgekomen.
- Geen agent heeft het work item aangeraakt voordat jij de tag `agent` zette.
- De wijziging is via een pull request met jouw goedkeuring uitgerold.
- Je kunt de twee momenten aanwijzen waarop een mens besliste.

## Vragen voor de review

- De tekst van een work item kan van buiten komen. Wat als er een opdracht in staat, gericht aan de agent? Wat houdt dat hier tegen?
- Waarom haalt de dispatcher de tag `agent` weg voordat hij een run start, en niet erna?
- Welke stap van deze keten zou je in je eigen team als eerste bouwen?

## Loop je vast

- Zet de dispatcher een opmerking "de pipeline bestaat nog niet" op een work item, maak dan eerst de pipeline van die rol aan.
- Stopt de keten na de reproductie, lees dan het rapport. Vond de agent geen fout, dan geeft hij het work item niet door. Probeer het met een andere melding, of met een bug die al op het bord staat.
- Kom je er niet uit, vraag het dan aan de begeleider.
