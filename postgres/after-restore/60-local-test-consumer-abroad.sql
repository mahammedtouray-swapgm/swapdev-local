-- LOCAL ONLY. A consumer the funding service treats as living in Germany, for trying Fund wallet in
-- the app. The app only logs in with Gambian 9-digit numbers, and Gambian numbers cannot fund by
-- card, so:
--   * the customer logs in as 830000101 (a Gambian-format test number), and
--   * the funding service's dial-code table maps 2208300… (test numbers 8300xxxxx) to Germany, here only (longest prefix
--     wins over 220 = Gambia). Never copy this mapping to dev or production.
--
-- The customer is a copy of consumer 85000002263 (profile, login and PIN, wallets) with its own
-- entity ID 85000909101, number, email and empty wallets. Its PIN is the same as that consumer's:
-- the PIN hash does not depend on the customer. Does nothing when the template is not in the dump.

DO $$
DECLARE
    template CONSTANT bigint := 85000002263;
    entity   CONSTANT bigint := 85000909101;
    number   CONSTANT bigint := 830000101;
BEGIN
    IF NOT EXISTS (SELECT 1 FROM dfs_usermgmt.t_um_user_info WHERE entity_id = template) THEN
        RAISE NOTICE 'test consumer: template % not in this dump, skipped', template;
        RETURN;
    END IF;

    IF NOT EXISTS (SELECT 1 FROM dfs_usermgmt.t_um_user_info WHERE entity_id = entity) THEN
        CREATE TEMP TABLE new_user ON COMMIT DROP AS
            SELECT * FROM dfs_usermgmt.t_um_user_info WHERE entity_id = template;
        UPDATE new_user SET entity_id = entity, msisdn = number,
                            first_name = 'Local', middle_name = NULL, last_name = 'Germany Test',
                            username = NULL, email = 'local.germany.test@example.com',
                            global_id = NULL,
                            qr_code = upper(substr(md5('local-test-' || entity), 1, 27)),
                            insert_date = now();
        INSERT INTO dfs_usermgmt.t_um_user_info SELECT * FROM new_user;
    END IF;

    IF NOT EXISTS (SELECT 1 FROM dfs_loginmgmt.t_lm_user_login_details WHERE entity_id = entity) THEN
        CREATE TEMP TABLE new_login ON COMMIT DROP AS
            SELECT * FROM dfs_loginmgmt.t_lm_user_login_details WHERE entity_id = template LIMIT 1;
        -- Far above the ids Hibernate hands out from t_lm_user_login_details_seq.
        UPDATE new_login SET id = 900000 + (entity % 100000), entity_id = entity,
                             fb_token = NULL, google_token = NULL, prodigi_token = NULL,
                             mpin_retry_count = 0, mpin_block_time = NULL, password_retry_count = 0;
        INSERT INTO dfs_loginmgmt.t_lm_user_login_details SELECT * FROM new_login;
    END IF;

    IF NOT EXISTS (SELECT 1 FROM dfs_walletmgmt.t_wm_wallet_info WHERE entity_id = entity) THEN
        CREATE TEMP TABLE new_wallets ON COMMIT DROP AS
            SELECT * FROM dfs_walletmgmt.t_wm_wallet_info WHERE entity_id = template;
        -- Wallet ids are a type digit (1 e-money, 2 commission, 3 loyalty, 4 rmoney) and a number.
        UPDATE new_wallets SET wallet_id = (wallet_id / 1000000000) * 1000000000 + (entity % 1000000),
                               wallet_name = replace(wallet_name, template::text, entity::text),
                               entity_id = entity,
                               available_bal = 0, current_bal = 0, op_bal = 0, reserve_bal = 0,
                               lien_amount = 0, negative_bal = 0,
                               cr_amt_td = 0, dr_amt_td = 0, cr_txn_count_td = 0, dr_txn_count_td = 0,
                               last_amount_cr = NULL, last_amount_dr = NULL,
                               last_cr_date = NULL, last_dr_date = NULL,
                               insert_date = now(), last_modify_date = now();
        INSERT INTO dfs_walletmgmt.t_wm_wallet_info SELECT * FROM new_wallets;
    END IF;

    -- The funding schema exists once dfs-funding-management has started (Flyway).
    IF to_regclass('dfs_funding_mgmnt.t_fm_country_dial_codes') IS NOT NULL THEN
        INSERT INTO dfs_funding_mgmnt.t_fm_country_dial_codes (prefix, iso2)
        SELECT '2208300', 'DE'
        WHERE NOT EXISTS (SELECT 1 FROM dfs_funding_mgmnt.t_fm_country_dial_codes WHERE prefix = '2208300');
    ELSE
        RAISE NOTICE 'test consumer: funding schema not created yet; run this file again after it starts';
    END IF;
END $$;
