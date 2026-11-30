#!/usr/bin/env bash
# Zet in Azure klaar wat de uitrol later nodig heeft. Draai dit 's ochtends in Azure Cloud Shell (bash),
# vanuit de map van de repository.
#
#   setup/azure-voorbereiden.sh --resourcegroep <naam> --naam <naam> [--locatie <regio>]
#
#   --resourcegroep  de resourcegroep waarin alles komt; wordt aangemaakt als hij nog niet bestaat
#   --naam           kort, uniek achtervoegsel voor jouw omgeving: 3 tot 12 kleine letters of cijfers
#   --locatie        de regio. Laat je hem weg, dan probeert het script West Europe en daarna de regio's
#                    in de buurt die jouw abonnement toestaat, tot er een lukt. Alles komt in de regio
#                    van de resourcegroep; bestaat die al, dan geldt zijn regio.
#
# Het aanmaken van de omgeving voor de app duurt een kwartier tot twintig minuten. Het script start
# dat en wacht er niet op: je kunt gewoon verder. Een tweede keer draaien is onschadelijk.
set -euo pipefail

HERE="$(cd "$(dirname "$0")" && pwd)"
RG="" NAAM="" LOCATIE=""
while [ $# -gt 0 ]; do
  case "$1" in
    --resourcegroep) RG="${2:?--resourcegroep heeft een waarde nodig}"; shift 2 ;;
    --naam) NAAM="${2:?--naam heeft een waarde nodig}"; shift 2 ;;
    --locatie) LOCATIE="${2:?--locatie heeft een waarde nodig}"; shift 2 ;;
    -h | --help) sed -n '2,14p' "$0" | sed 's/^# \{0,1\}//'; exit 0 ;;
    *) echo "Onbekende optie: $1" >&2; exit 2 ;;
  esac
done
[ -n "$RG" ] && [ -n "$NAAM" ] || { echo "Gebruik: azure-voorbereiden.sh --resourcegroep <naam> --naam <naam> [--locatie <regio>]" >&2; exit 2; }
[[ "$NAAM" =~ ^[a-z0-9]{3,12}$ ]] || { echo "--naam moet 3 tot 12 kleine letters of cijfers zijn, zonder andere tekens. Kreeg: $NAAM" >&2; exit 2; }

clean() { tr -d '\r'; }
SUB="$(az account show --query name -o tsv | clean)"
echo "Subscription: $SUB"

for provider in Microsoft.App Microsoft.ContainerRegistry; do
  state="$(az provider show --namespace "$provider" --query registrationState -o tsv | clean)"
  if [ "$state" = "Registered" ]; then
    echo "Resource provider $provider is geregistreerd."
  else
    echo "Resource provider $provider registreren (kan een paar minuten duren)..."
    az provider register --namespace "$provider" --wait -o none
  fi
done

# Some subscriptions (study and trial ones, mostly) only allow a handful of regions, set by a policy.
TOEGESTAAN="$(az policy assignment list --query "[].parameters.listOfAllowedLocations.value[]" -o tsv 2>/dev/null | clean | tr 'A-Z' 'a-z' | sort -u || true)"
toegestaan() { [ -z "$TOEGESTAAN" ] || grep -qx "$1" <<<"$TOEGESTAAN"; }
lijst() { tr '\n' ' ' <<<"$TOEGESTAAN" | sed 's/ *$//'; }
VOORKEUR="westeurope northeurope belgiumcentral germanywestcentral francecentral swedencentral uksouth switzerlandnorth norwayeast italynorth spaincentral polandcentral"
# Regions to try, nearest first: the preferred ones the subscription allows, then whatever else it allows.
kandidaten() {
  local regio
  for regio in $VOORKEUR; do
    if toegestaan "$regio"; then echo "$regio"; fi
  done
  for regio in $TOEGESTAAN; do
    case " $VOORKEUR " in *" $regio "*) ;; *) echo "$regio" ;; esac
  done
}

# A region can be allowed by the policy and still refuse this subscription. That only shows when you try.
GEWEIGERD='MaxNumberOf[A-Za-z]*EnvironmentsInSubExceeded|cannot have more than [0-9]+ Container App Environments|RequestDisallowedByAzure|locationineligible|not accepting new customers|try another region|LocationNotAvailableForResourceType'
FOUT=""
# 0 = started, 3 = this region refuses the subscription, 1 = something else went wrong
start_omgeving() { # regio
  local uit
  uit="$(az deployment group validate --resource-group "$RG" --template-file "$HERE/../infra/registry.bicep" \
    --parameters naam="$NAAM" locatie="$1" -o none 2>&1 || true)"
  if grep -qiE "$GEWEIGERD" <<<"$uit"; then FOUT="$uit"; return 3; fi
  if uit="$(az deployment group create --resource-group "$RG" --name "omgeving-$NAAM" \
    --template-file "$HERE/../infra/omgeving.bicep" --parameters naam="$NAAM" locatie="$1" --no-wait -o none 2>&1)"; then
    return 0
  fi
  FOUT="$uit"
  if grep -qiE "$GEWEIGERD" <<<"$uit"; then return 3; fi
  return 1
}

OMGEVING="cae-$NAAM"
BESTOND=0
if [ "$(az group exists --name "$RG" -o tsv | clean)" = "true" ]; then
  BESTOND=1
  RG_LOCATIE="$(az group show --name "$RG" --query location -o tsv | clean)"
  if [ -n "$LOCATIE" ] && [ "$LOCATIE" != "$RG_LOCATIE" ]; then
    echo "Resourcegroep $RG bestaat al, in $RG_LOCATIE. Die regio wordt gebruikt, niet $LOCATIE."
  else
    echo "Resourcegroep $RG bestaat al, in $RG_LOCATIE."
  fi
  if ! toegestaan "$RG_LOCATIE"; then
    echo "Jouw abonnement staat de regio $RG_LOCATIE niet toe. Toegestaan: $(lijst)." >&2
    echo "Alles komt in de regio van de resourcegroep, dus deze groep is niet bruikbaar." >&2
    echo "Kies een andere naam met --resourcegroep, of verwijder de groep $RG en draai dit opnieuw." >&2
    exit 1
  fi
  REGIOS="$RG_LOCATIE"
elif [ -n "$LOCATIE" ]; then
  if ! toegestaan "$LOCATIE"; then
    echo "Jouw abonnement staat de regio $LOCATIE niet toe. Toegestaan: $(lijst)." >&2
    echo "Laat --locatie weg, dan kiest het script er een." >&2
    exit 1
  fi
  REGIOS="$LOCATIE"
else
  REGIOS="$(kandidaten)"
fi

if [ "$BESTOND" -eq 1 ] && [ "$(az resource list --resource-group "$RG" --resource-type Microsoft.App/managedEnvironments --query "[?name=='$OMGEVING'] | length(@)" -o tsv | clean)" != "0" ]; then
  echo "De omgeving $OMGEVING bestaat al (of wordt al aangemaakt)."
else
  GELUKT=""
  for regio in $REGIOS; do
    if [ "$BESTOND" -eq 0 ]; then
      az group create --name "$RG" --location "$regio" -o none
      echo "Resourcegroep $RG aangemaakt in $regio."
    fi
    rc=0
    start_omgeving "$regio" || rc=$?
    if [ "$rc" -eq 0 ]; then GELUKT="$regio"; break; fi
    if [ "$rc" -ne 3 ]; then
      printf '%s\n' "$FOUT" >&2
      echo >&2
      echo "Het aanmaken van de omgeving in $regio is niet gelukt. Lees de melding hierboven." >&2
      if [ "$BESTOND" -eq 0 ]; then
        echo "Resourcegroep $RG weer verwijderen, zodat er niets achterblijft (duurt een minuut)..." >&2
        az group delete --name "$RG" --yes -o none || true
      fi
      exit 1
    fi
    echo "De regio $regio neemt voor jouw abonnement nu geen nieuwe omgeving aan."
    if [ "$BESTOND" -eq 1 ]; then
      printf '%s\n' "$FOUT" >&2
      echo >&2
      echo "De resourcegroep $RG bestond al, en alles komt in de regio van de resourcegroep." >&2
      echo "Kies een andere naam met --resourcegroep, dan zoekt het script zelf een regio die werkt." >&2
      exit 1
    fi
    echo "Resourcegroep $RG weer verwijderen (duurt een minuut)..."
    az group delete --name "$RG" --yes -o none
  done
  if [ -z "$GELUKT" ]; then
    printf '%s\n' "$FOUT" >&2
    echo >&2
    echo "Geen van de geprobeerde regio's neemt voor jouw abonnement een omgeving aan: $(tr '\n' ' ' <<<"$REGIOS")" >&2
    echo "Er is niets achtergebleven. Meld dit aan de begeleider, met de melding hierboven." >&2
    exit 1
  fi
  [ "$GELUKT" = "westeurope" ] || echo "Gekozen regio: $GELUKT."
  echo "Het aanmaken van de omgeving $OMGEVING is gestart. Dat duurt een kwartier tot twintig minuten."
  echo "Je hoeft niet te wachten. Kijken hoe ver het is:"
  echo "  az deployment group show --resource-group $RG --name omgeving-$NAAM --query properties.provisioningState -o tsv"
fi

echo
echo "Onthoud deze twee waarden; je vult ze later in als pipeline-variabelen:"
echo "  RESOURCEGROEP = $RG"
echo "  NAAM          = $NAAM"
