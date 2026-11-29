# Stap 4: van bewijs naar een pull request

## Doel

Na deze stap schrijft een agent voor een bewezen probleem eerst een test die faalt en daarna de kleinste wijziging die het oplost. Het resultaat is een pull request. Jij reviewt en beslist.

## Wat staat klaar

- `agents/prompts/fix.md`. Lees de voorwaarde bovenaan.
- De rechten van de Build Service: een branch maken, een pull request openen, work items bijwerken. Regels omzeilen mag hij niet.
- De build validation uit stap 1. Elke pull request van de agent loopt daarlangs.

## Wat je bouwt

Het bestand `pipelines/fix.yml` en de pipeline `noordlijn-fix`, met dezelfde opbouw als de vorige. Hij roept `bash agents/run.sh fix <het work item>` aan.

## Zo doe je het

1. Voeg het bestand toe via een pull request en maak de pipeline aan.
2. Start `noordlijn-fix` op een melding waar in stap 3 een oorzaak op is gezet.
3. Start hem ook één keer op een melding zonder oorzaak. Wat doet de agent?
4. Open de pull request die de agent maakte. Lees het rapport en de wijziging.
5. Controleer de test: faalt hij zonder de wijziging? Dat staat in het rapport, maar ga het na.
6. Wacht op de build. Keur de pull request goed en rond hem af, of stuur hem terug met een reden.
7. Doe hetzelfde voor een melding met de tag `cve`. Werk je bij naar een nieuwere versie, lees dan wat er in die versie veranderde.

## Klaar als

- Minstens één pull request van een agent is door jou gereviewd en afgerond, met een groene build.
- Elke wijziging heeft een test die zonder de wijziging faalt.
- Niets is zonder jouw goedkeuring op `main` gekomen.

## Vragen voor de review

- Wat zou je niet laten mergen, en waarom?
- Loste de agent alleen de gemelde plek op, of het patroon?
- Is een groene build genoeg om te vertrouwen dat het klopt?

## Loop je vast

Een werkende versie staat in `uitwerkingen/stap-4/fix.yml`. Met `--stap 4` zet `setup/setup.sh` hem voor je klaar.
