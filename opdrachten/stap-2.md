# Stap 2: een agent die de afhankelijkheden naloopt

## Doel

Na deze stap kun je een agent op een work item zetten. Hij loopt de pakketten, de feeds en de lockfiles na en zet zijn bevindingen op het work item. Jij bepaalt daarna wat eerst moet.

## Wat staat klaar

- `agents/run.sh`: het script dat het work item ophaalt, de agent start en het rapport terugzet. Lees het; het is korter dan je denkt.
- `agents/prompts/audit.md`: de opdracht voor deze rol.
- De variable group `noordlijn-agents` met de secret `LLM_API_KEY`. Die heb je bij de voorbereiding ingevuld.
- Op het bord: meldingen met de tag `cve`.

## Wat je bouwt

Het bestand `pipelines/audit.yml` en de pipeline `noordlijn-audit`. De pipeline is klein. Hij moet:

- nooit vanzelf starten (`trigger: none`, `pr: none`);
- een parameter `workItemId` hebben;
- de variable group `noordlijn-agents` gebruiken;
- de repository ophalen met `persistCredentials: true` en `fetchDepth: 0`;
- de agent installeren: `npm install -g @anthropic-ai/claude-code`;
- `bash agents/run.sh audit <het work item>` draaien, met twee omgevingsvariabelen: `SYSTEM_ACCESSTOKEN` (uit `$(System.AccessToken)`) en `LLM_API_KEY` (uit `$(LLM_API_KEY)`).

Een secret komt niet vanzelf in een script terecht. Je moet hem onder `env:` doorgeven.

## Zo doe je het

1. Voeg `pipelines/audit.yml` toe op een branch en breng hem via een pull request naar `main`.
2. Maak de pipeline aan zoals in stap 1 en noem hem `noordlijn-audit`.
3. Start hem met het nummer van een melding met de tag `cve`.
4. Lees het rapport dat als opmerking op het work item verschijnt.
5. Maak je eigen volgorde van wat eerst moet. Leg die naast die van de agent.
6. Kijk ook zelf: welke pakketten gebruikt de applicatie, en waar komen ze vandaan?

## Klaar als

- De agent heeft een rapport op een work item gezet.
- Je hebt een eigen volgorde, en je kunt zeggen waar die afwijkt van die van de agent.
- Je weet welk commando de agent mocht draaien en welk niet, en waar dat is vastgelegd.

## Vragen voor de review

- Wat beweerde de agent, en hoe heb je dat gecontroleerd?
- Wat staat bij jou bovenaan, en waarom?
- Wat parkeer je, en met welke onderbouwing?

## Loop je vast

Een werkende versie staat in `uitwerkingen/stap-2/audit.yml`. Met `--stap 2` zet `setup/setup.sh` hem voor je klaar. Stopt de run met een melding over de sleutel, controleer dan de secret in **Pipelines > Library**.
