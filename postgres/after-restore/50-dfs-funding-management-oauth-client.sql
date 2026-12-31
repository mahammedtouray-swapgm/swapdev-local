-- LOCAL ONLY. The OAuth client dfs-funding-management uses to call /oauth/check_token.
-- The auth server stores client secrets as written here; this secret exists only in the local stack
-- (docker-compose.yml FUNDING_AUTH_CLIENT_SECRET). Dev and production need their own client from ops.
INSERT INTO dfs_oauth.oauth_client_details
    (client_id, client_secret, scope, authorized_grant_types, authorities,
     access_token_validity, refresh_token_validity)
SELECT 'dfs-funding-management', 'fundingManagementLocalSecret', 'read', 'client_credentials', 'ROLE_TRUSTED_CLIENT',
       300, 0
WHERE NOT EXISTS (SELECT 1 FROM dfs_oauth.oauth_client_details WHERE client_id = 'dfs-funding-management');
