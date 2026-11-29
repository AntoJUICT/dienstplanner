#!/usr/bin/env bash
# Controleert of je omgeving klaar is voor de dag. Wijzigt niets.
#
#   setup/preflight.sh --org https://dev.azure.com/<organisatie> --project <project> [--resourcegroep <naam>]
#
# Met --resourcegroep controleert het je rechten op die resourcegroep in plaats van op de hele subscription.
# Optioneel: FEED_URL (standaard de centrale feed) en LLM_ENDPOINT (standaard https://api.anthropic.com).
set -uo pipefail

ORG="" PROJECT="" RG=""
while [ $# -gt 0 ]; do
  case "$1" in
    --org) ORG="${2:?--org heeft een waarde nodig}"; shift 2 ;;
    --project) PROJECT="${2:?--project heeft een waarde nodig}"; shift 2 ;;
    --resourcegroep) RG="${2:?--resourcegroep heeft een waarde nodig}"; shift 2 ;;
    -h | --help) sed -n '2,8p' "$0" | sed 's/^# \{0,1\}//'; exit 0 ;;
    *) echo "Onbekende optie: $1" >&2; exit 2 ;;
  esac
done
[ -n "$ORG" ] && [ -n "$PROJECT" ] || { echo "Gebruik: preflight.sh --org <url> --project <naam>" >&2; exit 2; }

jq() { command jq "$@" | tr -d '\r'; }
FEED_URL="${FEED_URL:-https://feed-noordlijn.yellowmoss-762fc102.westeurope.azurecontainerapps.io/}"
LLM_ENDPOINT="${LLM_ENDPOINT:-https://api.anthropic.com}"
ORG_NAME="${ORG%/}"; ORG_NAME="${ORG_NAME##*/}"
RED=0
if [ -t 1 ]; then G=$'\e[32m'; R=$'\e[31m'; Y=$'\e[33m'; N=$'\e[0m'; else G="" R="" Y="" N=""; fi
ok() { printf '%s[GROEN]%s %s\n' "$G" "$N" "$1"; }
bad() { printf '%s[ROOD]%s  %s\n' "$R" "$N" "$1"; RED=$((RED + 1)); }
note() { printf '%s[LET OP]%s %s\n' "$Y" "$N" "$1"; }

# 1. Tools and login
if ! command -v jq >/dev/null; then bad "jq ontbreekt. Gebruik Azure Cloud Shell, daar zit het standaard in."; else ok "jq is beschikbaar."; fi
if ! command -v az >/dev/null; then
  bad "Azure CLI ontbreekt. Gebruik Azure Cloud Shell."
  echo; echo "Niet verder te controleren zonder Azure CLI."; exit 1
fi
if az extension show --name azure-devops >/dev/null 2>&1; then ok "Azure DevOps-extensie is geïnstalleerd."; else bad "Extensie ontbreekt. Draai: az extension add --name azure-devops"; fi

# 2. Project access and admin rights
PROJECT_JSON="$(az devops project show --project "$PROJECT" --org "$ORG" -o json 2>/dev/null || true)"
if [ -z "$PROJECT_JSON" ]; then
  bad "Project '$PROJECT' niet gevonden of geen toegang. Controleer --org, --project en of je bent ingelogd (az login)."
else
  PROJECT_ID="$(jq -r '.id' <<<"$PROJECT_JSON")"
  PROCESS="$(jq -r '.capabilities.processTemplate.templateName' <<<"$PROJECT_JSON")"
  ok "Project gevonden (procesmodel: $PROCESS)."
  case "$PROCESS" in Basic | Agile | Scrum) ;; *) bad "Procesmodel $PROCESS wordt niet ondersteund. Gebruik Basic, Agile of Scrum." ;; esac

  USER_NAME="$(az account show --query user.name -o tsv 2>/dev/null || true)"
  PERM="$(az devops security permission show --id 52d39943-cb85-4d7f-8fa8-c6baac873819 --subject "$USER_NAME" \
    --token "\$PROJECT:vstfs:///Classification/TeamProject/$PROJECT_ID" --org "$ORG" -o json 2>/dev/null |
    jq -r '[.[].acesDictionary[]?.resolvedPermissions[]? | select(.displayName == "Edit project-level information") | .effectivePermission] | first // "onbekend"')"
  if [ "$PERM" = "Allow" ] || [ "$PERM" = "Allow (inherited)" ]; then
    ok "Je hebt beheerrechten op het project."
  else
    bad "Geen beheerrechten gevonden (uitkomst: $PERM). Je moet Project Administrator zijn om pipelines, policies en rechten aan te maken."
  fi

  # 3. Parallel jobs
  USAGE="$(az rest --method get --resource 499b84ac-1321-427f-aa17-267ca6975798 \
    --url "https://dev.azure.com/$ORG_NAME/_apis/distributedtask/resourceusage?parallelismTag=Private&poolIsHosted=true&api-version=7.1-preview.2" -o json 2>/dev/null || true)"
  TOTAL="$(jq -r '.resourceLimit.totalCount // empty' <<<"${USAGE:-{\}}" 2>/dev/null)"
  if [ -n "$TOTAL" ] && [ "$TOTAL" -ge 1 ] 2>/dev/null; then
    ok "Parallel jobs beschikbaar: $TOTAL."
  else
    bad "Geen parallel jobs voor Microsoft-hosted agents gevonden. Vraag gratis parallelle jobs aan of koop er een (Organization settings > Parallel jobs)."
  fi
fi

# 4. Reachability
code_of() {
  local code
  code="$(curl -s -o /dev/null -m 10 -w '%{http_code}' "$1" 2>/dev/null)"
  echo "${code:-000}"
}
FEED_CODE="$(code_of "$FEED_URL")"
if [ "$FEED_CODE" != "000" ]; then ok "Pakketfeed bereikbaar ($FEED_URL, HTTP $FEED_CODE)."; else bad "Pakketfeed niet bereikbaar ($FEED_URL). Controleer je netwerk of vraag de begeleider om de feed-URL."; fi
LLM_CODE="$(code_of "$LLM_ENDPOINT")"
if [ "$LLM_CODE" != "000" ]; then ok "LLM-endpoint bereikbaar ($LLM_ENDPOINT, HTTP $LLM_CODE)."; else bad "LLM-endpoint niet bereikbaar ($LLM_ENDPOINT). Controleer je netwerk of proxy."; fi

# 5. Azure, for the rollout later in the day
ACCOUNT="$(az account show -o json 2>/dev/null || true)"
if [ -z "$ACCOUNT" ] || [ "$(jq -r '.state // ""' <<<"$ACCOUNT")" != "Enabled" ]; then
  bad "Geen actieve Azure-subscription gevonden. Log in met az login en kies een subscription met az account set."
else
  SUB_ID="$(jq -r '.id' <<<"$ACCOUNT")"
  ok "Azure-subscription: $(jq -r '.name' <<<"$ACCOUNT")."

  SCOPE="/subscriptions/$SUB_ID"; WAAR="de subscription"
  if [ -n "$RG" ]; then SCOPE="$SCOPE/resourceGroups/$RG"; WAAR="resourcegroep $RG"; fi
  ME="$(az ad signed-in-user show -o json 2>/dev/null | jq -r '.id // empty' 2>/dev/null || true)"
  ME="${ME:-$(jq -r '.user.name' <<<"$ACCOUNT")}"
  ROLES="$(az role assignment list --assignee "$ME" --scope "$SCOPE" --include-inherited --include-groups -o json 2>/dev/null |
    jq -r '[.[].roleDefinitionName] | unique | join(", ")' 2>/dev/null || true)"
  has() { grep -qE "(^|, )$1(, |\$)" <<<"$ROLES"; }
  if has "Owner"; then
    ok "Je bent Owner op $WAAR: je kunt resources maken en een service connection aanmaken."
  elif has "Contributor" && has "User Access Administrator"; then
    ok "Je bent Contributor en User Access Administrator op $WAAR: genoeg voor resources en een service connection."
  elif has "Contributor"; then
    bad "Je bent Contributor op $WAAR. Je kunt resources maken, maar geen service connection: daarvoor moet je ook Owner of User Access Administrator zijn."
  elif [ -z "$ROLES" ]; then
    bad "Op $WAAR is geen rol voor jou gevonden. Vraag Owner op een resourcegroep, of geef die op met --resourcegroep."
  else
    bad "Je rollen op $WAAR ($ROLES) zijn niet genoeg. Nodig: Owner, of Contributor met User Access Administrator, voor resources en een service connection."
  fi

  for provider in Microsoft.App Microsoft.ContainerRegistry; do
    STATE="$(az provider show --namespace "$provider" -o json 2>/dev/null | jq -r '.registrationState // "onbekend"' 2>/dev/null || echo onbekend)"
    if [ "$STATE" = "Registered" ]; then
      ok "Resource provider $provider is geregistreerd."
    else
      note "Resource provider $provider is nog niet geregistreerd. setup/azure-voorbereiden.sh doet dat voor je."
    fi
  done
fi

DESCRIPTOR="$(az rest --method get --resource 499b84ac-1321-427f-aa17-267ca6975798 \
  --url "https://dev.azure.com/$ORG_NAME/_apis/connectionData?api-version=7.1-preview.1" -o json 2>/dev/null |
  jq -r '.authenticatedUser.subjectDescriptor // ""' 2>/dev/null || true)"
case "$DESCRIPTOR" in
  aad.*) ok "De organisatie is gekoppeld aan Microsoft Entra ID." ;;
  *) note "De organisatie lijkt niet gekoppeld aan Microsoft Entra ID. De knop voor meldingen in de app gebruikt dan het vangnet (een pipeline)." ;;
esac
echo "         Of je een app-registratie mag maken, is vooraf niet te controleren. Dat blijkt bij het aanmaken van de service connection."

echo
if [ "$RED" -eq 0 ]; then echo "Alles groen. Je kunt de repository importeren en setup/setup.sh draaien."; else echo "$RED punt(en) rood. Los die op voor je verder gaat."; exit 1; fi
