#!/usr/bin/env bash
# Geeft de uitgerolde applicatie toegang tot je Azure DevOps-project, zodat de knop "Melding doen"
# zelf een work item kan maken. Draai dit in Azure Cloud Shell (bash), na de eerste uitrol.
#
#   setup/identiteit.sh --org https://dev.azure.com/<organisatie> --project <project> \
#                       --resourcegroep <naam> --naam <naam> [--toegang stakeholder|express]
#
# De applicatie heeft in Azure een eigen identiteit; er komt geen wachtwoord of token aan te pas.
# Het script voegt die identiteit toe aan je organisatie, als lid van de Contributors van het project.
# Voorwaarde: je organisatie is gekoppeld aan dezelfde Microsoft Entra-tenant als je subscription,
# en je mag gebruikers aan de organisatie toevoegen. Een tweede keer draaien is onschadelijk.
set -euo pipefail

ORG="" PROJECT="" RG="" NAAM="" TOEGANG="stakeholder"
while [ $# -gt 0 ]; do
  case "$1" in
    --org) ORG="${2:?--org heeft een waarde nodig}"; shift 2 ;;
    --project) PROJECT="${2:?--project heeft een waarde nodig}"; shift 2 ;;
    --resourcegroep) RG="${2:?--resourcegroep heeft een waarde nodig}"; shift 2 ;;
    --naam) NAAM="${2:?--naam heeft een waarde nodig}"; shift 2 ;;
    --toegang) TOEGANG="${2:?--toegang heeft een waarde nodig}"; shift 2 ;;
    -h | --help) sed -n '2,11p' "$0" | sed 's/^# \{0,1\}//'; exit 0 ;;
    *) echo "Onbekende optie: $1" >&2; exit 2 ;;
  esac
done
[ -n "$ORG" ] && [ -n "$PROJECT" ] && [ -n "$RG" ] && [ -n "$NAAM" ] || {
  echo "Gebruik: identiteit.sh --org <url> --project <naam> --resourcegroep <naam> --naam <naam>" >&2; exit 2; }
[[ "$NAAM" =~ ^[a-z0-9]{3,12}$ ]] || { echo "--naam moet 3 tot 12 kleine letters of cijfers zijn. Kreeg: $NAAM" >&2; exit 2; }
case "$TOEGANG" in stakeholder | express) ;; *) echo "--toegang verwacht stakeholder of express, kreeg: $TOEGANG" >&2; exit 2 ;; esac

jq() { command jq "$@" | tr -d '\r'; }
ORG_NAME="${ORG%/}"; ORG_NAME="${ORG_NAME##*/}"
APP="ca-dienstplanner-$NAAM"
# A new Cloud Shell session starts without the extension; installing it on demand would stop to ask a question.
if ! az extension show --name azure-devops >/dev/null 2>&1; then
  echo "Azure DevOps-extensie installeren..."
  az extension add --name azure-devops --yes
fi

PRINCIPAL="$(az resource show --resource-group "$RG" --name "$APP" --resource-type Microsoft.App/containerApps \
  --query identity.principalId -o tsv 2>/dev/null | tr -d '\r' || true)"
if [ -z "$PRINCIPAL" ]; then
  echo "De applicatie $APP is niet gevonden in resourcegroep $RG. Rol eerst uit (stap 5) en draai dit daarna opnieuw." >&2
  exit 1
fi
echo "Identiteit van $APP gevonden."

PROJECT_ID="$(az devops project show --project "$PROJECT" --org "$ORG" -o json | jq -r '.id')"
BODY="$(jq -cn --arg id "$PRINCIPAL" --arg level "$TOEGANG" --arg project "$PROJECT_ID" '{
  accessLevel: {accountLicenseType: $level},
  servicePrincipal: {origin: "aad", originId: $id, subjectKind: "servicePrincipal"},
  projectEntitlements: [{group: {groupType: "projectContributor"}, projectRef: {id: $project}}]}')"

RESULT="$(az rest --method post --resource 499b84ac-1321-427f-aa17-267ca6975798 \
  --url "https://vsaex.dev.azure.com/$ORG_NAME/_apis/serviceprincipalentitlements?api-version=7.1-preview.1" \
  --headers "Content-Type=application/json" --body "$BODY" -o json 2>/dev/null || true)"

if [ "$(jq -r '.isSuccess // false' <<<"${RESULT:-{\}}" 2>/dev/null)" = "true" ]; then
  echo "De identiteit is toegevoegd aan $ORG_NAME, met toegang tot het project $PROJECT."
  echo
  echo "Zet nu op de pipeline noordlijn-ci de variabele FEEDBACK_MODUS op identity en start de pipeline opnieuw."
  echo "Daarna maakt de knop \"Melding doen\" zelf een work item met de tag feedback."
else
  echo "Het toevoegen is niet gelukt." >&2
  echo "Mogelijke oorzaken: je organisatie is niet gekoppeld aan Microsoft Entra ID, de applicatie staat in een" >&2
  echo "andere tenant, of je mag geen gebruikers toevoegen." >&2
  echo "Met de hand: Organization settings > Users > Add users, zoek op $APP, kies het project en de groep Contributors." >&2
  echo "Lukt dat ook niet, gebruik dan de pipeline noordlijn-feedback. De rest van de stap blijft hetzelfde." >&2
  exit 1
fi
