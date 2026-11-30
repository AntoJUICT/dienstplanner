# Dienstplanner

Planningsapplicatie voor installatie- en koeltechnische bedrijven. Casusbeschrijving volgt.

## Werking

- Een opdracht moet eindigen na de starttijd. Een opdracht die eerder eindigt dan hij begint, wordt geweigerd.
- Een opdracht wordt maximaal één keer gefactureerd.
- Op een factuur wordt 21% BTW berekend over het nettototaal en afgerond op hele centen.
- De weekplanning toont opdrachten op de dag waarop ze in Nederland beginnen.
- Gebruikers zien alleen gegevens van hun eigen organisatie.

## Aan de slag

Vooraf heb je een eigen Azure DevOps-organisatie die aan je Azure-abonnement is gekoppeld (Organization settings > Billing). Zonder die koppeling draait er geen pipeline.

Open Azure Cloud Shell (bash), ingelogd met hetzelfde account als in Azure DevOps, en draai:

```bash
git clone https://github.com/AntoJUICT/dienstplanner.git
cd dienstplanner
bash setup/start.sh --org https://dev.azure.com/<organisatie>
```

Het script zet in één keer alles klaar. Wat er al is, laat het staan; een tweede keer draaien is onschadelijk.

1. Het installeert de Azure DevOps-extensie als die ontbreekt.
2. Het maakt het project `dienstplanner` aan, met het procesmodel Agile.
3. Het importeert deze repository in dat project.
4. Het maakt de work items, de regel op `main` (wijzigen kan alleen via een pull request met een goedkeuring) en de variable group `noordlijn-agents` aan.
5. Het zet in Azure de resourcegroep `rg-dienstplanner` en de omgeving voor de uitrol klaar. Dat duurt een kwartier tot twintig minuten, maar je hoeft er niet op te wachten.

Aan het eind staat een overzicht van je namen en van de commando's die je later nodig hebt, met jouw namen al ingevuld. Daarna doe je zelf nog twee dingen:

- Vul in **Pipelines > Library > noordlijn-agents** de secret `LLM_API_KEY` in.
- Begin bij `opdrachten/stap-1.md`. De rest van de dag werk je in de browser; lokaal installeren is optioneel.

Wil je andere namen, bijvoorbeeld een resourcegroep die je van je IT-afdeling hebt gekregen? Geef ze mee met `--project`, `--resourcegroep` en `--naam`. Met `--zonder-azure` slaat het script stap 5 over.

Controleren zonder iets te wijzigen kan met `bash setup/preflight.sh --org https://dev.azure.com/<organisatie> --project dienstplanner --resourcegroep rg-dienstplanner`. Rood los je eerst op. Een gele regel lees je en loop je zelf na.

Cloud Shell sluit een sessie na een tijd zonder activiteit, en een nieuwe sessie begint vaak leeg. Is de map `dienstplanner` weg, haal hem dan opnieuw op met de eerste twee regels hierboven. Wat in Azure DevOps en Azure staat, blijft gewoon staan. Bewaar het overzicht van het script in een notitie.

Liever stap voor stap? `setup/setup.sh` en `setup/azure-voorbereiden.sh` doen stap 4 en 5 los; bovenin elk script staat hoe je het aanroept.

Pipelines maakt het script niet: die bouw je vandaag zelf, stap voor stap, in de map `pipelines/`. In `pipelines/README.md` staat welke namen ze krijgen.

Loop je vast in een stap? In `uitwerkingen/stap-N/` staat een werkende versie. Met `bash setup/setup.sh ... --stap N` zet het script de pipelines tot en met stap N voor je klaar; wat je zelf al hebt aangemaakt, blijft zoals het is.

Met `--opruimen` verwijdert het script weer alles wat het in Azure DevOps heeft aangemaakt. Wil je werken met een eigen agent in plaats van Claude Code? Voeg dan in de variable group een variabele `AGENT_CMD` toe met een commando dat de opdracht van stdin leest en het rapport naar stdout schrijft.

## Lokaal draaien

```bash
docker compose up -d --wait   # web op http://localhost:8081
dotnet test tests
npm --prefix apps/web test
```

Inloggen kan met `planner@devries.example` (wachtwoord `nep-wachtwoord-1`) of `planner@koeltechniek-oost.example` (wachtwoord `nep-wachtwoord-2`). Alle gegevens zijn verzonnen.
