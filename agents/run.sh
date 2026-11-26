#!/usr/bin/env bash
# Adapter between Azure DevOps and a command-line agent.
#
#   agents/run.sh <audit|reproduceer|fix|testplan> <workItemId>
#
# Step 1 (fixed code): fetch the work item and combine it with agents/prompts/<role>.md.
# Step 2 (the model):   run $AGENT_CMD with the prompt on stdin; the report is read from stdout.
# Step 3 (fixed code):  write the report as a work item comment; for "fix", push a branch and open a pull request.
#
# Environment:
#   SYSTEM_ACCESSTOKEN, SYSTEM_COLLECTIONURI, SYSTEM_TEAMPROJECT, BUILD_REPOSITORY_ID  (set by the pipeline)
#   AGENT_CMD   command that reads the prompt on stdin and prints the report; defaults to Claude Code
#   AGENT_MAX_BUDGET_USD  spending limit per run for the default command (default 3)
#   AGENT_CHAIN  set to 1 to let a report hand the work item to the next role (see dispatch.sh)
set -euo pipefail

ROLE="${1:?usage: run.sh <audit|reproduceer|fix|testplan> <workItemId>}"
ID="${2:?usage: run.sh <audit|reproduceer|fix|testplan> <workItemId>}"
case "$ROLE" in audit | reproduceer | fix | testplan) ;; *) echo "Unknown role: $ROLE" >&2; exit 2 ;; esac
[[ "$ID" =~ ^[0-9]+$ ]] || { echo "Work item id must be a number: $ID" >&2; exit 2; }
# A native jq.exe on Windows ends lines with CRLF; strip it so values can be used in URLs.
jq() { command jq "$@" | tr -d '\r'; }

: "${SYSTEM_ACCESSTOKEN:?SYSTEM_ACCESSTOKEN is not set}" "${SYSTEM_COLLECTIONURI:?}" "${SYSTEM_TEAMPROJECT:?}"

HERE="$(cd "$(dirname "$0")" && pwd)"
ORG="${SYSTEM_COLLECTIONURI%/}"
PROJECT_URL="$ORG/$(jq -rn --arg p "$SYSTEM_TEAMPROJECT" '$p|@uri')"

api() {
  curl -sS --fail-with-body -H "Authorization: Bearer $SYSTEM_ACCESSTOKEN" -H "Content-Type: application/json" "$@"
}
patch_api() {
  curl -sS --fail-with-body -H "Authorization: Bearer $SYSTEM_ACCESSTOKEN" -H "Content-Type: application/json-patch+json" "$@"
}
strip_html() {
  sed -e 's/<[^>]*>/ /g' -e 's/&nbsp;/ /g' -e 's/&lt;/</g' -e 's/&gt;/>/g' -e 's/&amp;/\&/g'
}

# ---------------------------------------------------------------- step 1: context
WORK_ITEM="$(api "$PROJECT_URL/_apis/wit/workitems/$ID?api-version=7.1")"
COMMENTS="$(api "$PROJECT_URL/_apis/wit/workItems/$ID/comments?api-version=7.1-preview.4" || echo '{"comments":[]}')"

CONTEXT="$(jq -r '
  "Titel: \(.fields["System.Title"])",
  "Type: \(.fields["System.WorkItemType"])",
  "Tags: \(.fields["System.Tags"] // "")",
  "",
  "Beschrijving:",
  (.fields["System.Description"] // "(leeg)"),
  "",
  "Reproductiestappen:",
  (.fields["Microsoft.VSTS.TCM.ReproSteps"] // "(leeg)")' <<<"$WORK_ITEM" | strip_html)"
PRIOR="$(jq -r '.comments[]? | "- \(.createdBy.displayName): \(.text)"' <<<"$COMMENTS" | strip_html)"

PROMPT="$(cat "$HERE/prompts/$ROLE.md")

---

# Work item $ID

$CONTEXT

## Eerdere opmerkingen

${PRIOR:-"(geen)"}
"

# ---------------------------------------------------------------- step 2: the agent
# The permission rules go in one comma-separated argument (separate arguments next to --disallowedTools are ignored).
rules() { local IFS=,; printf ' "%s"' "$*"; }
default_agent_cmd() {
  local base="claude -p --no-session-persistence --max-budget-usd ${AGENT_MAX_BUDGET_USD:-3}"
  case "$1" in
    fix) echo "$base --allowedTools$(rules Read Glob Grep Edit Write 'Bash(git *)' 'Bash(dotnet *)' 'Bash(npm *)' 'Bash(npx *)')" ;;
    audit) echo "$base --disallowedTools$(rules Edit Write) --allowedTools$(rules Read Glob Grep 'Bash(dotnet list *)' 'Bash(npm audit *)' 'Bash(npm ls *)' 'Bash(git log *)' 'Bash(git ls-files *)')" ;;
    reproduceer) echo "$base --disallowedTools$(rules Edit Write) --allowedTools$(rules Read Glob Grep 'Bash(docker compose *)' 'Bash(curl *)' 'Bash(dotnet test *)' 'Bash(npm *)' 'Bash(git log *)')" ;;
    testplan) echo "$base --disallowedTools$(rules Edit Write) --allowedTools$(rules Read Glob Grep 'Bash(docker compose *)' 'Bash(curl *)' 'Bash(npx playwright *)' 'Bash(node *)' 'Bash(npm *)')" ;;
  esac
}
AGENT_CMD="${AGENT_CMD:-$(default_agent_cmd "$ROLE")}"

# LLM_API_KEY holds either an API key or a subscription token (starts with sk-ant-oat). Pass it on under the right name.
if [ -n "${LLM_API_KEY:-}" ]; then
  # Pasted values often carry spaces, line breaks or quotes.
  LLM_API_KEY="$(printf '%s' "$LLM_API_KEY" | tr -d '[:space:]"'"'")"
  case "$LLM_API_KEY" in
    VUL-HIER-JE-SLEUTEL-IN) echo "LLM_API_KEY is nog de placeholder: vul de secret in de variable group in." >&2; exit 1 ;;
    sk-ant-oat*) KIND="abonnementstoken"; export CLAUDE_CODE_OAUTH_TOKEN="$LLM_API_KEY"; unset ANTHROPIC_API_KEY ;;
    sk-ant-api*) KIND="API-sleutel"; export ANTHROPIC_API_KEY="$LLM_API_KEY" ;;
    *) KIND="onbekend type"; export ANTHROPIC_API_KEY="$LLM_API_KEY" ;;
  esac
  echo "Sleutel gevonden: $KIND (${#LLM_API_KEY} tekens)."
fi

# The first Claude Code call in a fresh environment ignores the allowed-tools rules (seen on hosted agents), so make a tiny call first.
case "$AGENT_CMD" in
  "claude "*) claude -p "Antwoord alleen met OK." --no-session-persistence --max-budget-usd 0.1 >/dev/null 2>&1 || true ;;
esac

START_SHA="$(git rev-parse HEAD 2>/dev/null || true)"

set +e
REPORT="$(bash -c "$AGENT_CMD" <<<"$PROMPT" 2>"${TMPDIR:-/tmp}/agent-$ID.err")"
AGENT_EXIT=$?
set -e

post_comment() {
  local body
  body="$(jq -n --arg role "$ROLE" --arg t "$1" \
    '{text: ("<div><b>Agent: " + $role + "</b></div><pre style=\"white-space:pre-wrap\">" + ($t | gsub("&";"&amp;") | gsub("<";"&lt;") | gsub(">";"&gt;")) + "</pre>")}')"
  api -X POST "$PROJECT_URL/_apis/wit/workItems/$ID/comments?api-version=7.1-preview.4" -d "$body" >/dev/null
}

if [ "$AGENT_EXIT" -ne 0 ]; then
  post_comment "De agent is gestopt met foutcode $AGENT_EXIT.

$(tail -n 20 "${TMPDIR:-/tmp}/agent-$ID.err" | cut -c1-300)
$(printf '%s' "$REPORT" | tail -n 10 | cut -c1-300)"
  exit 1
fi

# ---------------------------------------------------------------- step 3: write the result
CHANGED="$(git status --porcelain 2>/dev/null || true)"
# The agent may have committed itself; that counts as a change too.
MOVED=0
[ -n "$START_SHA" ] && [ "$(git rev-parse HEAD 2>/dev/null || true)" != "$START_SHA" ] && MOVED=1
if [ "$ROLE" = "fix" ] && [ -z "$CHANGED" ] && [ "$MOVED" = 0 ] && [ "$(git worktree list 2>/dev/null | wc -l)" -gt 1 ]; then
  REPORT="$REPORT

LET OP: de agent werkte in een aparte git-worktree. Daar is niets gepusht en er is geen pull request gemaakt."
fi

if [ "$ROLE" != "fix" ] && [ -n "$CHANGED" ]; then
  # Read-only roles must not leave changes behind.
  git checkout -- . 2>/dev/null || true
  git clean -fdq 2>/dev/null || true
  REPORT="$REPORT

LET OP: deze rol mag geen bestanden wijzigen. De wijzigingen zijn teruggedraaid."
  CHANGED=""
fi

PR_LINK=""
if [ "$ROLE" = "fix" ] && { [ -n "$CHANGED" ] || [ "$MOVED" = 1 ]; }; then
  : "${BUILD_REPOSITORY_ID:?BUILD_REPOSITORY_ID is not set}"
  BRANCH="agent/fix-$ID-$(date +%s)"
  TITLE="$(jq -r '.fields["System.Title"]' <<<"$WORK_ITEM")"
  git checkout -q -b "$BRANCH"
  if [ -n "$CHANGED" ]; then
    git add -A
    git -c user.name="Noordlijn agent" -c user.email="agent@noordlijn.invalid" commit -q -m "Fix voor work item $ID: $TITLE"
  fi
  git -c http.extraheader="AUTHORIZATION: bearer $SYSTEM_ACCESSTOKEN" push -q origin "$BRANCH"
  PR_BODY="$(jq -n --arg src "refs/heads/$BRANCH" --arg title "Fix voor work item $ID: $TITLE" --arg desc "$REPORT" --arg id "$ID" \
    '{sourceRefName: $src, targetRefName: "refs/heads/main", title: $title, description: $desc, workItemRefs: [{id: $id}]}')"
  PR="$(api -X POST "$PROJECT_URL/_apis/git/repositories/$BUILD_REPOSITORY_ID/pullrequests?api-version=7.1" -d "$PR_BODY")"
  PR_LINK="Pull request $(jq -r '.pullRequestId' <<<"$PR") is geopend vanaf branch $BRANCH."
fi

post_comment "$REPORT${PR_LINK:+

$PR_LINK}"

# New work items: lines of the form "NIEUW: <title> || <description>" in the report.
create_work_item() {
  local title="$1" desc="$2" type payload
  payload="$(jq -n --arg t "$title" --arg d "$desc" \
    '[{op:"add",path:"/fields/System.Title",value:$t},{op:"add",path:"/fields/System.Description",value:$d},{op:"add",path:"/fields/System.Tags",value:"agent-gevonden"}]')"
  for type in Task Issue; do
    if patch_api -X POST "$PROJECT_URL/_apis/wit/workitems/\$$type?api-version=7.1" -d "$payload" >/dev/null 2>&1; then return 0; fi
  done
  echo "Could not create work item: $title" >&2
}
if [ "$ROLE" = "audit" ]; then
  while IFS= read -r line; do
    entry="${line#NIEUW: }"
    create_work_item "${entry%% || *}" "${entry#* || }"
  done < <(grep '^NIEUW: .* || ' <<<"$REPORT" || true)
fi

# Optional hand-over to the next role. The dispatcher removes the "agent" tag again before it starts a run.
if [ "${AGENT_CHAIN:-0}" = "1" ]; then
  NEXT="$(sed -n 's/^VOLGENDE_ROL: *\(audit\|reproduceer\|fix\|testplan\) *$/\1/p' <<<"$REPORT" | head -n 1)"
  if [ -n "$NEXT" ]; then
    TAGS="$(jq -r '.fields["System.Tags"] // ""' <<<"$WORK_ITEM" | sed -e 's/rol-[a-z]*;\? *//g' -e 's/\(^\|; *\)agent\( *;\|$\)/\1/g')"
    NEW_TAGS="$(printf '%s; agent; rol-%s' "$TAGS" "$NEXT" | sed 's/^; *//')"
    patch_api -X PATCH "$PROJECT_URL/_apis/wit/workitems/$ID?api-version=7.1" \
      -d "$(jq -n --arg v "$NEW_TAGS" '[{op:"replace",path:"/fields/System.Tags",value:$v}]')" >/dev/null
  fi
fi

echo "Agent $ROLE klaar voor work item $ID."
