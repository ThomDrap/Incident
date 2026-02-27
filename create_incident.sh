#!/bin/sh

################################################################################
# Title         : create_incident.sh                                           #
#               :                                                              #
# Description   : This script is used to create incidents in Service Now       #
#               :                                                              #
#               :                                                              #
# Usage         : sh create_incident.sh -s <Subject> -d <Description> -u <Urgency> [-f <File> ...]
#               :                                                              #
# Parameters    : MANDATORY :                                                  #
#                 -s <Subject>                                                 #
#                 -d <Description>                                             #
#                 -u <Urgency> (1-3)                                           #
#                                                                              #
#                 OPTONAL :                                                    #
#                 [-f <File> ...]                                              #
#               :                                                              #
# Exit code     : 0 if normally terminated                                     #
#               : 1 if abnormally terminated                                   #
#               :                                                              #
# Dependencies  : curl,                                                        #
#               :                                                              #
# Example       : bash get_vault_secret.sh Jfrog JFROG_GENERIC_REPO            #
#               : bash get_vault_secret.sh fras/prod/snow/api/api-snow         #
#               :                                                              #
################################################################################
# Vers. | When       | Who | What                                              #
#-------+------------+-----+---------------------------------------------------#
# V1.0  | 25/02/2025 | NBT | Creation                                          #
#-------+------------+-----+---------------------------------------------------#


#Set ENV
#Version 1.0

ENV=$(echo $(hostname) | cut -c 1-5)
#echo "ENV : "$ENV
# Working Environment
. /home2/lm-scripts/param/GLOBAL_ENV.prm

# Parameters Management

# Function to display usage
usage() {
    echo "Usage: $0 -s <Subject> -d <Description> -u <Urgency> [-f <File> ...]"
    exit 1
}

# Check for at least 1 argument
if [ $# -eq 0 ]; then
    usage
fi

# Initialize variables
SUBJECT=""
DESCRIPTION=""
URGENCY=""
FILES=()

# Parse command-line options using getopts
while getopts "s:d:u:f:" opt; do
  case "$opt" in
    s)
      SUBJECT="$OPTARG"
      ;;
    d)
      DESCRIPTION="$OPTARG"
      ;;
    u)
      URGENCY="$OPTARG"
      ;;
    f)
      FILES+=("$OPTARG")
      ;;
    *)
      usage
      ;;
  esac
done

# Validate required parameters
if [ -z "$SUBJECT" ] || [ -z "$DESCRIPTION" ] || [ -z "$URGENCY" ]; then
    echo "Error: Subject, Description, and Urgency are required."
    usage
fi

# Debug output 
echo "Creating incident with the following details:"
echo "---------------------------------------------"
echo "Subject:       $SUBJECT"
echo "Description:   $DESCRIPTION"
echo "Urgency:       $URGENCY"

if [ ${#FILES[@]} -gt 0 ]; then
    echo "Attached file(s):"
    for file in "${FILES[@]}"; do
        echo " - $file"
    done
else
    echo "No files attached."
fi


encode_special_characters() {
    local my_string="$1"
    echo -n "$my_string" | sed \
        -e 's/ /%20/g' \
        -e 's/\[/%5B/g' \
        -e 's/\]/%5D/g' 
}

#Retrieve from VAULT the Service Account Informations to request the Access Token
client_id=""
client_secret=""
username=""
password=""

client_id=$(/home2/lm-scripts/outils/get_vault_secret.sh credentials-snow secret/snow client_id | tail -n 1)
client_secret=$(/home2/lm-scripts/outils/get_vault_secret.sh credentials-snow secret/snow client_secret | tail -n 1)
username=$(/home2/lm-scripts/outils/get_vault_secret.sh credentials-snow secret/snow username | tail -n 1)
password=$(/home2/lm-scripts/outils/get_vault_secret.sh credentials-snow secret/snow password | tail -n 1)


#Retrieve from VAULT the informations to create a new Incident 
requester_id=""
config_item=""
assignment_group_id=""

requester_id=$(/home2/lm-scripts/outils/get_vault_secret.sh credentials-snow secret/snow requester_id | tail -n 1)
requester_for_id=$requester_id # identical to the requester_id
config_item=$(/home2/lm-scripts/outils/get_vault_secret.sh credentials-snow secret/snow config_item | tail -n 1)
assignment_group_id=$(/home2/lm-scripts/outils/get_vault_secret.sh credentials-snow secret/snow assignment_group_id | tail -n 1)

# Get Access Token and API Key to call the API
# Get SNow Access Token :
response=$(
curl -s -L -X "POST" \
  "https://adeo.service-now.com/oauth_token.do" \
  -H "Content-Type: application/x-www-form-urlencoded" \
  --data-urlencode "grant_type=password" \
  --data-urlencode "client_id=${client_id}" \
  --data-urlencode "client_secret=${client_secret}" \
  --data-urlencode "username=${username}" \
  --data-urlencode "password=${password}"
)

access_token=$(echo "$response" | sed -n 's/.*"access_token":"\([^"]*\)".*/\1/p')

#Retrieve from VAULT the API SNow Key 
api_snow_key=""
api_snow_key=$(/home2/lm-scripts/outils/get_vault_secret.sh api-snow _api-gateway/oms-dom/PROD api-snow-v1-api_key | tail -n 1)


#Check if an incident has already been created for this problem. If yes, do nothing. I no, create a new incident
# API endpoint for GET Incident
url="https://gtdp.priv.api.devportal.adeo.cloud/api-snow/v1/services/incidents"

#Retrieve from VAULT the informations to check if a related incident already exists
ASSIGNMENT_GROUP=$(/home2/lm-scripts/outils/get_vault_secret.sh credentials-snow secret/snow assignment_group | tail -n 1)
STATUS=$(/home2/lm-scripts/outils/get_vault_secret.sh credentials-snow secret/snow status | tail -n 1)

#Handle Special Characters
ENCODED_ASSIGNMENT_GROUP=$(encode_special_characters "$ASSIGNMENT_GROUP")
ENCODED_STATUS=$(encode_special_characters "$STATUS")
ENCODED_SHORT_DESCRIPTION=$(encode_special_characters "$SUBJECT")

#echo "ENCODED_ASSIGNMENT_GROUP="$ENCODED_ASSIGNMENT_GROUP
#echo "ENCODED_STATUS="$ENCODED_STATUS
#echo "ENCODED_SHORT_DESCRIPTION="$ENCODED_SHORT_DESCRIPTION


# Make the API request to upload the attachment
#echo "Request : curl -X GET $url?inc_assignment_group=$ENCODED_ASSIGNMENT_GROUP&inc_short_description=$ENCODED_SHORT_DESCRIPTION&inc_status=$ENCODED_STATUS"
response=$(curl -s -X GET "$url?inc_assignment_group=$ENCODED_ASSIGNMENT_GROUP&inc_short_description=$ENCODED_SHORT_DESCRIPTION&inc_status=$ENCODED_STATUS" \
  -H "x-gateway-apikey: ${api_snow_key}" \
  -H "Authorization: Bearer $access_token" \
  -H "Content-Type: application/json" \
)

# Check the response (optional)
#echo "Response from API: $response"

if echo "$response" | grep -vq '"status":204,"message":"no incident founded"'; 
    then
        INC_ALREADY_CREATED="Y"  # Incident found, don't open a new one
    else
        INC_ALREADY_CREATED="N"  # Incident not found, create a new one	
fi


#Check if the response has returned some value, meaning that an incident already exists
if [ "$INC_ALREADY_CREATED" == "N" ]; then
    # SNOW API POST Method to create the SNOW New Incident
    response=$(
    curl -s -X "POST" \
        "https://gtdp.priv.api.devportal.adeo.cloud/api-snow/v1/services/incidents" \
        -H "accept: */*" \
        -H "x-gateway-apikey: ${api_snow_key}" \
        -H "Authorization: Bearer ${access_token}" \
        -H "Content-Type: application/json" \
        -d "{
            \"requester_id\": \"$requester_id\",
            \"requester_for_id\": \"$requester_for_id\",
            \"config_item\": \"$config_item\",
            \"short_description\": \"$SUBJECT\",
            \"description\": \"$DESCRIPTION\",
            \"assignment_group_id\": \"$assignment_group_id\",
            \"urgency\": \"$URGENCY\"
        }"
    )
    # Check the response (optional)
    echo "Response from API: $response"
    # Extract values from JSON response using sed (Ticket ID, Ticket Number, Ticket URL)
    sys_id=$(echo "$response" | sed -n 's/.*"sys_id":"\([^"]*\)".*/\1/p')
    number=$(echo "$response" | sed -n 's/.*"number":"\([^"]*\)".*/\1/p')
    url=$(echo "$response" | sed -n 's/.*"url":"\([^"]*\)".*/\1/p')

    # Handle the case where files need to be attached => SNOW API POST Method to add attachments to the previously created SNOW Incident
    if [ ${#FILES[@]} -gt 0 ]; then
        for file in "${FILES[@]}"; do
            table_name="incident"  # The table name for the record
            content_type=$(file --mime-type -b "$file")  # Detect MIME type dynamically
            file_name=$(basename "$file")  # Extract only the file name
	    #Handle .report files not correctly managed by SNow API. Rename the uploaded file as .txt instead
            if [[ "$file_name" == *.report ]]; then
    		file_name="${file_name%.report}.txt"
            fi
	    url_attach="https://gtdp.priv.api.devportal.adeo.cloud/api-snow/v1/services/attachment/file"

            # Base64-encode the file content
            content_data=$(base64 < "$file" | tr -d '\n')

            # Make the API request to upload the attachment
            response=$(curl -s -X POST "$url_attach" \
                -H "x-gateway-apikey: $api_snow_key" \
                -H "Authorization: Bearer $access_token" \
                -H "Content-Type: application/json" \
                -d @- <<EOF
{
    "table_name": "$table_name",
    "sys_id": "$sys_id",
    "content_datas": "$content_data",
    "file_name": "$file_name",
    "content_type": "$content_type"
}
EOF
            )

            # Check the response (optional)
            echo "Response from API: $response"
            echo " - $file_name has been attached to Ticket $number"
        done
    else
        echo "No files attached."
    fi
else
    # No creation of new Incident
    echo "Incident already created, no new incident will be created."
fi

exit 0

