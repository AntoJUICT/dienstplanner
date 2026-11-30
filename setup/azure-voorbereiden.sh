#!/usr/bin/env bash
# Zet in Azure klaar wat de uitrol later nodig heeft. Draai dit 's ochtends in Azure Cloud Shell (bash),
# vanuit de map van de repository.
#
#   setup/azure-voorbereiden.sh --resourcegroep <naam> --naam <naam> [--locatie <regio>]
#
#   --resourcegroep  de resourcegroep waarin alles komt; wordt aangemaakt als hij nog niet bestaat
#   --naam           kort, uniek achtervoegsel voor jouw omgeving: 3 tot 12 kleine letters of cijfers
#   --locatie        de regio. Laat je hem weg, dan kiest het script West Europe, of een regio die jouw
#                    abonnement toestaat als West Europe daar niet bij hoort. Alles komt in de regio van
#                    de resourcegroep; bestaat die al, dan geldt zijn regio.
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

# Some subscriptions (study and trial ones, mostly) only allow a handful of regions, set by a policy.
TOEGESTAAN="$(az policy assignment list --query "[].parameters.listOfAllowedLocations.value[]" -o tsv 2>/dev/null | clean | tr 'A-Z' 'a-z' | sort -u || true)"
toegestaan() { [ -z "$TOEGESTAAN" ] || grep -qx "$1" <<<"$TOEGESTAAN"; }
lijst() { tr '\n' ' ' <<<"$TOEGESTAAN" | sed 's/ *$//'; }
kies_regio() {
  local regio
  for regio in westeurope northeurope swedencentral germanywestcentral francecentral uksouth norwayeast switzerlandnorth italynorth spaincentral polandcentral; do
    if toegestaan "$regio"; then echo "$regio"; return; fi
  done
  head -n 1 <<<"$TOEGESTAAN"
}

if [ "$(az group exists --name "$RG" -o tsv | clean)" = "true" ]; then
  RG_LOCATIE="$(az group show --name "$RG" --query location -o tsv | clean)"
  if [ -n "$LOCATIE" ] && [ "$LOCATIE" != "$RG_LOCATIE" ]; then
    echo "Resourcegroep $RG bestaat al, in $RG_LOCATIE. Die regio wordt gebruikt, niet $LOCATIE."
  else
    echo "Resourcegroep $RG bestaat al, in $RG_LOCATIE."
  fi
  LOCATIE="$RG_LOCATIE"
  if ! toegestaan "$LOCATIE"; then
    echo "Jouw abonnement staat de regio $LOCATIE niet toe. Toegestaan: $(lijst)." >&2
    echo "Alles komt in de regio van de resourcegroep, dus deze groep is niet bruikbaar." >&2
    echo "Kies een andere naam met --resourcegroep, of verwijder de groep $RG en draai dit opnieuw." >&2
    exit 1
  fi
else
  if [ -z "$LOCATIE" ]; then
    LOCATIE="$(kies_regio)"
    [ "$LOCATIE" = "westeurope" ] || echo "Jouw abonnement staat West Europe niet toe. Gekozen regio: $LOCATIE."
  elif ! toegestaan "$LOCATIE"; then
    echo "Jouw abonnement staat de regio $LOCATIE niet toe. Toegestaan: $(lijst)." >&2
    echo "Laat --locatie weg, dan kiest het script er een." >&2
    exit 1
  fi
  az group create --name "$RG" --location "$LOCATIE" -o none
  echo "Resourcegroep $RG aangemaakt in $LOCATIE."
fi

for provider in Microsoft.App Microsoft.ContainerRegistry; do
  state="$(az provider show --namespace "$provider" --query registrationState -o tsv | clean)"
  if [ "$state" = "Registered" ]; then
    echo "Resource provider $provider is geregistreerd."
  else
    echo "Resource provider $provider registreren (kan een paar minuten duren)..."
    az provider register --namespace "$provider" --wait -o none
  fi
done

OMGEVING="cae-$NAAM"
if [ "$(az resource list --resource-group "$RG" --resource-type Microsoft.App/managedEnvironments --query "[?name=='$OMGEVING'] | length(@)" -o tsv | clean)" != "0" ]; then
  echo "De omgeving $OMGEVING bestaat al (of wordt al aangemaakt)."
else
  if ! az deployment group create --resource-group "$RG" --name "omgeving-$NAAM" \
    --template-file "$HERE/../infra/omgeving.bicep" --parameters naam="$NAAM" locatie="$LOCATIE" --no-wait -o none; then
    echo >&2
    echo "Het aanmaken van de omgeving in $LOCATIE is geweigerd. Lees de melding hierboven." >&2
    echo "Gaat die over een regio (policy, region, not accepting new customers), draai dit dan opnieuw met" >&2
    echo "een andere resourcegroep en een andere regio: --resourcegroep <nieuwe naam> --locatie <regio>." >&2
    exit 1
  fi
  echo "Het aanmaken van de omgeving $OMGEVING is gestart. Dat duurt een kwartier tot twintig minuten."
  echo "Je hoeft niet te wachten. Kijken hoe ver het is:"
  echo "  az deployment group show --resource-group $RG --name omgeving-$NAAM --query properties.provisioningState -o tsv"
fi

echo
echo "Onthoud deze twee waarden; je vult ze later in als pipeline-variabelen:"
echo "  RESOURCEGROEP = $RG"
echo "  NAAM          = $NAAM"
