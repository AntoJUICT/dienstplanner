#!/usr/bin/env bash
# Zet het project in Azure DevOps klaar voor de dag. Draai dit in Azure Cloud Shell (bash)
# nadat de repository is geïmporteerd.
#
#   setup/setup.sh --org https://dev.azure.com/<organisatie> --project <project> [--repo <repo>]
#                  [--stand blok-N] [--opruimen]
#
# Het script is idempotent: een tweede run verandert niets. Alles wat het aanmaakt is te herkennen aan
# de tag "noordlijn-start" (work items) of de naam "noordlijn-*" (pipelines, variable group).
#
#   --stand blok-N   zet de work items in de toestand die hoort bij het einde van blok N (1 t/m 5)
#   --opruimen       verwijdert alles wat dit script heeft aangemaakt
set -euo pipefail

HERE="$(cd "$(dirname "$0")" && pwd)"
ROOT="$(cd "$HERE/.." && pwd)"
ITEMS="$HERE/workitems.json"
SEED_TAG="noordlijn-start"
GROUP="noordlijn-agents"
PIPELINES=(audit reproduceer fix testplan dispatcher ci)

ORG="" PROJECT="" REPO="" STAND="" CLEANUP=0
while [ $# -gt 0 ]; do
  case "$1" in
    --org) ORG="${2:?--org heeft een waarde nodig}"; shift 2 ;;
    --project) PROJECT="${2:?--project heeft een waarde nodig}"; shift 2 ;;
    --repo) REPO="${2:?--repo heeft een waarde nodig}"; shift 2 ;;
    --stand) STAND="${2:?--stand heeft een waarde nodig}"; shift 2 ;;
    --opruimen) CLEANUP=1; shift ;;
    -h | --help) sed -n '2,14p' "$0" | sed 's/^# \{0,1\}//'; exit 0 ;;
    *) echo "Onbekende optie: $1" >&2; exit 2 ;;
  esac
done
[ -n "$ORG" ] && [ -n "$PROJECT" ] || { echo "Gebruik: setup.sh --org <url> --project <naam> [--repo <naam>] [--stand blok-N] [--opruimen]" >&2; exit 2; }
REPO="${REPO:-$PROJECT}"
if [ -n "$STAND" ] && ! [[ "$STAND" =~ ^blok-[1-5]$ ]]; then echo "--stand verwacht blok-1 t/m blok-5, kreeg: $STAND" >&2; exit 2; fi

# A native jq.exe on Windows ends lines with CRLF; harmless elsewhere.
jq() { command jq "$@" | tr -d '\r'; }
export AZURE_CORE_ONLY_SHOW_ERRORS=true   # not as a leading flag: that hides extension commands on some az versions
AZ=(az)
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

# --stand: set the state of each work item to match the end of that block.
if [ -n "$STAND" ]; then
  BLOK="${STAND#blok-}"
  log "Bord instellen op $STAND..."
  ALL="$(seeded_items)"
  for ((i = 0; i < COUNT; i++)); do
    key="$(jq -r ".items[$i].id" "$ITEMS")"
    soort="$(jq -r ".items[$i].soort" "$ITEMS")"
    klaar="$(jq -r ".items[$i].klaar_na_blok" "$ITEMS")"
    id="$(jq -r --arg k "noordlijn-$key" '.[] | select(.fields["System.Tags"] // "" | contains($k)) | .id' <<<"$ALL" | head -n 1)"
    [ -n "$id" ] || continue
    current="$(jq -r --arg k "noordlijn-$key" '.[] | select(.fields["System.Tags"] // "" | contains($k)) | .fields["System.State"] // ""' <<<"$ALL" | head -n 1)"
    if [ "$klaar" -le "$BLOK" ]; then want="$(closed_state "$soort")"; else want="__open__"; fi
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

# ---------------------------------------------------------------- pipelines
log "Pipelines..."
declare -A PIPELINE_ID
for name in "${PIPELINES[@]}"; do
  pid="$("${AZ[@]}" pipelines list --name "noordlijn-$name" "${OPT[@]}" -o json | jq -r '.[0].id // empty')"
  if [ -z "$pid" ]; then
    pid="$("${AZ[@]}" pipelines create --name "noordlijn-$name" --repository "$REPO" --repository-type tfsgit --branch main \
      --yml-path "agents/pipelines/$name.yml" --skip-first-run true "${OPT[@]}" -o json | jq -r '.id')"
    log "  noordlijn-$name aangemaakt"
  else
    log "  noordlijn-$name bestaat al"
  fi
  PIPELINE_ID[$name]="$pid"
done

# ---------------------------------------------------------------- branch policies on main
log "Branch policies op main..."
POLICIES="$("${AZ[@]}" repos policy list --branch main --repository-id "$REPO_ID" "${OPT[@]}" -o json)"
if jq -e '.[] | select(.type.displayName == "Minimum number of reviewers")' <<<"$POLICIES" >/dev/null; then
  log "  reviewers-policy bestaat al"
else
  "${AZ[@]}" repos policy approver-count create --branch main --repository-id "$REPO_ID" --blocking true --enabled true \
    --minimum-approver-count 1 --creator-vote-counts false --allow-downvotes false --reset-on-source-push false "${OPT[@]}" -o none
  log "  minimaal 1 reviewer, indiener telt niet mee"
fi
if jq -e '.[] | select(.type.displayName == "Build" and (.settings.displayName // "") == "noordlijn-validatie")' <<<"$POLICIES" >/dev/null; then
  log "  build validation bestaat al"
else
  "${AZ[@]}" repos policy build create --branch main --repository-id "$REPO_ID" --blocking true --enabled true \
    --build-definition-id "${PIPELINE_ID[ci]}" --display-name "noordlijn-validatie" \
    --manual-queue-only false --queue-on-source-update-only true --valid-duration 720 "${OPT[@]}" -o none
  log "  build validation met noordlijn-ci"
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
SERVICE="$("${AZ[@]}" rest --method get --resource 499b84ac-1321-427f-aa17-267ca6975798 \
  --url "https://vssps.dev.azure.com/$ORG_NAME/_apis/graph/users?subjectTypes=svc&api-version=7.1-preview.1" -o json |
  jq -r --arg p "$PROJECT_ID" '.value[] | select(.principalName == $p or .principalName == ("Build\\" + $p)) | .descriptor' | head -n 1)"

if [ -z "$SERVICE" ]; then
  log "  Build Service niet gevonden; rechten overgeslagen. Zet ze handmatig (zie README)."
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

log "Klaar. Vul nog de secret LLM_API_KEY in de variable group $GROUP in."
