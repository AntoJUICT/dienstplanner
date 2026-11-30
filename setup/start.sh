#!/usr/bin/env bash
# Zet in één keer alles klaar om te beginnen. Draai dit in Azure Cloud Shell (bash), vanuit de map van de repository.
#
#   setup/start.sh --org https://dev.azure.com/<organisatie>
#                  [--project dienstplanner] [--resourcegroep rg-dienstplanner] [--naam <achtervoegsel>]
#                  [--locatie <regio>] [--zonder-azure]
#
# Het script doet achter elkaar:
#   1. de Azure DevOps-extensie installeren als die ontbreekt;
#   2. het project aanmaken met het procesmodel Agile, als het er nog niet is;
#   3. de repository importeren, als die nog leeg is;
#   4. setup/setup.sh draaien: work items, de regel op main, de variable group;
#   5. setup/azure-voorbereiden.sh draaien: resourcegroep en de omgeving voor de uitrol.
# Wat er al is, blijft staan: een tweede keer draaien is onschadelijk.
#
#   --naam           achtervoegsel voor jouw omgeving in Azure. Laat je het weg, dan leidt het script er een af
#                    uit de naam van je organisatie. Die is voor iedereen anders en elke keer hetzelfde.
#   --zonder-azure   sla stap 5 over, bijvoorbeeld als je Azure-abonnement nog niet klaar is
#
# Zelf doe je vooraf: een organisatie aanmaken en die aan je Azure-abonnement koppelen (Organization settings > Billing).
# Zelf doe je daarna: je sleutel invullen in de variable group. Het script vertelt aan het eind waar.
set -euo pipefail

HERE="$(cd "$(dirname "$0")" && pwd)"
BRON="${DIENSTPLANNER_BRON:-https://github.com/AntoJUICT/dienstplanner.git}"
ORG="" PROJECT="dienstplanner" RG="rg-dienstplanner" NAAM="" LOCATIE="" AZURE=1
while [ $# -gt 0 ]; do
  case "$1" in
    --org) ORG="${2:?--org heeft een waarde nodig}"; shift 2 ;;
    --project) PROJECT="${2:?--project heeft een waarde nodig}"; shift 2 ;;
    --resourcegroep) RG="${2:?--resourcegroep heeft een waarde nodig}"; shift 2 ;;
    --naam) NAAM="${2:?--naam heeft een waarde nodig}"; shift 2 ;;
    --locatie) LOCATIE="${2:?--locatie heeft een waarde nodig}"; shift 2 ;;
    --zonder-azure) AZURE=0; shift ;;
    -h | --help) sed -n '2,21p' "$0" | sed 's/^# \{0,1\}//'; exit 0 ;;
    *) echo "Onbekende optie: $1" >&2; exit 2 ;;
  esac
done
[ -n "$ORG" ] || { echo "Gebruik: start.sh --org https://dev.azure.com/<organisatie>" >&2; exit 2; }
[[ "$ORG" =~ ^https://dev\.azure\.com/[A-Za-z0-9][A-Za-z0-9-]*/?$ ]] || {
  echo "--org verwacht het adres van je organisatie, bijvoorbeeld https://dev.azure.com/jenaam-inspiratiedag. Kreeg: $ORG" >&2; exit 2; }
[[ "$PROJECT" =~ ^[A-Za-z0-9][A-Za-z0-9._-]{0,62}$ ]] || {
  echo "--project mag alleen letters, cijfers, punten, streepjes en underscores bevatten, zonder spaties. Kreeg: $PROJECT" >&2; exit 2; }

ORG="${ORG%/}"
ORG_NAME="${ORG##*/}"
if [ -z "$NAAM" ]; then
  # At most 6 characters of the organisation name plus 5 of its hash: unique per organisation, stable across runs.
  KORT="$(printf '%s' "$ORG_NAME" | tr 'A-Z' 'a-z' | tr -cd 'a-z0-9' | cut -c1-6)"
  HASH="$(printf '%s' "$ORG_NAME" | tr 'A-Z' 'a-z' | sha1sum | cut -c1-5)"
  NAAM="$KORT$HASH"
fi
[[ "$NAAM" =~ ^[a-z0-9]{3,12}$ ]] || { echo "--naam moet 3 tot 12 kleine letters of cijfers zijn. Kreeg: $NAAM" >&2; exit 2; }

jq() { command jq "$@" | tr -d '\r'; }
stap() { printf '\n== %s\n' "$1"; }

stap "1. Azure DevOps-extensie"
if az extension show --name azure-devops >/dev/null 2>&1; then
  echo "De extensie is er al."
else
  az extension add --name azure-devops --yes
  echo "De extensie is geïnstalleerd."
fi

stap "2. Project $PROJECT"
PROJECT_JSON="$(az devops project show --project "$PROJECT" --org "$ORG" -o json 2>/dev/null || true)"
if [ -z "$PROJECT_JSON" ] || [ "$(jq -r '.id // empty' <<<"$PROJECT_JSON" 2>/dev/null)" = "" ]; then
  az devops project create --name "$PROJECT" --process Agile --source-control git --visibility private --org "$ORG" -o none
  echo "Project $PROJECT aangemaakt met het procesmodel Agile."
else
  PROCESS="$(jq -r '.capabilities.processTemplate.templateName // "onbekend"' <<<"$PROJECT_JSON")"
  if [ "$PROCESS" != "Agile" ]; then
    echo "Het project $PROJECT bestaat al, met het procesmodel $PROCESS. De dag is gebouwd op Agile." >&2
    echo "Kies een andere naam met --project, dan maakt het script een nieuw project aan." >&2
    exit 1
  fi
  echo "Project $PROJECT bestaat al (procesmodel Agile)."
fi

stap "3. Repository $PROJECT"
REPO_JSON="$(az repos show --repository "$PROJECT" --org "$ORG" --project "$PROJECT" -o json)"
if [ "$(jq -r '.defaultBranch // empty' <<<"$REPO_JSON")" = "" ]; then
  az repos import create --git-source-url "$BRON" --repository "$PROJECT" --org "$ORG" --project "$PROJECT" -o none
  echo "De repository is geïmporteerd uit $BRON."
else
  echo "De repository bevat al bestanden. Importeren overgeslagen."
fi

stap "4. Work items, de regel op main en de variable group"
SETUP_UITKOMST="klaar"
if ! bash "$HERE/setup.sh" --org "$ORG" --project "$PROJECT" --repo "$PROJECT"; then
  SETUP_UITKOMST="NIET KLAAR. Lees de melding hierboven en los die op voor je begint."
fi

AZURE_UITKOMST="overgeslagen (--zonder-azure)"
if [ "$AZURE" -eq 1 ]; then
  stap "5. Azure: resourcegroep $RG en de omgeving voor de uitrol"
  REGIO=()
  if [ -n "$LOCATIE" ]; then REGIO=(--locatie "$LOCATIE"); fi
  if bash "$HERE/azure-voorbereiden.sh" --resourcegroep "$RG" --naam "$NAAM" ${REGIO[@]+"${REGIO[@]}"}; then
    AZURE_UITKOMST="gestart; het aanmaken duurt een kwartier tot twintig minuten"
  else
    AZURE_UITKOMST="NIET GELUKT. Lees de melding hierboven. De rest staat klaar; draai dit script later opnieuw."
  fi
fi

NAMEN="$HOME/dienstplanner-namen.txt"
{
  echo "Organisatie    $ORG"
  echo "Project        $PROJECT"
  echo "Repository     $PROJECT"
  echo "RESOURCEGROEP  $RG"
  echo "NAAM           $NAAM"
} > "$NAMEN" 2>/dev/null || NAMEN=""

stap "Klaar"
echo "Organisatie    $ORG"
echo "Project        $PROJECT"
echo "Repository     $PROJECT"
echo "RESOURCEGROEP  $RG"
echo "NAAM           $NAAM"
echo "Azure DevOps   $SETUP_UITKOMST"
echo "Azure          $AZURE_UITKOMST"
[ -n "$NAMEN" ] && echo "Deze namen staan ook in $NAMEN."
echo
echo "Nu zelf doen:"
echo "  1. Vul je sleutel in: $ORG/$PROJECT/_library?itemType=VariableGroups > noordlijn-agents > LLM_API_KEY."
echo "  2. Controleer je parallel jobs: Organization settings > Pipelines > Parallel jobs. Bij Microsoft-hosted moet 1 job of 1800 minuten staan."
echo "  3. Begin bij opdrachten/stap-1.md."
echo
echo "Commando's voor later, met jouw namen ingevuld:"
echo "  Vastgelopen in stap N:  bash setup/setup.sh --org $ORG --project $PROJECT --repo $PROJECT --stap N"
echo "  Stap 6, toegang app:    bash setup/identiteit.sh --org $ORG --project $PROJECT --resourcegroep $RG --naam $NAAM"
echo "  Alles controleren:      bash setup/preflight.sh --org $ORG --project $PROJECT --resourcegroep $RG"
echo "  Opruimen na afloop:     bash setup/setup.sh --org $ORG --project $PROJECT --repo $PROJECT --opruimen"
