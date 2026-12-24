#!/bin/sh
# LOCAL STACK ONLY. Registers test consumers as an agent through dfs-core's consumer/register/by-agent,
# the endpoint the agent app uses. dfs-core sets createdBy to the signed-in agent.
#   AGENT_MSISDN / AGENT_PIN_HASH   agent sign-in (PIN hash = md5(PIN + KEY_2), see MpinHashService)
#   AGENT_DEVICE                    device id bound to the agent (t_um_user_info.device_id)
#   CONSUMERS                       "msisdn:idNumber ..." to register (Identity Card, type 51)
set -eu
GW=${GW:-http://localhost:8000}
AGENT_MSISDN=${AGENT_MSISDN:-872769672}
AGENT_PIN_HASH=${AGENT_PIN_HASH:-a7feb66ec0416a8f7d89dee1367d73a2}   # PIN 2580
AGENT_DEVICE=${AGENT_DEVICE:-AOI-TEST-DEVICE}
CONSUMERS=${CONSUMERS:-"872769601:AOITEST-CNS-001 872769602:AOITEST-CNS-002 872769603:AOITEST-CNS-003"}

TOKEN=$(curl -s -m 60 -D - -o /dev/null -u "$AGENT_MSISDN:$AGENT_PIN_HASH" \
  "$GW/dfs-core/api/v1/user/login/mpin/$AGENT_DEVICE/0?entityType=84" | tr -d '\r' \
  | awk -F': ' 'tolower($1)=="x-auth-token"{print $2}')
[ -n "$TOKEN" ] || { echo "Agent sign-in failed"; exit 1; }
echo "agent signed in"

i=0
for c in $CONSUMERS; do
  i=$((i+1)); msisdn=${c%%:*}; idn=${c#*:}; now=$(date +%s)000
  printf '%s (%s) -> ' "$msisdn" "$idn"
  curl -s -m 90 -X POST "$GW/dfs-core/api/v1/user/consumer/register/by-agent" \
    -H "Authorization: Bearer $TOKEN" -H 'Content-Type: application/json' -d @- <<EOF | cut -c1-300
{
  "dfsCommonServiceRequest": {"surroundSystem": 29, "channelId": 22, "countryId": "1",
                              "requestId": "aoi-test-$msisdn-$now", "timestamp": $now},
  "dfsRequestInfo": {
    "entityType": 85, "entitySubType": 8, "creationMode": 90,
    "msisdn": $msisdn, "email": "aoi.test.$msisdn@example.com", "lang": 301,
    "firstName": "AOI", "lastName": "Consumer$i", "mpin": "1357", "gender": "F", "dob": "1995-05-05",
    "regionCode": 24, "address": "Banjul", "countryId": "1", "workId": "1", "occupation": "Trader",
    "nationality": "Gambian", "identityType": 51, "identityId": "$idn",
    "issuanceDate": "2024-01-01", "expiry": "2030-01-01",
    "idPhoto": "kyc/8f808192-eb5f-45a6-97c2-23b686f4e730.png"
  }
}
EOF
  echo
done
