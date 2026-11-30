# Stap 6: de lus sluiten

## Doel

Na deze stap loopt een melding van een gebruiker door de hele keten: van de knop in de applicatie naar een work item, langs twee agents naar een pull request, en na jouw goedkeuring terug naar de draaiende applicatie. Op twee plekken beslis jij. Daartussen loopt het vanzelf.

## Wat staat klaar

- De knop **Melding doen** in de applicatie.
- `agents/dispatch.sh`: zoekt work items met de tag `agent` en start de pipeline van de rol die in de tweede tag staat, bijvoorbeeld `rol-reproduceer`.
- `agents/feedback.sh`: maakt een work item van een melding.
- `setup/identiteit.sh`: geeft de applicatie toegang tot je project.

## Wat je bouwt

| Bestand | Naam | Doet |
|---|---|---|
| `pipelines/dispatcher.yml` | `noordlijn-dispatcher` | Draait `bash agents/dispatch.sh`, op een schema van elke vijf minuten |
| `pipelines/feedback.yml` | `noordlijn-feedback` | Draait `bash agents/feedback.sh`, met de parameters `onderwerp` en `tekst` |

Beide scripts hebben `SYSTEM_ACCESSTOKEN` nodig. Het feedback-script leest de melding uit de omgevingsvariabelen `ONDERWERP` en `TEKST`. Geef de parameters via `env:` door, zet ze niet in de regel van het script zelf. Bedenk waarom.

## Zo doe je het

1. Voeg beide bestanden toe via een pull request en maak de twee pipelines aan.
2. Geef de applicatie toegang tot je project:
   `bash setup/identiteit.sh --org <url> --project <project> --resourcegroep <resourcegroep> --naam <achtervoegsel>`
   Dit commando staat, met jouw namen ingevuld, in het overzicht van `setup/start.sh`.
   Zet daarna op `noordlijn-ci` de variabele `FEEDBACK_MODUS` op `identity` en start de pipeline opnieuw.
   Lukt dit niet in jouw omgeving, sla het dan over: de knop verwijst je naar `noordlijn-feedback`, en de rest van de stap blijft hetzelfde.
3. Laat de agents elkaar opvolgen: voeg in de variable group `noordlijn-agents` de variabele `AGENT_CHAIN` toe met de waarde `1`. Een variabele die geen secret is, komt vanzelf als omgevingsvariabele in het script terecht.
4. Open de applicatie, log in en doe een melding over iets wat niet werkt zoals de README beschrijft. Schrijf zoals een gebruiker dat zou doen.
5. Zoek het work item op het bord. Het heeft de tag `feedback`. Er gebeurt nog niets.
6. Lees de melding. Besluit jij dat een agent ermee aan de slag mag, voeg dan de tags `agent` en `rol-reproduceer` toe.
7. Volg wat er gebeurt: de dispatcher, de reproductie, de fix, de pull request.
8. Review de pull request. Keur je hem goed, dan rolt de pipeline de wijziging uit. Controleer in de applicatie of de melding is opgelost.

## Klaar als

- Een melding uit de applicatie is een work item geworden zonder dat jij iets overtypte.
- Geen agent heeft dat work item aangeraakt voordat jij de tag `agent` zette.
- De wijziging is via een pull request met jouw goedkeuring uitgerold.
- Je kunt de twee momenten aanwijzen waarop een mens besliste.

## Vragen voor de review

- De tekst van een melding komt van buiten. Wat als er een opdracht in staat, gericht aan de agent? Wat houdt dat hier tegen?
- Waarom haalt de dispatcher de tag `agent` weg voordat hij een run start, en niet erna?
- Welke stap van deze keten zou je in je eigen team als eerste bouwen?

## Loop je vast

Werkende versies staan in `uitwerkingen/stap-6/`. Met `--stap 6` zet `setup/setup.sh` ze voor je klaar. Zet de dispatcher een opmerking "de pipeline bestaat nog niet" op een work item, maak dan eerst de pipeline van die rol aan.
