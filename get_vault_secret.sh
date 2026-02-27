#!/bin/bash
################################################################################
# Title         : get_vault_secret.sh                                          #
#               :                                                              #
# Description   : This script will get secrets from Vault (orig BACKO)         #
#               : Linked to vault namespaces "adeo/backoffice" and "adeo/pmag" #
#               :                                                              #
# Usage         : bash get_vault_secret.sh [MODULE] [SECRET_PATH]              #
#               : bash get_vault_secret.sh [MODULE] [SECRET_PATH] [SECRET]     #
#               :                                                              #
# Parameters    : MODULE      Vault Editor Module Name
#               : SECRET_PATH Secret Path                                      #
#               : SECRET      Secret to retrieve (optional)                    #
#               :                                                              #
# Exit code     : 0 if normally terminated                                     #
#               : 1 if abnormally terminated                                   #
#               :                                                              #
# Dependencies  : curl, awk                                                    #
#               :                                                              #
# Example       : bash get_vault_secret.sh Jfrog JFROG_GENERIC_REPO            #
#               : bash get_vault_secret.sh fras/prod/snow/api/api-snow         #
#               :                                                              #
################################################################################
# Vers. | When       | Who | What                                              #
#-------+------------+-----+---------------------------------------------------#
# V1.0  | 30/01/2023 | FNE | Creation                                          #
#-------+------------+-----+---------------------------------------------------#
# V1.1  | 01/03/2024 | FNE | Add possibility to get multiples secrets          #
#       |            |     | SECRET arg become optional                        #
#-------+------------+-----+---------------------------------------------------#
# V1.2  | 11/10/2024 | FNE | fix research by secret and jq usage               #
#-------+------------+-----+---------------------------------------------------#
# V1.3  | 24/02/2025 | NBT | Adaptation for OMS DOM                            #
#-------+------------+-----+---------------------------------------------------#

# Prevents errors in a pipeline from being masked.
set -o pipefail

#LM=/home2/lm
#SRV_CFG_FILE=/usr/local/lm/customsrv/customsrv.conf
CFG_FILE=/home2/lm-scripts/param/get_vault_secret.conf
LOG_FILE=/home2/lm-scripts/log/vault.log
CACHE_FILE="/tmp/vault_token.cache"
VAULT_URL="https://vault-legacy.adeo.com:9443"
ORG_NAME="adeo"
PRODUCT="oms-dom"
NAMESPACE_NAME="adeo/drfp"

# Sources the configuration file.
if [ -f "$CFG_FILE" ]; then
  source "$CFG_FILE"
else
  echo "Error: Configuration file $CFG_FILE does not exist." >&2
  exit 1
fi

# Cache Management
# To enable or disable the cache, change the value (Y/N) of ENABLE_CACHE in $CFG_FILE

# Curl Args
CURLARGS=(--silent --retry 3 --max-time 120 --location)

# Functions
function log() {
  local timestamp
  timestamp=$(date +"%Y-%m-%d %H:%M:%S")
  echo "[$timestamp] [$(id -un)] $1" >> "$LOG_FILE"
}

#ENV="FR-LM"

# Check arguments
if [[ $# -lt 2 ]] || [[ $# -gt 3 ]]; then
  echo "usage: ./get_vault_secret.sh [MODULE] [SECRET_PATH] [SECRET]" >&2
  echo "       ./get_vault_secret.sh [MODULE] [SECRET_PATH]" >&2
  exit 1
fi
MODULE_NAME="$1"
SECRET_PATH="$2"
SECRET="$3"

echo "MODULE_NAME = " $MODULE_NAME
echo "SECRET_PATH = " $SECRET_PATH
echo "SECRET = " $SECRET

# Get Vault Token
if [[ "$ENABLE_CACHE" == "Y" && -f "$CACHE_FILE" && $(find "$CACHE_FILE" -mmin -15) ]]; then
  VAULT_TOKEN=$(cat "$CACHE_FILE")
  echo "VAULT TOKEN en cache : ${VAULT_TOKEN}"
else
  # Logic to regenerate the token
  HTTP_RESPONSE=$(curl "${CURLARGS[@]}" -w "HTTPSTATUS:%{http_code}" \
    -H "X-Vault-Namespace: $ORG_NAME" \
    -d "{\"role\":\"$MODULE_NAME\",\"namespace\":\"$NAMESPACE_NAME\"}" \
    $VAULT_URL/v1/auth/adeolegacy/login)
  ret_code=$?

  HTTP_STATUS=$(echo "$HTTP_RESPONSE" | sed -n 's/.*HTTPSTATUS:\([0-9]\+\)$/\1/p')
  RESPONSE_BODY=$(echo "$HTTP_RESPONSE" | sed 's/HTTPSTATUS:[0-9]\+$//')
  echo "HTTP_STATUS (get Vault Token) : ${HTTP_STATUS}"
  echo "RESPONSE_BODY (get Vault Token) : ${RESPONSE_BODY}"

  if [[ $ret_code -ne 0 ]]; then
    log "get_vault_token $SECRET_PATH $SECRET $ret_code $HTTP_STATUS"
    echo "Error curl($ret_code). HTTP status $HTTP_STATUS. Response: $RESPONSE_BODY" >&2
    exit 1
  fi
  if [[ "$HTTP_STATUS" -ne 200 ]]; then
    log "get_vault_token $SECRET_PATH $SECRET $ret_code $HTTP_STATUS"
    echo "Error HTTP status $HTTP_STATUS. Response: $RESPONSE_BODY" >&2
    exit 1
  fi
  #echo "Using jq : "
  #VAULT_TOKEN=$(echo "$RESPONSE_BODY" | jq -r '.auth.client_token')
  #echo "VAULT_TOKEN = " $VAULT_TOKEN
  #echo "Using awk : "
  VAULT_TOKEN=$(echo "$RESPONSE_BODY" | awk -F'"auth":{"client_token":"' '{print $2}' | awk -F'"' '{print $1}')
  echo "VAULT_TOKEN = " $VAULT_TOKEN
  if [[ -z "$VAULT_TOKEN" ]]; then
    log "get_vault_token $SECRET_PATH $SECRET $ret_code $HTTP_STATUS NULL"
    echo "Error \$VAULT_TOKEN not set or NULL" >&2
    exit 1
  fi
  if [[ "$ENABLE_CACHE" == "Y" ]]; then
    if [ ! -f "$CACHE_FILE" ]; then
      touch "$CACHE_FILE"
      chmod 666 "$CACHE_FILE"
    fi
    echo "$VAULT_TOKEN" > "$CACHE_FILE"
  fi
fi

# Get Vault Secret
HTTP_RESPONSE=$(curl "${CURLARGS[@]}" -w "HTTPSTATUS:%{http_code}" \
  -H "X-Vault-Namespace: $NAMESPACE_NAME" \
  -H "X-Vault-Token: ${VAULT_TOKEN}" \
  $VAULT_URL/v1/secret/data/$SECRET_PATH)
ret_code=$?

#echo "HTTP_RESPONSE Check : " $HTTP_RESPONSE
#echo "--------------"
#echo "--------------" 

HTTP_STATUS=$(echo "$HTTP_RESPONSE" | sed -n 's/.*HTTPSTATUS:\([0-9]\+\)$/\1/p')
RESPONSE_BODY=$(echo "$HTTP_RESPONSE" | sed 's/HTTPSTATUS:[0-9]\+$//')

#echo "HTTP_STATUS Check : " $HTTP_STATUS
#echo "--------------"
#echo "--------------"

#echo "RESPONSE_BODY Check : " $RESPONSE_BODY
#echo "--------------"
#echo "--------------"
echo "HTTP_STATUS (get Vault Secret) : ${HTTP_STATUS}"
echo "RESPONSE_BODY (get Vault Secret) : ${RESPONSE_BODY}"
if [[ $ret_code -ne 0 ]]; then
  log "get_vault_secret $SECRET_PATH $SECRET $ret_code $HTTP_STATUS"
  echo "Error curl($ret_code). HTTP status $HTTP_STATUS. Response: $RESPONSE_BODY" >&2
  exit 1
fi
if [[ "$HTTP_STATUS" -ne 200 ]]; then
  log "get_vault_secret $SECRET_PATH $SECRET $ret_code $HTTP_STATUS"
  echo "Error HTTP status $HTTP_STATUS. Response: $RESPONSE_BODY" >&2
  if [[ "$ENABLE_CACHE" == "Y" && "$HTTP_STATUS" -eq 403 && -f "$CACHE_FILE" ]]; then
    # Remove cache file (maybe token is invalid)
    rm -f "$CACHE_FILE"
  fi
  exit 1
fi
# if SECRET is not set, get all secrets from SECRET_PATH
if [[ -z "$SECRET" ]]; then
  #echo "Using jq : "
  #SECRET_VALUE=$(echo "$RESPONSE_BODY" | jq -r '.data.data')
  #echo "Using awk : "
  #SECRET_VALUE=$(echo "$RESPONSE_BODY" | awk -F'"data":{"data":"' '{print $2}' | awk -F'"' '{print $1}')
  SECRET_VALUE=$(echo "$RESPONSE_BODY" | awk 'match($0, /"data":{.*"data":({.*})/, arr) {print arr[1]}')
else
  #echo "Using jq : "
  #SECRET_VALUE=$(echo "$RESPONSE_BODY" | jq -r --arg secret "$SECRET" '.data.data[$secret]')
  #echo "Using awk : "
  #SECRET_VALUE=$(echo "$RESPONSE_BODY" | awk -v key="$SECRET" -F'"data":{.*"' '{split($2, a, "\""); for (i=1; i<=length(a); i++) if (a[i] == key) print a[i+2]}')
  #SECRET_VALUE=$(echo "$RESPONSE_BODY" | awk -v key="$SECRET" 'match($0, "\"" key "\"[[:space:]]*:[[:space:]]*\"([^"]+)\"", arr) {print arr[1]}')
  SECRET_VALUE=$(echo "$RESPONSE_BODY" | awk -v key="$SECRET" '
  {
   # Search for the key in the JSON structure
   if (match($0, "\"" key "\"[[:space:]]*:[[:space:]]*\"([^\"]+)\"", arr)) {
     print arr[1]
   }
  }')
fi
if [[ -z "$SECRET_VALUE" ]] || [[ "$SECRET_VALUE" == "null" ]]; then
  log "get_vault_secret $SECRET_PATH $SECRET $ret_code $HTTP_STATUS NULL"
  echo "Error vault secret $SECRET_PATH/$SECRET not set or NULL" >&2
  exit 1
fi
log "get_vault_secret $SECRET_PATH $SECRET $ret_code $HTTP_STATUS OK"

echo "$SECRET_VALUE"

exit 0
