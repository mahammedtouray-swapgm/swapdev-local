# Local user registration through the development database tunnel

This document records the verified local registration workflow and the issues I encountered while running the microservices with Docker Compose against the development PostgreSQL database.

## Architecture

The development database runs in Docker on the remote development server:

```text
remote server swap-postgres:5434 -> PostgreSQL:5432
```

The local SSH tunnel forwards the remote published port to my development machine:

```bash
ssh -N -L 0.0.0.0:5434:127.0.0.1:5434 \
  ubuntu@<DEV_SSH_HOST from .env> \
  -i ../swap-dev-server.pem
```

Containers connect to the tunneled database with:

```text
jdbc:postgresql://host.docker.internal:5434/swapdevdb
```

## Services used

The local flow required:

- `dfs-user-management`
- `dfs-login-management`
- `dfs-wallet-management`
- `dfs-otp-management`
- Redis
- the SMS sink (mocked sms service)
- Mailpit (mocked email service)

The database credentials used by the local Compose overrides were:

```text
database: swapdevdb
username: client_user
password: <DB_PASSWORD from .env>
```

## Registration flow

The intended flow is:

```text
dfs-core
  -> dfs-otp-management (validate OTP)
  -> dfs-user-management (create user)
      -> dfs-login-management (create MPIN/login record)
      -> dfs-wallet-management (create wallets)
```

The `dfs-core` request mapping did not pass `entitySubType` correctly to user management. Therefore, I test the registration directly against:

```text
POST http://localhost:8086/dfs-user-management/v1/user
```

The direct user-management payload used these important values:

```json
{
  "entityType": 85,
  "entitySubType": 8,
  "creationMode": 90,
  "countryId": "1",
  "regionCode": 24,
  "channelId": 22,
  "surroundSystem": 29
}
```

For a new registration, I use a fresh OTP when the OTP is part of the preceding core flow. I confirmed that OTP validation succeeded with the OTP management service, but failed registration attempts deleted the OTP.

## Important validation values

The DTO validation uses numeric codes rather than display labels:

| Field | Valid/tested value |
|---|---:|
| `entityType` | `85` |
| `entitySubType` | `8` |
| `channelId` | `22` |
| `surroundSystem` | `29` |
| `creationMode` | `90` |
| `language` / `lang` | `301` |
| `identityType` | `51` |
| `countryId` | `1` |
| `regionCode` | `24` |

`regionCode` must exist in `dfs_usermgmt.t_um_ma_region_master`.

### Malformed peer-service URLs

Though, I believed this malformed URLs (in my case) where intended for Kubernetes service names/identifiers

Some local properties prepended `http://` to values that already contained `http://`, producing URLs such as:

```text
http://http://dfs-login-management:8085/...
http://http://dfs-wallet-management:8087/...
```

I override the effective service URLs in the compose-file to be:

```text
http://dfs-login-management:8085/dfs-login-management/v1/login/mpin
http://dfs-wallet-management:8087/dfs-wallet-management/v1/wallet/all
```

## Database verification

User record:

```sql
SELECT entity_id, msisdn, email, username, status
FROM dfs_usermgmt.t_um_user_info
WHERE entity_id = 85000002271;
```

Login record:

```sql
SELECT entity_id, mpin_status, status
FROM dfs_loginmgmt.t_lm_user_login_details
WHERE entity_id = 85000002271;
```

Wallet records:

```sql
SELECT wallet_id, entity_id, wallet_type,
       current_bal, available_bal, reserve_bal
FROM dfs_walletmgmt.t_wm_wallet_info
WHERE entity_id = 85000002271
ORDER BY wallet_type;
```

The verified user had an active user record, a successful login-management record, and four GMD wallets for wallet types `1` through `4`.

## Email persistence issue

Although the direct registration request included an email address, the database stored `NULL` in `t_um_user_info.email`. The user-management persistence method populated other fields but did not copy the request email into the entity.

So, I had to correct the affected record directly with:

```sql
UPDATE dfs_usermgmt.t_um_user_info
SET email = 'mahammed.touray@mail.com'
WHERE entity_id = 85000002271;
```

This is a persistence defect, not a request-payload or database-connectivity issue.

## Operational cautions

- Direct user-management registration bypasses core OTP orchestration and core request mapping.
- A user row can be committed before login or wallet provisioning fails.
