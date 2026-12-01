# Stap 5: uitrollen naar je eigen Azure

## Doel

Na deze stap rolt een merge naar `main` de applicatie uit naar je eigen Azure. De applicatie is alleen bereikbaar vanaf het adres dat jij toestaat.

## Wat staat klaar

- `infra/registry.bicep`, `infra/omgeving.bicep` en `infra/main.bicep`: de beschrijving van wat er in Azure komt.
- `infra/deploy-stage.yml`: een stage die nog niet af is. Het eerste deel staat er, deel twee en drie zijn aan jou.
- `infra/controleer-variabelen.sh`: stopt de uitrol als een variabele ontbreekt of niet klopt.
- De resourcegroep en de omgeving die `setup/start.sh` bij de voorbereiding heeft aangemaakt. De namen staan in het overzicht van dat script, bij `RESOURCEGROEP` en `NAAM`.

## Wat je bouwt

1. Een service connection met de naam `azure-dienstplanner`. Die naam ligt vast.
2. Drie pipeline-variabelen op `noordlijn-ci`.
3. Een tweede stage in je `pipelines/ci.yml`, die na `Bouw` de applicatie uitrolt.

## Zo doe je het

1. Maak de service connection: **Project settings > Service connections > New service connection > Azure Resource Manager**. Kies **Workload identity federation (automatic)**, je subscription en je resourcegroep. Naam: `azure-dienstplanner`. Hiermee krijgt de pipeline een identiteit in Azure, zonder opgeslagen wachtwoord.
2. Zoek je publieke IP-adres op in de browser van je laptop. Niet in Cloud Shell: die zit op een ander adres.
3. Zet op `noordlijn-ci` de variabelen (**Edit > Variables**):

   | Variabele | Waarde |
   |---|---|
   | `RESOURCEGROEP` | `RESOURCEGROEP` uit het overzicht van `setup/start.sh` |
   | `NAAM` | `NAAM` uit hetzelfde overzicht |
   | `TOEGESTAAN_IP` | je publieke adres; meerdere adressen scheid je met een komma |

4. Geef je AI-assistent drie bestanden: je eigen `pipelines/ci.yml`, `infra/deploy-stage.yml` en `infra/main.bicep`. Vraag om één volledige `ci.yml` terug: jouw pipeline met daaronder de stage `Uitrol`, waarin deel twee en drie af zijn. Vraag er uitleg per regel bij.
5. Vervang de hele inhoud van `pipelines/ci.yml` door het antwoord. Controleer voor je opslaat dat `stages:` één keer voorkomt en dat je eigen stage `Bouw` ongewijzigd is.
6. Breng de wijziging via een pull request naar `main`. De uitrol draait alleen op `main`.
7. De eerste keer vraagt de run toestemming om de service connection te gebruiken. Geef die in het scherm van de run.
8. Open het adres dat de run aan het eind toont en log in met een van de gebruikers uit de README.

## Klaar als

- De applicatie draait op een adres in jouw Azure en je kunt inloggen.
- Vanaf een ander netwerk, bijvoorbeeld je telefoon op mobiel internet, krijg je geen toegang.
- Een nieuwe merge naar `main` rolt binnen een paar minuten opnieuw uit.

## Vragen voor de review

- Welke rechten heeft de pipeline in jouw Azure, en waar zie je dat?
- Wat gebeurt er als `TOEGESTAAN_IP` leeg is? Probeer het niet uit, lees het na.
- Wat stelde je AI-assistent voor dat je niet hebt overgenomen?

## Loop je vast

- Krijg je geen toegang tot je eigen applicatie, dan klopt het adres in `TOEGESTAAN_IP` niet. Pas de variabele aan en start de pipeline opnieuw.
- Lukt het aanmaken van de service connection niet in jouw omgeving, meld het dan. Werk deze stap mee met je buur.
- Kom je er niet uit, vraag het dan aan de begeleider.
