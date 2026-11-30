#!/usr/bin/env bash
# Zet het project in Azure DevOps klaar voor de dag. Draai dit in Azure Cloud Shell (bash)
# nadat de repository is geïmporteerd.
#
#   setup/setup.sh --org https://dev.azure.com/<organisatie> --project <project> [--repo <repo>]
#                  [--stap N] [--stand stap-N] [--opruimen]
#
# Zonder extra opties maakt het script de work items, de variable group, de regel op main en de rechten
# aan. Pipelines maak je zelf, stap voor stap. Het script is idempotent: een tweede run verandert niets.
# Alles wat het aanmaakt is te herkennen aan de tag "noordlijn-start" of de naam "noordlijn-*".
#
#   --stap N         zet ook de pipelines tot en met stap N klaar (1 t/m 6), vanuit uitwerkingen/.
#                    Een pipeline die je zelf al hebt aangemaakt, blijft zoals hij is.
#   --stand stap-N   zet de work items in de toestand die hoort bij het einde van stap N (1 t/m 6)
#   --opruimen       verwijdert alles wat dit script heeft aangemaakt
set -euo pipefail

HERE="$(cd "$(dirname "$0")" && pwd)"
ROOT="$(cd "$HERE/.." && pwd)"
ITEMS="$HERE/workitems.json"
SEED_TAG="noordlijn-start"
GROUP="noordlijn-agents"
PIPELINES=(ci audit reproduceer testplan fix dispatcher feedback)
SERVICE_CONNECTION="azure-dienstplanner"

ORG="" PROJECT="" REPO="" STAND="" STAP="" CLEANUP=0
while [ $# -gt 0 ]; do
  case "$1" in
    --org) ORG="${2:?--org heeft een waarde nodig}"; shift 2 ;;
    --project) PROJECT="${2:?--project heeft een waarde nodig}"; shift 2 ;;
    --repo) REPO="${2:?--repo heeft een waarde nodig}"; shift 2 ;;
    --stand) STAND="${2:?--stand heeft een waarde nodig}"; shift 2 ;;
    --stap) STAP="${2:?--stap heeft een waarde nodig}"; shift 2 ;;
    --opruimen) CLEANUP=1; shift ;;
    -h | --help) sed -n '2,15p' "$0" | sed 's/^# \{0,1\}//'; exit 0 ;;
    *) echo "Onbekende optie: $1" >&2; exit 2 ;;
  esac
done
[ -n "$ORG" ] && [ -n "$PROJECT" ] || { echo "Gebruik: setup.sh --org <url> --project <naam> [--repo <naam>] [--stap N] [--stand stap-N] [--opruimen]" >&2; exit 2; }
REPO="${REPO:-$PROJECT}"
if [ -n "$STAND" ] && ! [[ "$STAND" =~ ^stap-[1-6]$ ]]; then echo "--stand verwacht stap-1 t/m stap-6, kreeg: $STAND" >&2; exit 2; fi
if [ -n "$STAP" ] && ! [[ "$STAP" =~ ^[1-6]$ ]]; then echo "--stap verwacht een getal van 1 t/m 6, kreeg: $STAP" >&2; exit 2; fi

# A native jq.exe on Windows ends lines with CRLF; harmless elsewhere.
jq() { command jq "$@" | tr -d '\r'; }
export AZURE_CORE_ONLY_SHOW_ERRORS=true   # not as a leading flag: that hides extension commands on some az versions
AZ=(az)
# A new Cloud Shell session starts without the extension; installing it on demand would stop to ask a question.
if ! az extension show --name azure-devops >/dev/null 2>&1; then
  echo "Azure DevOps-extensie installeren..."
  az extension add --name azure-devops --yes
fi
OPT=(--org "$ORG" --project "$PROJECT")
log() { printf '%s\n' "$*"; }

# ---------------------------------------------------------------- basics
log "Project controleren..."
PROJECT_JSON="$("${AZ[@]}" devops project show --project "$PROJECT" --org "$ORG" -o json)"
PROJECT_ID="$(jq -r '.id' <<<"$PROJECT_JSON")"
PROCESS="$(jq -r '.capabilities.processTemplate.templateName' <<<"$PROJECT_JSON")"
REPO_JSON="$("${AZ[@]}" repos show --repository "$REPO" "${OPT[@]}" -o json)"
REPO_ID="$(jq -r '.id' <<<"$REPO_JSON")"
log "  procesmodel: $PROCESS, repository: $REPO"

# Work item type per process model and kind. Basic has no Bug type.
type_for() { # soort
  case "$PROCESS" in
    Basic) echo "Issue" ;;
    Scrum) case "$1" in feature) echo "Product Backlog Item" ;; *) echo "Bug" ;; esac ;;
    Agile) case "$1" in feature) echo "User Story" ;; *) echo "Bug" ;; esac ;;
    *) echo "Unsupported process model: $PROCESS" >&2; return 1 ;;
  esac
}
closed_state() { # soort
  case "$PROCESS" in
    Basic | Scrum) echo "Done" ;;
    Agile) echo "Closed" ;;
  esac
}

seeded_items() { # prints JSON list of existing seeded work items
  "${AZ[@]}" boards query "${OPT[@]}" -o json --wiql \
    "SELECT [System.Id],[System.Tags],[System.State] FROM WorkItems WHERE [System.TeamProject] = '$PROJECT' AND [System.Tags] CONTAINS '$SEED_TAG'"
}

# ---------------------------------------------------------------- cleanup
if [ "$CLEANUP" = 1 ]; then
  log "Opruimen..."
  for id in $(seeded_items | jq -r '.[].id'); do
    "${AZ[@]}" boards work-item delete --id "$id" --yes "${OPT[@]}" -o none
    log "  work item $id verwijderd"
  done
  for name in "${PIPELINES[@]}"; do
    pid="$("${AZ[@]}" pipelines list --name "noordlijn-$name" "${OPT[@]}" -o json | jq -r '.[0].id // empty')"
    if [ -n "$pid" ]; then "${AZ[@]}" pipelines delete --id "$pid" --yes "${OPT[@]}" -o none; log "  pipeline noordlijn-$name verwijderd"; fi
  done
  for pol in $("${AZ[@]}" repos policy list --branch main --repository-id "$REPO_ID" "${OPT[@]}" -o json |
    jq -r '.[] | select((.type.displayName == "Minimum number of reviewers") or (.type.displayName == "Build" and (.settings.displayName // "") == "noordlijn-validatie")) | .id'); do
    "${AZ[@]}" repos policy delete --id "$pol" --yes "${OPT[@]}" -o none
    log "  branch policy $pol verwijderd"
  done
  gid="$("${AZ[@]}" pipelines variable-group list --group-name "$GROUP" "${OPT[@]}" -o json | jq -r '.[0].id // empty')"
  if [ -n "$gid" ]; then "${AZ[@]}" pipelines variable-group delete --id "$gid" --yes "${OPT[@]}" -o none; log "  variable group $GROUP verwijderd"; fi
  log "De rechten van de Build Service zijn niet teruggedraaid; die zijn nodig om de pipelines te laten werken."
  log "In Azure is niets verwijderd. Heb je de app uitgerold, ruim dan zelf op:"
  log "  az group delete --name <jouw resourcegroep>      (alleen als de groep voor vandaag is gemaakt)"
  log "  de service connection $SERVICE_CONNECTION (Project settings > Service connections) en de app-registratie die erbij hoort"
  log "Klaar."
  exit 0
fi

# ---------------------------------------------------------------- work items
[ -f "$ITEMS" ] || { echo "workitems.json niet gevonden: $ITEMS" >&2; exit 1; }
log "Work items aanmaken..."
EXISTING_TAGS="$(seeded_items | jq -r '.[] | .fields["System.Tags"] // ""')"
COUNT=$(jq '.items | length' "$ITEMS")
for ((i = 0; i < COUNT; i++)); do
  key="$(jq -r ".items[$i].id" "$ITEMS")"
  if grep -q "noordlijn-$key" <<<"$EXISTING_TAGS"; then
    log "  $key bestaat al"
    continue
  fi
  soort="$(jq -r ".items[$i].soort" "$ITEMS")"
  titel="$(jq -r ".items[$i].titel" "$ITEMS")"
  beschrijving="$(jq -r ".items[$i].beschrijving" "$ITEMS")"
  type="$(type_for "$soort")"
  id="$("${AZ[@]}" boards work-item create --type "$type" --title "$titel" --description "$beschrijving" \
    --fields "System.Tags=$soort; $SEED_TAG; noordlijn-$key" "${OPT[@]}" -o json | jq -r '.id')"
  log "  $key aangemaakt als $type $id"
done

# --stand: set the state of each work item to match the end of that step.
if [ -n "$STAND" ]; then
  NA_STAP="${STAND#stap-}"
  log "Bord instellen op $STAND..."
  ALL="$(seeded_items)"
  for ((i = 0; i < COUNT; i++)); do
    key="$(jq -r ".items[$i].id" "$ITEMS")"
    soort="$(jq -r ".items[$i].soort" "$ITEMS")"
    klaar="$(jq -r ".items[$i].klaar_na_stap" "$ITEMS")"
    id="$(jq -r --arg k "noordlijn-$key" '.[] | select(.fields["System.Tags"] // "" | contains($k)) | .id' <<<"$ALL" | head -n 1)"
    [ -n "$id" ] || continue
    current="$(jq -r --arg k "noordlijn-$key" '.[] | select(.fields["System.Tags"] // "" | contains($k)) | .fields["System.State"] // ""' <<<"$ALL" | head -n 1)"
    if [ "$klaar" -le "$NA_STAP" ]; then want="$(closed_state "$soort")"; else want="__open__"; fi
    if [ "$want" = "__open__" ]; then
      if [ "$current" = "$(closed_state "$soort")" ]; then
        "${AZ[@]}" boards work-item update --id "$id" --state "$(case "$PROCESS" in Basic) echo "To Do" ;; Scrum) echo "New" ;; Agile) echo "New" ;; esac)" "${OPT[@]}" -o none
        log "  $key heropend"
      fi
    elif [ "$current" != "$want" ]; then
      "${AZ[@]}" boards work-item update --id "$id" --state "$want" "${OPT[@]}" -o none
      log "  $key afgerond"
    fi
  done
fi

# ---------------------------------------------------------------- variable group
log "Variable group..."
GID="$("${AZ[@]}" pipelines variable-group list --group-name "$GROUP" "${OPT[@]}" -o json | jq -r '.[0].id // empty')"
if [ -z "$GID" ]; then
  GID="$("${AZ[@]}" pipelines variable-group create --name "$GROUP" --authorize true --variables NOORDLIJN=1 "${OPT[@]}" -o json | jq -r '.id')"
  # The deelnemer fills in the real key. The placeholder makes an unconfigured run fail visibly.
  AZURE_DEVOPS_EXT_PIPELINE_VAR_LLM_API_KEY="VUL-HIER-JE-SLEUTEL-IN" \
    "${AZ[@]}" pipelines variable-group variable create --group-id "$GID" --name LLM_API_KEY --secret true "${OPT[@]}" -o none
  log "  $GROUP aangemaakt. Vul de secret LLM_API_KEY zelf in (Pipelines > Library)."
else
  log "  $GROUP bestaat al"
fi

# ---------------------------------------------------------------- branch policy on main
log "Regel op main..."
POLICIES="$("${AZ[@]}" repos policy list --branch main --repository-id "$REPO_ID" "${OPT[@]}" -o json)"
if jq -e '.[] | select(.type.displayName == "Minimum number of reviewers")' <<<"$POLICIES" >/dev/null; then
  log "  reviewers-policy bestaat al"
else
  # The creator's vote counts: most participants work alone. A pull request opened by an agent
  # comes from the Build Service, so the person approving it is still a second party.
  "${AZ[@]}" repos policy approver-count create --branch main --repository-id "$REPO_ID" --blocking true --enabled true \
    --minimum-approver-count 1 --creator-vote-counts true --allow-downvotes false --reset-on-source-push false "${OPT[@]}" -o none
  log "  wijzigen kan alleen via een pull request met minimaal 1 goedkeuring"
fi

# ---------------------------------------------------------------- pipelines (only with --stap N)
pipeline_id() { "${AZ[@]}" pipelines list --name "noordlijn-$1" "${OPT[@]}" -o json | jq -r '.[0].id // empty'; }
pipelines_for_step() {
  case "$1" in
    1) echo "ci" ;;
    2) echo "audit" ;;
    3) echo "reproduceer testplan" ;;
    4) echo "fix" ;;
    6) echo "dispatcher feedback" ;;
  esac
}
if [ -n "$STAP" ]; then
  log "Pipelines tot en met stap $STAP..."
  for ((s = 1; s <= STAP; s++)); do
    for name in $(pipelines_for_step "$s"); do
      if [ -z "$(pipeline_id "$name")" ]; then
        "${AZ[@]}" pipelines create --name "noordlijn-$name" --repository "$REPO" --repository-type tfsgit --branch main \
          --yml-path "uitwerkingen/stap-$s/$name.yml" --skip-first-run true "${OPT[@]}" -o none
        log "  noordlijn-$name aangemaakt (uitwerkingen/stap-$s/$name.yml)"
      else
        log "  noordlijn-$name bestaat al"
      fi
    done
  done
  CI_ID="$(pipeline_id ci)"

  if jq -e '.[] | select(.type.displayName == "Build" and (.settings.displayName // "") == "noordlijn-validatie")' <<<"$POLICIES" >/dev/null; then
    log "  build validation bestaat al"
  else
    "${AZ[@]}" repos policy build create --branch main --repository-id "$REPO_ID" --blocking true --enabled true \
      --build-definition-id "$CI_ID" --display-name "noordlijn-validatie" \
      --manual-queue-only false --queue-on-source-update-only true --valid-duration 720 "${OPT[@]}" -o none
    log "  build validation met noordlijn-ci"
  fi

  if [ "$STAP" -ge 5 ]; then
    # Only the worked-out pipeline of step 1 is moved on to the one with the rollout. A pipeline the participant made is left alone.
    CI_PATH="$("${AZ[@]}" pipelines show --id "$CI_ID" "${OPT[@]}" -o json | jq -r '.process.yamlFilename // ""')"
    CI_PATH="${CI_PATH#/}"
    if [ "$CI_PATH" = "uitwerkingen/stap-1/ci.yml" ]; then
      "${AZ[@]}" pipelines update --id "$CI_ID" --yml-path "uitwerkingen/stap-5/ci.yml" "${OPT[@]}" -o none
      log "  noordlijn-ci gebruikt nu uitwerkingen/stap-5/ci.yml (met de uitrol)"
    elif [ "$CI_PATH" != "uitwerkingen/stap-5/ci.yml" ]; then
      log "  noordlijn-ci gebruikt $CI_PATH; dat blijft zo. De uitrol staat uitgewerkt in uitwerkingen/stap-5/ci.yml."
    fi
    if "${AZ[@]}" devops service-endpoint list "${OPT[@]}" -o json | jq -e --arg n "$SERVICE_CONNECTION" '.[] | select(.name == $n)' >/dev/null; then
      log "  service connection $SERVICE_CONNECTION gevonden"
    else
      log "  LET OP: de service connection $SERVICE_CONNECTION ontbreekt. Zonder die verbinding kan de pipeline niet uitrollen."
      log "          Maak hem aan onder Project settings > Service connections > Azure Resource Manager (workload identity federation)."
    fi
    log "  Zet op noordlijn-ci de pipeline-variabelen RESOURCEGROEP, NAAM en TOEGESTAAN_IP (Pipelines > noordlijn-ci > Edit > Variables)."
  fi
fi

# ---------------------------------------------------------------- permissions for the Build Service
log "Rechten Build Service..."
GIT_NS="2e9eb7ed-3c0a-47d4-87c1-0ffdd275fd87"   # Git Repositories
CSS_NS="83e28ad4-2d72-4ceb-97b0-c7726d5502c3"   # Classification nodes (area paths)
BUILD_NS="33344d9c-fc72-4d6f-aba5-fa317101a7e9" # Build (pipelines)

bit_for() { # namespace-id action-name
  "${AZ[@]}" devops security permission namespace show --id "$1" --org "$ORG" -o json |
    jq -r --arg n "$2" '.[0].actions[] | select(.name == $n) | .bit' | head -n 1
}
ORG_NAME="${ORG%/}"; ORG_NAME="${ORG_NAME##*/}"
# Through the extension, not az rest: the extension's sign-in also works for a personal Microsoft account.
SERVICE_JSON="$("${AZ[@]}" devops invoke --area graph --resource users --query-parameters subjectTypes=svc \
  --api-version 7.1-preview --org "$ORG" -o json 2>/dev/null || true)"
SERVICE="$(jq -r --arg p "$PROJECT_ID" '.value[]? | select(.principalName == $p or .principalName == ("Build\\" + $p)) | .descriptor' \
  <<<"${SERVICE_JSON:-{\}}" 2>/dev/null | head -n 1 || true)"

RECHTEN_OK=1
if [ -z "$SERVICE" ]; then
  RECHTEN_OK=0
  log "  De Build Service van dit project is niet gevonden. De rechten zijn NIET gezet."
else
  GIT_BITS=0
  for action in GenericContribute CreateBranch PullRequestContribute; do
    bit="$(bit_for "$GIT_NS" "$action")"
    [ -n "$bit" ] && GIT_BITS=$((GIT_BITS + bit))
  done
  "${AZ[@]}" devops security permission update --id "$GIT_NS" --subject "$SERVICE" --token "repoV2/$PROJECT_ID/$REPO_ID" \
    --allow-bit "$GIT_BITS" --merge true --org "$ORG" -o none
  log "  Contribute, Create branch en Contribute to pull requests (repository)"

  AREA_ID="$("${AZ[@]}" devops invoke --area wit --resource classificationnodes --route-parameters project="$PROJECT" structureGroup=areas \
    --api-version 7.1 --org "$ORG" -o json | jq -r '.identifier')"
  WI_BIT="$(bit_for "$CSS_NS" WORK_ITEM_WRITE)"
  if [ -n "$WI_BIT" ] && [ -n "$AREA_ID" ]; then
    "${AZ[@]}" devops security permission update --id "$CSS_NS" --subject "$SERVICE" --token "vstfs:///Classification/Node/$AREA_ID" \
      --allow-bit "$WI_BIT" --merge true --org "$ORG" -o none
    log "  Work items bewerken"
  else
    log "  Recht 'work items bewerken' niet gevonden; controleer dit handmatig."
  fi

  # The dispatcher pipeline starts the agent pipelines, so the Build Service must be allowed to queue builds.
  Q_BIT="$(bit_for "$BUILD_NS" QueueBuilds)"
  if [ -n "$Q_BIT" ]; then
    "${AZ[@]}" devops security permission update --id "$BUILD_NS" --subject "$SERVICE" --token "$PROJECT_ID" \
      --allow-bit "$Q_BIT" --merge true --org "$ORG" -o none
    log "  Builds in de wachtrij zetten (voor de dispatcher)"
  else
    log "  Recht 'builds in de wachtrij zetten' niet gevonden; de dispatcher kan dan geen agents starten."
  fi
  # Deliberately not granted: Bypass policies when pushing / completing pull requests, Force push.
fi

if [ "$RECHTEN_OK" -eq 0 ]; then
  log ""
  log "Niet klaar: de rechten voor de Build Service ontbreken. Zonder die rechten kan een agent geen branch pushen,"
  log "geen pull request openen en geen work item bijwerken. De rest is wel aangemaakt."
  log "Draai dit script opnieuw. Blijft de melding, zet de rechten dan met de hand:"
  log "  Project settings > Repositories > $REPO > Security > \"$PROJECT Build Service ($ORG_NAME)\":"
  log "    Contribute, Create branch en Contribute to pull requests op Allow."
  log "  Project settings > Project configuration > Areas > de drie puntjes bij $PROJECT > Security > dezelfde gebruiker:"
  log "    Edit work items in this node op Allow."
  log "  Pipelines > de drie puntjes rechtsboven > Manage security > dezelfde gebruiker: Queue builds op Allow."
  exit 1
fi
log "Klaar. Vul nog de secret LLM_API_KEY in de variable group $GROUP in (Pipelines > Library)."
