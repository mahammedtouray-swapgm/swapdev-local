-- LOCAL ONLY. What dfs-funding-management needs to add the dalasi to a customer's wallet (build
-- step 6). Dev and production get their own from ops and finance; these ids are local choices.
--
--   service 9001 "Card funding"   zero fee and no commission, a copy of Deposit (service 505) and its rule set,
--                                 offered to the same service groups
--   entity 86009090001            "Swap Card Funding", a merchant: the sender of every credit,
--                                 so dfs-balance-transfer's unique (from_entity_id, request_id)
--                                 refuses a second debit of the same order at any time
--   wallet type 124 + wallet 124000000001
--                                 the GMD pool the credits come from; never negative, so an empty
--                                 pool refuses a credit instead of overdrawing. Local balance only.
--
-- Settings (swapdev-local docker-compose.yml): FUNDING_CREDIT_SERVICE_ID=9001,
-- FUNDING_CREDIT_FROM_ENTITY_ID=86009090001, FUNDING_CREDIT_FROM_WALLET_ID=124000000001,
-- FUNDING_CREDIT_FROM_WALLET_TYPE=124.

DO $$
DECLARE
    service_template  CONSTANT bigint := 505;           -- Deposit, zero fee
    service           CONSTANT bigint := 9001;
    merchant_template bigint;
    owner             CONSTANT bigint := 86009090001;
    pool              CONSTANT bigint := 124000000001;
    rule_template     bigint;
    new_rule          CONSTANT bigint := 9001;
BEGIN
    -- The service, its zero-fee rule set and its service groups.
    IF NOT EXISTS (SELECT 1 FROM dfs_servicemgmt.t_sm_service_master WHERE service_txn_id = service) THEN
        CREATE TEMP TABLE new_service ON COMMIT DROP AS
            SELECT * FROM dfs_servicemgmt.t_sm_service_master WHERE service_txn_id = service_template;
        UPDATE new_service SET id = service, service_txn_id = service, service_name = 'Card funding',
                               service_desc = 'Wallet funded by card (dfs-funding-management)',
                               insert_date = now(), last_modify_date = now();
        INSERT INTO dfs_servicemgmt.t_sm_service_master SELECT * FROM new_service;
    END IF;

    SELECT rule_set_id INTO rule_template FROM dfs_servicemgmt.t_sm_service_group_mapping
     WHERE service_txn_id = service_template AND status = 1 ORDER BY id LIMIT 1;
    IF NOT EXISTS (SELECT 1 FROM dfs_servicemgmt.t_sm_rule_set_master WHERE rule_set_id = new_rule) THEN
        CREATE TEMP TABLE new_rule_set ON COMMIT DROP AS
            SELECT * FROM dfs_servicemgmt.t_sm_rule_set_master WHERE rule_set_id = rule_template;
        UPDATE new_rule_set SET rule_set_id = new_rule, service_txn_id = service,
                                rule_set_name = 'Card funding rule', remarks = 'local: zero fee',
                                slabs_details_json = replace(replace(slabs_details_json,
                                    '"ruleSetId":' || rule_template, '"ruleSetId":' || new_rule),
                                    '"serviceId":' || service_template, '"serviceId":' || service),
                                created_date = now(), modify_date = now();
        INSERT INTO dfs_servicemgmt.t_sm_rule_set_master SELECT * FROM new_rule_set;
    END IF;
    -- No commission either: Deposit pays the sender 1% (1 to 2 GMD), and dfs-balance-transfer then
    -- needs a commission wallet the pool owner does not have. The pool earns nothing on a credit.
    UPDATE dfs_servicemgmt.t_sm_rule_set_master
       SET slabs_details_json = regexp_replace(slabs_details_json, '"commission":\{[^}]*\}',
               '"commission":{"fixedValue":"0","percentageValue":"0","minValue":"0","maxValue":"0","isInteger":true,"wallet":"2"}', 'g'),
           remarks = 'local: zero fee, no commission'
     WHERE rule_set_id = new_rule;

    IF NOT EXISTS (SELECT 1 FROM dfs_servicemgmt.t_sm_service_group_mapping WHERE service_txn_id = service) THEN
        INSERT INTO dfs_servicemgmt.t_sm_service_group_mapping (id, service_group_id, rule_set_id, service_txn_id, status)
        SELECT 900000 + row_number() OVER (ORDER BY id), service_group_id, new_rule, service, status
          FROM dfs_servicemgmt.t_sm_service_group_mapping WHERE service_txn_id = service_template;
    END IF;

    -- The owner: a copy of an active merchant, with its own id, number and name.
    IF NOT EXISTS (SELECT 1 FROM dfs_usermgmt.t_um_user_info WHERE entity_id = owner) THEN
        SELECT entity_id INTO merchant_template FROM dfs_usermgmt.t_um_user_info
         WHERE entity_id BETWEEN 86000000000 AND 86999999999 AND status = 1 ORDER BY entity_id LIMIT 1;
        IF merchant_template IS NULL THEN
            RAISE NOTICE 'card funding pool: no active merchant in this dump to copy, skipped';
            RETURN;
        END IF;
        CREATE TEMP TABLE new_owner ON COMMIT DROP AS
            SELECT * FROM dfs_usermgmt.t_um_user_info WHERE entity_id = merchant_template;
        UPDATE new_owner SET entity_id = owner, msisdn = 869090001, first_name = 'Swap',
                             middle_name = NULL, last_name = 'Card Funding', username = NULL,
                             email = NULL, global_id = NULL, parent_id = NULL,
                             qr_code = upper(substr(md5('local-card-funding-' || owner), 1, 27)),
                             insert_date = now();
        INSERT INTO dfs_usermgmt.t_um_user_info SELECT * FROM new_owner;
    END IF;

    -- The GMD pool.
    INSERT INTO dfs_walletmgmt.t_wm_ma_wallet_type (wallet_type, negative_bal, status, wallet_type_name)
    SELECT 124, 'false', 1, 'Card funding pool'
    WHERE NOT EXISTS (SELECT 1 FROM dfs_walletmgmt.t_wm_ma_wallet_type WHERE wallet_type = 124);

    IF NOT EXISTS (SELECT 1 FROM dfs_walletmgmt.t_wm_wallet_info WHERE wallet_id = pool) THEN
        CREATE TEMP TABLE new_pool ON COMMIT DROP AS
            SELECT * FROM dfs_walletmgmt.t_wm_wallet_info WHERE wallet_id = 122000000001;
        UPDATE new_pool SET wallet_id = pool, wallet_name = 'CARD_FUNDING_POOL', wallet_desc = 'Card funding pool (local)',
                            wallet_type = 124, entity_id = owner, currency = 'GMD', negative_bal = 'N',
                            available_bal = 1000000.00, current_bal = 1000000.00, op_bal = 1000000.00,
                            reserve_bal = 0, lien_amount = 0,
                            cr_amt_td = 0, dr_amt_td = 0, cr_txn_count_td = 0, dr_txn_count_td = 0,
                            last_amount_cr = NULL, last_amount_dr = NULL, last_cr_date = NULL, last_dr_date = NULL,
                            status = 1, insert_date = now(), last_modify_date = now();
        INSERT INTO dfs_walletmgmt.t_wm_wallet_info SELECT * FROM new_pool;
    END IF;
END $$;
