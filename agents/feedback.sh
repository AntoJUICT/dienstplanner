#!/usr/bin/env bash
# Creates a work item from a user's message. The text is input from outside: it is
# stored as plain text and the work item only gets the tag that marks where it came from.
# A person reads it and decides whether it goes any further.
#
# Environment: SYSTEM_ACCESSTOKEN, SYSTEM_COLLECTIONURI, SYSTEM_TEAMPROJECT (set by the pipeline),
#              ONDERWERP and TEKST (the message).
set -euo pipefail

jq() { command jq "$@" | tr -d '\r'; }
: "${SYSTEM_ACCESSTOKEN:?SYSTEM_ACCESSTOKEN is not set}" "${SYSTEM_COLLECTIONURI:?}" "${SYSTEM_TEAMPROJECT:?}"

ONDERWERP="$(printf '%s' "${ONDERWERP:-}" | tr '\r\n' '  ' | sed 's/^ *//; s/ *$//' | cut -c1-120)"
TEKST="$(printf '%s' "${TEKST:-}" | head -c 2000)"
[ -n "$ONDERWERP" ] || { echo "Het onderwerp is leeg." >&2; exit 2; }
[ -n "${TEKST// /}" ] || { echo "De tekst is leeg." >&2; exit 2; }

PROJECT_URL="${SYSTEM_COLLECTIONURI%/}/$(jq -rn --arg p "$SYSTEM_TEAMPROJECT" '$p|@uri')"
BODY="$(jq -n --arg t "Melding: $ONDERWERP" --arg d "$TEKST" '
  def esc: gsub("&";"&amp;") | gsub("<";"&lt;") | gsub(">";"&gt;");
  [{op:"add",path:"/fields/System.Title",value:$t},
   {op:"add",path:"/fields/System.Description",value:("<pre style=\"white-space:pre-wrap\">" + ($d | esc) + "</pre>")},
   {op:"add",path:"/fields/System.Tags",value:"feedback"}]')"

# Basic has no Bug type; try the types in this order.
for type in Bug Issue; do
  if ID="$(curl -sS --fail-with-body -X POST -H "Authorization: Bearer $SYSTEM_ACCESSTOKEN" -H "Content-Type: application/json-patch+json" \
    "$PROJECT_URL/_apis/wit/workitems/\$$type?api-version=7.1" -d "$BODY" 2>/dev/null | jq -r '.id // empty')" && [ -n "$ID" ]; then
    echo "Work item $ID aangemaakt ($type)."
    exit 0
  fi
done
echo "Het work item kon niet worden aangemaakt." >&2
exit 1
