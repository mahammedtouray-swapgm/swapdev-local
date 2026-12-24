#!/bin/sh
# Creates the AOI test main agent on the DEV server, the same way the dashboard's Add Agent form does:
#   1. verifyMsisdn   2. upload the ID photo (type idPhoto)   3. userRegistration
# Needs DEV_TOKEN: a dev admin token (X-AUTH-TOKEN from /dfs-core/api/v1/user/login/password).
# Usage: DEV_TOKEN=... ./scripts/create-dev-test-agent.sh
set -eu

API2=${DEV_API2:-http://54.217.66.15}
UM=$API2/mfs-user-management
MSISDN=${AGENT_MSISDN:-872769672}
ENTITY_TYPE=84            # agent
ENTITY_SUB_TYPE=10        # main agent (as other main agents on dev)
LOGIN_ID=${AGENT_LOGIN_ID:-aoi.test.agent}
ID_NUMBER=${AGENT_ID_NUMBER:-AOITEST-AGENT-0001}
: "${DEV_TOKEN:?set DEV_TOKEN to a dev admin token}"

H1="Authorization: bearer $DEV_TOKEN"
H2="Content-Type: application/json"
H3="Accept: application/json"
now=$(date +%s)000

echo "== 1. verifyMsisdn $MSISDN"
curl -sS -X POST -H "$H1" -H "$H3" -H "language: ENG" -H "locale: en" \
  "$UM/userManagement/verifyMsisdn/$MSISDN/$ENTITY_TYPE" -d ''
echo

if [ -n "${ID_PHOTO:-}" ]; then
  echo "== 2. reuse ID photo $ID_PHOTO (local stacks cannot upload to S3)"
else
echo "== 2. upload ID photo"
# 1x1 PNG: dev only needs a stored file for the registration's idPhoto path.
PNG=iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mP8z8BQDwAEhQGAhKmMIQAAAABJRU5ErkJggg==
UP=$(curl -sS -X POST -H "$H1" -H "$H2" -H "$H3" -H "language: ENG" -H "locale: en" \
  "$UM/commonUtilities/multipart/upload" \
  -d "{\"msisdn\":\"$MSISDN\",\"entityType\":$ENTITY_TYPE,\"ext\":\"png\",\"upload\":[{\"ext\":\"png\",\"image\":\"$PNG\",\"type\":\"idPhoto\"}]}")
echo "$UP"
ID_PHOTO=$(printf '%s' "$UP" | grep -o '"imageName" *: *"[^"]*"' | head -1 | sed 's/.*: *"\(.*\)"/\1/')
[ -n "$ID_PHOTO" ] || { echo "No imageName in the upload reply; stopping before registration."; exit 1; }
echo "idPhoto path: $ID_PHOTO"
fi

echo "== 3. userRegistration"
curl -sS -X POST -H "$H1" -H "$H2" -H "$H3" -H "language: ENG" -H "locale: en" \
  "$UM/userManagement/userRegistration" -d @- <<EOF
{
  "mfsCommonServiceRequest": {
    "mfsAssistedTransaction": {"accessCode": null, "assistedEntityId": null, "assistedMode": null},
    "mfsSourceInfo": {"channelId": 22, "entityId": null, "entityType": null, "mpin": null, "msisdn": null, "surroundSystem": 3},
    "mfsTransactionInfo": {"requestId": $now, "serviceType": "0", "timestamp": $now}
  },
  "mfsOptionalInfo": {"info": []},
  "mfsRequestInfo": {
    "entityId": null,
    "address": "Banjul",
    "aggrementCooperation": {"domainType": "", "mdr": 0, "promtion": "", "settlement": "", "fixedValue": 0, "percentageValue": 0, "minValue": 0, "maxValue": 0},
    "altEmail": "", "altMobNo": "",
    "bankDetails": {"bankName": "", "benificiaryAccount": "", "benificiaryName": "", "benificiaryType": null, "bin": "", "maxLimit": null, "nickName": ""},
    "gpsCoordinates": "", "latitude": "", "longitude": "",
    "bankName": "", "accountNumber": "", "accountName": "",
    "businessName": "AOI Test Shop", "businessType": "Retail",
    "businessRegCertificateNumber": "", "businessRegCertificatePhoto": "",
    "tinNumber": "", "tinCertificatePhoto": "",
    "cityId": null, "cityName": "Banjul", "countryId": "1",
    "creationMode": 92, "cug": null,
    "dob": "1990-01-01", "placeOfBirth": "Banjul", "email": "",
    "entitySubType": $ENTITY_SUB_TYPE, "entityType": "$ENTITY_TYPE",
    "fatherName": "", "firstName": "AOI", "middleName": "", "lastName": "TestAgent",
    "fnfStatus": null, "gender": "M", "hirProfileId": null,
    "identityId": "$ID_NUMBER", "identityType": 51,
    "idPhoto": "$ID_PHOTO", "idPhotoSelfie": "", "kycBackPhoto": null,
    "lang": 301, "loginId": "$LOGIN_ID",
    "mobOperator": null, "motherName": "", "mpin": null, "msisdn": "$MSISDN",
    "parentId": "", "mid": null, "password": null, "poc": "", "proficePic": null,
    "promoCode": null, "referralCode": null,
    "regionCode": 2, "regionName": "BANJUL CENTRAL",
    "siup": "", "settlementAccount": {"bankDetails": {"bankName": "", "benificiaryAccount": "", "benificiaryName": "", "benificiaryType": null, "bin": "", "maxLimit": null, "nickName": ""}},
    "taxNumber": "", "userMnoType": null, "userName": null,
    "userSegment": "1", "segmentName": "Banjul",
    "wna": "", "wni": "", "workId": "", "workName": "", "occupation": "Agent",
    "nationality": "GM", "issuanceDate": ""
  }
}
EOF
echo
