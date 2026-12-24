-- LOCAL COPY ONLY. Test data for the Agent Onboarding Incentive in IMS.
--
--   Pool owner 70000009001 with main wallet 1000999001 (D1,000). Set IMS to pay from it:
--     agent.incentive.payout.pool-entity-id=70000009001, pool-wallet-id=1000999001, pool-user-type=70
--   Consumers 85000909001..005, registered by agent 84000001414 (wallet 1000008792) two hours ago,
--   KYC approved by back office, each with one D50 airtime purchase (AITEST-T1..T5) an hour ago.
--   IMS qualifies them on its next run and queues five D25 payouts for review.
--
-- Times are relative to when this runs, so a fresh restore always gives payouts to review.
-- Copies existing dev rows (admin 70000000224, consumer 85000002279, wallet 1000008792,
-- transaction 179746725445622) and changes the identifying fields.
-- Safe to run again: rows that already exist are left as they are.

DO $$
BEGIN
  IF NOT EXISTS (SELECT 1 FROM dfs_usermgmt.t_um_user_info WHERE entity_id = 70000000224)
     OR NOT EXISTS (SELECT 1 FROM dfs_usermgmt.t_um_user_info WHERE entity_id = 85000002279)
     OR NOT EXISTS (SELECT 1 FROM dfs_walletmgmt.t_wm_wallet_info WHERE wallet_id = 1000008792)
     OR NOT EXISTS (SELECT 1 FROM dfs_walletmgmt.t_wm_transaction_logs WHERE txn_id = '179746725445622') THEN
    RAISE NOTICE 'A source row is missing from this dump: some agent incentive test data was not created.';
  END IF;
END $$;

-- 1. Pool owner (admin-type user)
INSERT INTO dfs_usermgmt.t_um_user_info
SELECT (jsonb_populate_record(NULL::dfs_usermgmt.t_um_user_info, to_jsonb(src) || jsonb_build_object(
          'entity_id', 70000009001, 'msisdn', 7999001, 'first_name', 'Agent Incentive',
          'last_name', 'Pool (LOCAL TEST)', 'parent_id', NULL, 'status', 1, 'global_id', NULL, 'qr_code', NULL,
          'referral_code', NULL, 'ext_referral_code', NULL, 'payload', NULL,
          'created_by', 'local-incentive-test', 'insert_date', now()))).*
FROM dfs_usermgmt.t_um_user_info src
WHERE src.entity_id = 70000000224
  AND NOT EXISTS (SELECT 1 FROM dfs_usermgmt.t_um_user_info WHERE entity_id = 70000009001);

-- 2. Pool main wallet, D1,000
INSERT INTO dfs_walletmgmt.t_wm_wallet_info
SELECT (jsonb_populate_record(NULL::dfs_walletmgmt.t_wm_wallet_info, to_jsonb(src) || jsonb_build_object(
          'wallet_id', 1000999001, 'entity_id', 70000009001, 'wallet_type', 1,
          'current_bal', 1000, 'available_bal', 1000, 'negative_bal', 'N', 'status', 1,
          'wallet_name', 'E_MONEY_WALLET_70000009001'))).*
FROM dfs_walletmgmt.t_wm_wallet_info src
WHERE src.wallet_id = 1000008792
  AND NOT EXISTS (SELECT 1 FROM dfs_walletmgmt.t_wm_wallet_info WHERE wallet_id = 1000999001);

-- 3. Consumers 85000909001..005, registered by agent 84000001414 two hours ago
INSERT INTO dfs_usermgmt.t_um_user_info
SELECT (jsonb_populate_record(NULL::dfs_usermgmt.t_um_user_info, to_jsonb(src) || jsonb_build_object(
          'entity_id', 85000909000 + n, 'msisdn', 2209900 + n,
          'first_name', 'Incentive', 'last_name', 'Test Consumer ' || n,
          'created_by', '84000001414', 'parent_id', NULL, 'status', 1,
          'kyc_verified', 'Y', 'approved_by', '70000000225',
          'identity_id', encode(convert_to('AITEST-NID-00' || n, 'UTF8'), 'base64'),
          'global_id', NULL, 'qr_code', NULL, 'referral_code', NULL, 'ext_referral_code', NULL, 'payload', NULL,
          'insert_date', now() - interval '2 hour'))).*
FROM dfs_usermgmt.t_um_user_info src, generate_series(1, 5) n
WHERE src.entity_id = 85000002279
  AND NOT EXISTS (SELECT 1 FROM dfs_usermgmt.t_um_user_info WHERE entity_id = 85000909000 + n);

-- 4. One qualifying purchase each: D50 airtime (8100), an hour after registration
INSERT INTO dfs_walletmgmt.t_wm_transaction_logs
SELECT (jsonb_populate_record(NULL::dfs_walletmgmt.t_wm_transaction_logs, to_jsonb(src) || jsonb_build_object(
          'txn_id', 'AITEST-T' || n, 'client_txn_id', 'AITEST-T' || n,
          'from_entity_id', 85000909000 + n, 'to_entity_id', NULL, 'service_id', 8100, 'amount', 50,
          'status', 'SUCCESS', 'insert_date', now() - interval '1 hour', 'txn_type', NULL,
          'reversal_txn_id', NULL, 'request_id', NULL, 'parent_txn_id', NULL))).*
FROM dfs_walletmgmt.t_wm_transaction_logs src, generate_series(1, 5) n
WHERE src.txn_id = '179746725445622'
  AND NOT EXISTS (SELECT 1 FROM dfs_walletmgmt.t_wm_transaction_logs WHERE txn_id = 'AITEST-T' || n);
