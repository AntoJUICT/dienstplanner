#!/usr/bin/env bash
# Finds work items with the tag "agent" and starts the pipeline that belongs to their role tag
# (rol-audit, rol-reproduceer, rol-fix or rol-testplan).
#
# The "agent" tag is removed BEFORE a run is started. An agent's comment is also a change to the work
# item, so leaving the tag in place would start the same run again and again.
set -euo pipefail

# A native jq.exe on Windows ends lines with CRLF; strip it so values can be used in URLs.
jq() { command jq "$@" | tr -d '\r'; }

: "${SYSTEM_ACCESSTOKEN:?SYSTEM_ACCESSTOKEN is not set}" "${SYSTEM_COLLECTIONURI:?}" "${SYSTEM_TEAMPROJECT:?}"
ORG="${SYSTEM_COLLECTIONURI%/}"
PROJECT_URL="$ORG/$(jq -rn --arg p "$SYSTEM_TEAMPROJECT" '$p|@uri')"

# Call the API; on an HTTP error print the status and the start of the response, so a failing run explains itself.
call() {
  local type="$1" body code
  shift
  body="$(mktemp)"
  code="$(curl -sS -o "$body" -w '%{http_code}' -H "Authorization: Bearer $SYSTEM_ACCESSTOKEN" -H "Content-Type: $type" "$@")" || { rm -f "$body"; return 1; }
  if [ "$code" -ge 400 ]; then
    echo "HTTP $code: $(head -c 300 "$body")" >&2
    rm -f "$body"
    return 22
  fi
  cat "$body"
  rm -f "$body"
}
api() { call application/json "$@"; }
patch_api() { call application/json-patch+json "$@"; }

QUERY='SELECT [System.Id] FROM WorkItems WHERE [System.TeamProject] = @project AND [System.Tags] CONTAINS '"'agent'"' AND [System.State] NOT IN ('"'Done','Closed','Removed','Resolved'"')'
IDS="$(api -X POST "$PROJECT_URL/_apis/wit/wiql?api-version=7.1" -d "$(jq -n --arg q "$QUERY" '{query:$q}')" | jq -r '.workItems[]?.id')"

if [ -z "$IDS" ]; then
  echo "Geen work items met de tag 'agent'."
  exit 0
fi

PIPELINES="$(api "$PROJECT_URL/_apis/pipelines?api-version=7.1")"

for id in $IDS; do
  tags="$(api "$PROJECT_URL/_apis/wit/workitems/$id?fields=System.Tags&api-version=7.1" | jq -r '.fields["System.Tags"] // ""')"
  role="$(tr ';' '\n' <<<"$tags" | sed 's/^ *//; s/ *$//' | sed -n 's/^rol-\(audit\|reproduceer\|fix\|testplan\)$/\1/p' | head -n 1)"
  if [ -z "$role" ]; then
    echo "Work item $id heeft de tag 'agent' maar geen rol-tag; overgeslagen."
    continue
  fi
  pipeline_id="$(jq -r --arg n "noordlijn-$role" '.value[] | select(.name == $n) | .id' <<<"$PIPELINES" | head -n 1)"
  if [ -z "$pipeline_id" ]; then
    # The tag stays, so the work item is picked up once the pipeline exists. Leave one note, not one per round.
    echo "Pipeline noordlijn-$role bestaat nog niet; work item $id overgeslagen."
    comments_url="$PROJECT_URL/_apis/wit/workItems/$id/comments?api-version=7.1-preview.4"
    if ! api "$comments_url" | jq -r '.comments[]?.text' | grep -qF "pipeline noordlijn-$role bestaat nog niet"; then
      api -X POST "$comments_url" -d "$(jq -n --arg r "$role"         '{text: ("<div><b>Dispatcher</b></div><div>De pipeline noordlijn-" + $r + " bestaat nog niet. Maak hem aan; dit work item wordt daarna vanzelf opgepakt.</div>")}')" >/dev/null || true
    fi
    continue
  fi

  # 1. Remove the tag first.
  remaining="$(tr ';' '\n' <<<"$tags" | sed 's/^ *//; s/ *$//' | grep -vx 'agent' | paste -sd ';' - | sed 's/;/; /g')"
  patch_api -X PATCH "$PROJECT_URL/_apis/wit/workitems/$id?api-version=7.1" \
    -d "$(jq -n --arg v "$remaining" '[{op:"replace",path:"/fields/System.Tags",value:$v}]')" >/dev/null

  # 2. Then start the run. On main (the normal case, also on a schedule) the default branch is used. When the
  # dispatcher itself runs on another branch, the run follows it; that needs the "Edit queue build configuration" right.
  BRANCH="${BUILD_SOURCEBRANCH:-refs/heads/main}"
  if [ "$BRANCH" = "refs/heads/main" ]; then
    BODY="$(jq -n --arg id "$id" '{templateParameters:{workItemId:$id}}')"
  else
    BODY="$(jq -n --arg id "$id" --arg ref "$BRANCH" '{resources:{repositories:{self:{refName:$ref}}},templateParameters:{workItemId:$id}}')"
  fi
  if api -X POST "$PROJECT_URL/_apis/pipelines/$pipeline_id/runs?api-version=7.1" -d "$BODY" >/dev/null; then
    echo "Work item $id: pipeline noordlijn-$role gestart."
  else
    # Put the tag back, otherwise the work item silently drops out of the queue.
    patch_api -X PATCH "$PROJECT_URL/_apis/wit/workitems/$id?api-version=7.1" \
      -d "$(jq -n --arg v "$tags" '[{op:"replace",path:"/fields/System.Tags",value:$v}]')" >/dev/null || true
    echo "Work item $id: pipeline noordlijn-$role kon niet worden gestart; tag 'agent' teruggezet." >&2
    FAILED=1
  fi
done
exit "${FAILED:-0}"
