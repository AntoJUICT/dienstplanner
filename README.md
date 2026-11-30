# Dienstplanner

Planningsapplicatie voor installatie- en koeltechnische bedrijven. Casusbeschrijving volgt.

## Werking

- Een opdracht moet eindigen na de starttijd. Een opdracht die eerder eindigt dan hij begint, wordt geweigerd.
- Een opdracht wordt maximaal één keer gefactureerd.
- Op een factuur wordt 21% BTW berekend over het nettototaal en afgerond op hele centen.
- De weekplanning toont opdrachten op de dag waarop ze in Nederland beginnen.
- Gebruikers zien alleen gegevens van hun eigen organisatie.

## Aan de slag

Open Azure Cloud Shell (bash), ingelogd met hetzelfde account als in Azure DevOps, en haal de scripts op:

```bash
az extension add --name azure-devops
git clone https://github.com/AntoJUICT/dienstplanner.git
cd dienstplanner
```

1. Maak een leeg project in je Azure DevOps-organisatie, met het procesmodel **Agile** (bij het aanmaken onder Advanced), en controleer je omgeving. Dit wijzigt niets:
   `bash setup/preflight.sh --org https://dev.azure.com/<organisatie> --project <project> --resourcegroep <resourcegroep>`
   Rood los je eerst op. Een gele regel lees je en loop je zelf na.
2. Importeer deze repository in je project via **Repos > Import repository**.
3. Zet het project klaar:
   `bash setup/setup.sh --org https://dev.azure.com/<organisatie> --project <project> --repo <repository>`
   Dit maakt de work items, de regel op `main` (wijzigen kan alleen via een pull request met een goedkeuring) en de variable group `noordlijn-agents` aan. Een tweede keer draaien verandert niets.
4. Vul in **Pipelines > Library > noordlijn-agents** de secret `LLM_API_KEY` in.
5. Zet alvast klaar wat de uitrol later nodig heeft. Dat duurt een kwartier tot twintig minuten, maar je hoeft er niet op te wachten:
   `bash setup/azure-voorbereiden.sh --resourcegroep <resourcegroep> --naam <kort achtervoegsel>`
   Heb je dit vooraf al gedaan, draai het dan opnieuw met dezelfde namen: dat is onschadelijk en dan is het meteen klaar.
6. Begin bij `opdrachten/stap-1.md`. De rest van de dag werk je in de browser; lokaal installeren is optioneel.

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
