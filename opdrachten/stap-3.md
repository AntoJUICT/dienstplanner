# Stap 3: eerst bewijzen

## Doel

Na deze stap laat je een agent een melding bewijzen of weerleggen voordat iemand code aanraakt. Een tweede agent loopt de applicatie door zoals een gebruiker dat doet.

## Wat staat klaar

- `agents/prompts/reproduceer.md` en `agents/prompts/testplan.md`.
- `docker-compose.yml`: hiermee start een agent de applicatie binnen de pipeline-run.
- Onder **Werking** in de README staat hoe de applicatie hoort te werken. Dat is de maatstaf.
- Op het bord: meldingen met de tag `bug`. Sommige zijn precies, sommige vaag.

## Wat je bouwt

Twee pipelines, met dezelfde opbouw als die van stap 2:

| Bestand | Naam | Roept aan |
|---|---|---|
| `pipelines/reproduceer.yml` | `noordlijn-reproduceer` | `bash agents/run.sh reproduceer <het work item>` |
| `pipelines/testplan.yml` | `noordlijn-testplan` | `bash agents/run.sh testplan <het work item>` |

## Zo doe je het

1. Voeg beide bestanden toe via een pull request en maak de twee pipelines aan.
2. Start `noordlijn-reproduceer` op een melding met de tag `bug`.
3. Lees het rapport. Er zijn drie uitkomsten mogelijk: gereproduceerd, niet gereproduceerd, of geen fout omdat het gedrag klopt met de README.
4. Controleer het bewijs zelf. Kloppen de stappen? Wijst de agent een oorzaak aan met bestand en regel?
5. Schrijf een testplan in het veld **Repro Steps** van het work item: genummerde stappen in de web-app, elk met het resultaat dat je verwacht. De testplan-agent verzint zelf geen stappen; zonder plan voert hij niets uit.
6. Start `noordlijn-testplan` op hetzelfde work item en vergelijk wat beide agents melden. Faalt een stap, ga dan na of de app of je plan niet klopt.
7. Doe dit voor een tweede melding, bij voorkeur een vage.

## Klaar als

- Minstens één melding is gereproduceerd, met een oorzaak op het work item.
- Je hebt bij één rapport iets gevonden wat je niet zomaar zou overnemen.
- Je kunt uitleggen waarom deze twee rollen geen bestanden mogen wijzigen, en wat er gebeurt als ze het toch doen.

## Vragen voor de review

- Is het echt een fout? Hoe weet je dat?
- Waar kan dezelfde oorzaak nog meer voorkomen?
- Zei de agent ergens nee? Was dat terecht?

## Loop je vast

- Kom je er niet uit, vraag het dan aan de begeleider.
