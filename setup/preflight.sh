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
RED=0 UNSURE=0
if [ -t 1 ]; then G=$'\e[32m'; R=$'\e[31m'; Y=$'\e[33m'; N=$'\e[0m'; else G="" R="" Y="" N=""; fi
ok() { printf '%s[GROEN]%s %s\n' "$G" "$N" "$1"; }
bad() { printf '%s[ROOD]%s  %s\n' "$R" "$N" "$1"; RED=$((RED + 1)); }
note() { printf '%s[LET OP]%s %s\n' "$Y" "$N" "$1"; }
# Een controle die om een reden buiten het project niet kon draaien: geen rood, wel zichtbaar in de afsluiting.
unsure() { note "$1"; UNSURE=$((UNSURE + 1)); }
# Through the extension, not az rest: the extension's sign-in also works for a personal Microsoft account.
# Prints the answer; when there is none, prints the error text instead, so the caller can tell why.
devops_invoke() {
  local out err
  err="$(mktemp)"
  out="$(az devops invoke --org "$ORG" --api-version 7.1-preview -o json "$@" 2>"$err" | tr -d '[:cntrl:]')"
  if [ -n "$out" ]; then printf '%s' "$out"; else tr -d '[:cntrl:]' <"$err"; fi
  rm -f "$err"
}
unknown_identity() { grep -q 'not been materialized' <<<"$1"; }
IDENTITY_HINT="Azure DevOps kent de identiteit van Cloud Shell nog niet. Open $ORG in je browser, log in met hetzelfde account als in Cloud Shell en draai dit script opnieuw."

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
  case "$PROCESS" in
    Agile) ;;
    Basic | Scrum) note "Het project gebruikt het procesmodel $PROCESS. De dag is getest met Agile. Maak bij voorkeur een nieuw project aan en kies onder Advanced het procesmodel Agile." ;;
    *) bad "Procesmodel $PROCESS wordt niet ondersteund. Maak een nieuw project aan met het procesmodel Agile." ;;
  esac

  # Ben je Project Administrator? Kijk of je in die groep van het project staat.
  # Een persoonlijk Microsoft-account heet in az "live.com#naam@gmail.com"; Azure DevOps kent "naam@gmail.com".
  IK="$(az account show -o json 2>/dev/null | jq -r '.user.name // ""' 2>/dev/null | tr -d '[:space:]' || true)"
  IK="${IK#*#}"
  GROEP="$(az devops security group list --org "$ORG" --project "$PROJECT" --scope project \
    --query "graphGroups[?displayName=='Project Administrators'].descriptor" -o tsv 2>/dev/null | tr -d '\r' | head -n 1 || true)"
  LEDEN=""
  if [ -n "$GROEP" ]; then
    LEDEN="$(az devops security group membership list --org "$ORG" --id "$GROEP" --relationship members -o json 2>/dev/null || true)"
  fi
  if [ -n "$IK" ] && jq -e --arg ik "$IK" '[.[] | (.mailAddress // ""), (.principalName // "") | ascii_downcase] | index($ik | ascii_downcase) != null' <<<"${LEDEN:-{\}}" >/dev/null 2>&1; then
    ok "Je bent Project Administrator van $PROJECT."
  else
    unsure "Beheerrechten niet vast te stellen: ${IK:-je account} staat niet rechtstreeks in de groep Project Administrators van $PROJECT. Heb je het project zelf aangemaakt, of ben je eigenaar van de organisatie, dan is het goed. Kijk anders onder Project settings > Permissions > Project Administrators."
  fi

  # 3. Parallel jobs
  USAGE="$(devops_invoke --area distributedtask --resource resourceusage --query-parameters parallelismTag=Private poolIsHosted=true)"
  if unknown_identity "$USAGE"; then
    unsure "Parallel jobs niet vast te stellen. $IDENTITY_HINT"
  else
    TOTAL="$(jq -r '.resourceLimit.totalCount // empty' <<<"$USAGE" 2>/dev/null)"
    MINUTES="$(jq -r '.resourceLimit.totalMinutes // empty' <<<"$USAGE" 2>/dev/null)"
    if { [ -n "$TOTAL" ] && [ "$TOTAL" -ge 1 ]; } 2>/dev/null || { [ -n "$MINUTES" ] && [ "$MINUTES" -ge 1 ]; } 2>/dev/null; then
      ok "Parallel jobs voor Microsoft-hosted agents beschikbaar${TOTAL:+: $TOTAL}."
    elif [ -n "$TOTAL$MINUTES" ]; then
      bad "Je organisatie heeft geen gratis parallel jobs voor Microsoft-hosted agents. Koppel een Azure-subscription: Organization settings > Billing > Set up billing. Daarna kan het even duren voordat de jobs actief zijn; controleer dat onder Organization settings > Parallel jobs."
    else
      unsure "Parallel jobs niet vast te stellen. Kijk onder Organization settings > Parallel jobs: bij Microsoft-hosted (private projects) moet minstens 1 job of 1800 minuten staan. Het zeker weten kan door een pipeline met één regel (echo hallo) te starten."
    fi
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
  if [ -n "$RG" ]; then
    if [ "$(az group exists --name "$RG" -o tsv 2>/dev/null | tr -d '[:space:]')" = "true" ]; then
      SCOPE="$SCOPE/resourceGroups/$RG"; WAAR="resourcegroep $RG"
    else
      note "Resourcegroep $RG bestaat nog niet. Je rechten zijn daarom op de hele subscription gecontroleerd. Maak de groep aan in de portal, of laat setup/azure-voorbereiden.sh dat doen."
    fi
  fi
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

# Is de organisatie aan Microsoft Entra ID gekoppeld? Dan komen haar gebruikers uit Entra (origin aad).
HERKOMST="$(devops_invoke --area graph --resource users | jq -r '[.value[]?.origin // empty] | unique | join(" ")' 2>/dev/null || true)"
case " $HERKOMST " in
  *" aad "*) ok "De organisatie is gekoppeld aan Microsoft Entra ID." ;;
  *" msa "*) note "De organisatie is niet gekoppeld aan Microsoft Entra ID. Dat is geen probleem: de knop voor meldingen in de app gebruikt dan het vangnet (een pipeline)." ;;
  *) unsure "Niet vast te stellen of de organisatie aan Microsoft Entra ID is gekoppeld. Zie Organization settings > Microsoft Entra. Zonder koppeling gebruikt de knop voor meldingen in de app het vangnet (een pipeline)." ;;
esac
echo "         Of je een app-registratie mag maken, is vooraf niet te controleren. Dat blijkt bij het aanmaken van de service connection."

echo
if [ "$RED" -gt 0 ]; then echo "$RED punt(en) rood. Los die op voor je verder gaat."; exit 1; fi
if [ "$UNSURE" -gt 0 ]; then echo "Niets rood, maar $UNSURE controle(s) konden niet worden uitgevoerd (zie LET OP hierboven). Controleer die met de hand voor je verder gaat."; exit 0; fi
echo "Alles groen. Heb je setup/start.sh al gedraaid, dan is je omgeving klaar. Anders is dat de volgende stap."
