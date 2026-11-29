#!/usr/bin/env bash
# Zet in Azure klaar wat de uitrol later nodig heeft. Draai dit 's ochtends in Azure Cloud Shell (bash),
# vanuit de map van de repository.
#
#   setup/azure-voorbereiden.sh --resourcegroep <naam> --naam <naam> [--locatie westeurope]
#
#   --resourcegroep  de resourcegroep waarin alles komt; wordt aangemaakt als hij nog niet bestaat
#   --naam           kort, uniek achtervoegsel voor jouw omgeving: 3 tot 12 kleine letters of cijfers
#
# Het aanmaken van de omgeving voor de app duurt een kwartier tot twintig minuten. Het script start
# dat en wacht er niet op: je kunt gewoon verder. Een tweede keer draaien is onschadelijk.
set -euo pipefail

HERE="$(cd "$(dirname "$0")" && pwd)"
RG="" NAAM="" LOCATIE="westeurope"
while [ $# -gt 0 ]; do
  case "$1" in
    --resourcegroep) RG="${2:?--resourcegroep heeft een waarde nodig}"; shift 2 ;;
    --naam) NAAM="${2:?--naam heeft een waarde nodig}"; shift 2 ;;
    --locatie) LOCATIE="${2:?--locatie heeft een waarde nodig}"; shift 2 ;;
    -h | --help) sed -n '2,11p' "$0" | sed 's/^# \{0,1\}//'; exit 0 ;;
    *) echo "Onbekende optie: $1" >&2; exit 2 ;;
  esac
done
[ -n "$RG" ] && [ -n "$NAAM" ] || { echo "Gebruik: azure-voorbereiden.sh --resourcegroep <naam> --naam <naam> [--locatie westeurope]" >&2; exit 2; }
[[ "$NAAM" =~ ^[a-z0-9]{3,12}$ ]] || { echo "--naam moet 3 tot 12 kleine letters of cijfers zijn, zonder andere tekens. Kreeg: $NAAM" >&2; exit 2; }

clean() { tr -d '\r'; }
SUB="$(az account show --query name -o tsv | clean)"
echo "Subscription: $SUB"

if [ "$(az group exists --name "$RG" -o tsv | clean)" = "true" ]; then
  echo "Resourcegroep $RG bestaat al."
else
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
  az deployment group create --resource-group "$RG" --name "omgeving-$NAAM" \
    --template-file "$HERE/../infra/omgeving.bicep" --parameters naam="$NAAM" locatie="$LOCATIE" --no-wait -o none
  echo "Het aanmaken van de omgeving $OMGEVING is gestart. Dat duurt een kwartier tot twintig minuten."
  echo "Je hoeft niet te wachten. Kijken hoe ver het is:"
  echo "  az deployment group show --resource-group $RG --name omgeving-$NAAM --query properties.provisioningState -o tsv"
fi

echo
echo "Onthoud deze twee waarden; je vult ze later in als pipeline-variabelen:"
echo "  RESOURCEGROEP = $RG"
echo "  NAAM          = $NAAM"
