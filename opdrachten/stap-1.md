# Stap 1: bouwen en testen bij elke wijziging

## Doel

Na deze stap bouwt en test Azure DevOps de applicatie bij elke pull request naar `main`. Zonder groene build komt er niets meer op `main`. Alles wat je vandaag nog toevoegt, ook wat een agent schrijft, moet hierlangs.

## Wat staat klaar

- De applicatie: `apps/api` (.NET), `apps/web` (React) en de tests in `tests/`.
- Een regel op `main`: wijzigen kan alleen via een pull request met een goedkeuring. Je mag je eigen pull request goedkeuren.
- De map `pipelines/`, nog leeg.

## Wat je bouwt

Het bestand `pipelines/ci.yml` en de pipeline `noordlijn-ci`. Laat je AI-assistent de YAML schrijven en lees elke regel die hij oplevert.

De pipeline moet dit doen:

- starten bij een wijziging op `main`;
- draaien op een Microsoft-hosted agent (`ubuntu-latest`);
- de .NET SDK 10 installeren en `dotnet test tests` draaien;
- Node 22 installeren en in `apps/web` achter elkaar `npm ci`, `npm test` en `npm run build` draaien.

Zet dit in één stage met de naam `Bouw`. In stap 5 komt daar een tweede stage achter.

## Zo doe je het

1. Maak in **Repos > Branches** een nieuwe branch vanaf `main`.
2. Voeg op die branch `pipelines/ci.yml` toe.
3. Maak de pipeline aan: **Pipelines > New pipeline > Azure Repos Git >** jouw repository **> Existing Azure Pipelines YAML file**. Kies je branch en het pad `/pipelines/ci.yml`. Kies **Save** (via het pijltje naast Run), niet Run.
4. Geef de pipeline de naam `noordlijn-ci`: de drie puntjes rechtsboven, **Rename/move**.
5. Start de pipeline op je branch en lees de uitkomst.
6. Maak een pull request naar `main`, keur hem goed en rond hem af.
7. Maak de build verplicht: **Project settings > Repositories >** jouw repository **> Policies > Branch Policies > main > Build Validation > +**. Kies `noordlijn-ci`.

## Klaar als

- `noordlijn-ci` is groen op `main`.
- Een nieuwe pull request naar `main` start vanzelf een build.
- Je kunt van elke regel in je YAML zeggen wat hij doet.

## Vragen voor de review

- Wat beweerde je AI-assistent, en hoe heb je dat gecontroleerd?
- Is je eerste run rood? Lees wat er staat voordat je iets repareert.

## Loop je vast

Een werkende versie staat in `uitwerkingen/stap-1/ci.yml`. Het commando met `--stap` staat, met jouw namen ingevuld, in het overzicht dat `setup/start.sh` toonde. Met `--stap 1` zet het de pipeline en de build validation voor je klaar. Is je Cloud Shell-sessie verlopen, haal de scripts dan eerst opnieuw op; ook dat commando staat in het overzicht.
