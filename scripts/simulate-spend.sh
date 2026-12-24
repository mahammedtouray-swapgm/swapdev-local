#!/bin/sh
# LOCAL DB ONLY. Records a SUCCESS transaction for a consumer, standing in for a biller payment the
# local stack cannot make (no airtime / CashPower / international biller locally).
# Only the transaction log row is written (what the incentive reads); wallet balances are not touched.
# Usage: ./scripts/simulate-spend.sh <consumerEntityId> [amount=50] [serviceId=8100]
#        serviceId: 8100 airtime, 9100 CashPower, 555/556 international
set -eu
ENTITY=${1:?consumer entity id}
AMOUNT=${2:-50}
SERVICE=${3:-8100}
TXN="AOISIM-$ENTITY-$(date +%s)"
docker exec -i dfs-local-db psql -U client_user -d swapdevdb -v ON_ERROR_STOP=1 -q <<SQL
INSERT INTO dfs_walletmgmt.t_wm_transaction_logs
SELECT (jsonb_populate_record(NULL::dfs_walletmgmt.t_wm_transaction_logs, to_jsonb(src) || jsonb_build_object(
          'txn_id', '$TXN', 'client_txn_id', '$TXN',
          'from_entity_id', $ENTITY, 'to_entity_id', NULL, 'service_id', $SERVICE, 'amount', $AMOUNT,
          'status', 'SUCCESS', 'insert_date', now(), 'txn_type', NULL,
          'reversal_txn_id', NULL, 'request_id', NULL, 'parent_txn_id', NULL))).*
FROM dfs_walletmgmt.t_wm_transaction_logs src
WHERE src.txn_id = '179746725445622';
SQL
echo "$TXN: consumer $ENTITY paid D$AMOUNT on service $SERVICE"
