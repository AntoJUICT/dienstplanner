#!/usr/bin/env bash
# Checks the pipeline variables for the rollout and prints the normalised
# address list on the last line of stdout. Messages go to stderr.
set -uo pipefail
fouten=0
meld() { echo "FOUT: $1" >&2; fouten=$((fouten + 1)); }
# A variable that was never set arrives as the literal text $(NAME).
leeg() { [ -z "${1// /}" ] || [[ "$1" == '$('* ]]; }

leeg "${RESOURCEGROEP:-}" && meld "de pipeline-variabele RESOURCEGROEP is niet ingevuld."
if leeg "${NAAM:-}"; then
  meld "de pipeline-variabele NAAM is niet ingevuld."
elif ! [[ "$NAAM" =~ ^[a-z0-9]{3,12}$ ]]; then
  meld "NAAM moet 3 tot 12 kleine letters of cijfers zijn, zonder andere tekens."
fi

adressen=""
if leeg "${TOEGESTAAN_IP:-}"; then
  meld "de pipeline-variabele TOEGESTAAN_IP is niet ingevuld. Zonder toegestaan adres wordt de app niet uitgerold."
else
  IFS=',' read -ra delen <<<"$TOEGESTAAN_IP"
  for deel in "${delen[@]}"; do
    adres="$(sed -e 's/^[[:space:]]*//' -e 's/[[:space:]]*$//' <<<"$deel")"
    [ -z "$adres" ] && continue
    [[ "$adres" == */* ]] || adres="$adres/32"
    octet='(25[0-5]|2[0-4][0-9]|1?[0-9]?[0-9])'
    if ! [[ "$adres" =~ ^($octet\.){3}$octet/([0-9]|[12][0-9]|3[0-2])$ ]]; then
      meld "TOEGESTAAN_IP bevat \"$deel\". Gebruik IPv4-adressen, gescheiden door komma's, bijvoorbeeld 203.0.113.5."
    elif [[ "$adres" == */[0-7] ]]; then
      meld "TOEGESTAAN_IP bevat \"$deel\". Een bereik van die omvang zet de app open voor iedereen."
    else
      adressen="${adressen:+$adressen,}$adres"
    fi
  done
  [ -z "$adressen" ] && [ "$fouten" -eq 0 ] && meld "TOEGESTAAN_IP bevat geen adres."
fi

[ "$fouten" -eq 0 ] || exit 1
echo "$adressen"
