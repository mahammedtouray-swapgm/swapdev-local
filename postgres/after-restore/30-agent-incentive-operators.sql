-- LOCAL COPY ONLY. Two dashboard operators for testing the Agent Onboarding Incentive:
--
--   username             password        can do
--   incentive.reviewer   Reviewer@2026   see the report and the payouts (report VIEW); no approve/reject
--   incentive.approver   Approver@2026   also approve, reject and retry payouts (incentiveManagement RW)
--
-- Both are copies of admin operator 70000000254 with their own name, contact details and permissions.
-- Passwords are stored as dfs-core stores them: md5(password + Utils SALT), as hex.
-- Safe to run again: existing operators are left as they are (delete them first to recreate).

DO $$
BEGIN
  IF NOT EXISTS (SELECT 1 FROM dfs_usermgmt.t_um_user_info WHERE entity_id = 70000000254)
     OR NOT EXISTS (SELECT 1 FROM dfs_loginmgmt.t_lm_user_login_details WHERE entity_id = 70000000254) THEN
    RAISE NOTICE 'Operator 70000000254 is not in this dump: the incentive test operators were not created.';
  END IF;
END $$;

WITH op (entity_id, username, msisdn, last_name, permissions) AS (VALUES
  (70000009101, 'incentive.reviewer', 7999101, 'Reviewer (LOCAL TEST)',
     '{"dashboard":"VIEW","report":"VIEW"}'),
  (70000009102, 'incentive.approver', 7999102, 'Approver (LOCAL TEST)',
     '{"dashboard":"VIEW","report":"VIEW","incentiveManagement":"RW"}')
)
INSERT INTO dfs_usermgmt.t_um_user_info
SELECT (jsonb_populate_record(NULL::dfs_usermgmt.t_um_user_info, to_jsonb(src) || jsonb_build_object(
          'entity_id', op.entity_id, 'username', op.username, 'msisdn', op.msisdn,
          'email', op.username || '@local.test', 'sms_address', op.msisdn,
          'first_name', 'Incentive', 'middle_name', NULL, 'last_name', op.last_name,
          'permissions', op.permissions, 'parent_id', NULL,
          -- dfs-core reads the operator's permissions at sign-in from payload.dfsRequestInfo, so the
          -- payload is rebuilt with this operator's own details and permissions.
          'payload', jsonb_set(jsonb_set(jsonb_set(jsonb_set(jsonb_set(src.payload::jsonb,
                       '{dfsRequestInfo,userName}', to_jsonb(op.username)),
                       '{dfsRequestInfo,email}', to_jsonb(op.username || '@local.test')),
                       '{dfsRequestInfo,smsAddress}', to_jsonb(op.msisdn)),
                       '{dfsRequestInfo,createdBy}', to_jsonb('local-incentive-test'::text)),
                       '{dfsRequestInfo,permissions}', to_jsonb(op.permissions))::text,
          'global_id', NULL, 'qr_code', NULL, 'referral_code', NULL, 'ext_referral_code', NULL,
          'profile_pic', NULL, 'status', 1, 'created_by', 'local-incentive-test',
          'insert_date', now(), 'last_modified_date', now()))).*
FROM op
JOIN dfs_usermgmt.t_um_user_info src ON src.entity_id = 70000000254
WHERE NOT EXISTS (SELECT 1 FROM dfs_usermgmt.t_um_user_info u WHERE u.entity_id = op.entity_id);

WITH op (entity_id, password, rn) AS (VALUES
  (70000009101, '8c8efb250732999c7a8e82c71a37b2bd', 1),   -- Reviewer@2026
  (70000009102, '11a93cfcbee7c99506cd6cb0cf96fe88', 2)    -- Approver@2026
)
INSERT INTO dfs_loginmgmt.t_lm_user_login_details
SELECT (jsonb_populate_record(NULL::dfs_loginmgmt.t_lm_user_login_details, to_jsonb(src) || jsonb_build_object(
          -- From the sequence dfs-login-management uses, so its next sign-up cannot collide.
          'id', nextval('dfs_loginmgmt.t_lm_user_login_details_seq'),
          'entity_id', op.entity_id, 'password', op.password, 'old_password', NULL,
          'security_q_a', NULL, 'mpin', NULL, 'old_mpin', NULL, 'device_id', NULL, 'device_ip', NULL,
          'password_retry_count', 0, 'password_status', 1, 'status', 1, 'last_login', NULL,
          'password_last_modified', now(), 'last_update_date', now()))).*
FROM op
JOIN dfs_loginmgmt.t_lm_user_login_details src ON src.entity_id = 70000000254
WHERE NOT EXISTS (SELECT 1 FROM dfs_loginmgmt.t_lm_user_login_details l WHERE l.entity_id = op.entity_id);
