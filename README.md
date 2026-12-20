# Local integration stack

Docker Compose stack for running the Swap services locally against a **copy** of the dev database.
It expects `afropay-wallet-core`, `afropay-wallet-micro` and `afropay-admin-backend` checked out next to `.dev.dfs`.

## First-time setup

1. Copy `.env.example` to `.env` and fill it in. `.env` is git-ignored.
2. Put the dev server SSH key where `DEV_SSH_KEY` points (default `../swap-dev-server.pem`). It is only needed for `db-tunnel`.
3. Load the dev data into the local database:
   `.\postgres\refresh-dev-dump.ps1 -Restore`. This takes a read-only dump through the tunnel, then restores it into `dfs-local-db`. See the script's help.
4. Build the service JARs with Maven, then `docker compose up -d`.

## Databases

| | Host port | What it is |
|---|---|---|
| `postgres` (`dfs-local-db`) | 5434 | Local copy of the dev database. Every service uses this one. |
| `db-tunnel` | 5433 | The **real** dev database over SSH. Only for taking dumps; never write to it. |

`postgres/after-restore/*.sql` runs after each restore, for local changes that dev does not have.
IMS creates its own tables through Flyway, and the refresh script restarts it after a restore so that happens.

## Services

| Service | Host URL |
|---|---|
| edge (nginx: dashboard routes) | http://localhost:8000 |
| dfs-core | http://localhost:8800/dfs-core |
| dfs-authorization-server | http://localhost:8082/dfs-authorization-server |
| dfs-otp-management | http://localhost:8084/dfs-otp-management |
| dfs-login-management | http://localhost:8085/dfs-login-management |
| dfs-user-management | http://localhost:8086/dfs-user-management |
| dfs-wallet-management | http://localhost:8087/dfs-wallet-management |
| dfs-service-management | http://localhost:8088/dfs-service-management |
| dfs-kyc-management | http://localhost:8089/dfs-kyc-management |
| dfs-balance-transfer | http://localhost:9096/dfs-balance-transfer |
| dfs-limit-capping | http://localhost:9097/dfs-limitCapping-management |
| incentive-management-system | http://localhost:8099/incentive-management-system |
| mfs-user-management (admin) | http://localhost:9085 |
| mfs-wallet-management (admin) | http://localhost:9086 |
| Redis (password `localdev`) | localhost:6380 |
| Mailpit | http://localhost:8025 |
| farex (face API mock) | http://localhost:8090 |
| sink (SMS / ANQA / CMS stand-in) | `docker compose logs -f sink` |

More detail per service is in `endpoints.md` and `docs/`.

## Tokens

`.\mint-token.ps1 -EntityId <id> -EntityType <type> [-PermissionsJson '{...}']` gets a local access token for any test user from the local auth server, without the password step. Local stack only.

## Keep local runs local

- Some services' `application-local.properties` point at the **real dev server**. Compose overrides those addresses to local services.
- `incentive-management-system` is also kept on the internal `backend` network, so it cannot reach the internet at all. Do the same for any service that can move money.
- Java services on both `backend` and `public` *can* reach the internet. Check a service's outside URLs before running payment flows.
- Only one Agent Onboarding Incentive engine may run: IMS. Leave `agent.incentive.*` off in `dfs-wallet-management`.

## Remote config (optional)

`dfs-config-server` runs only with the `remote-config` profile. `bash docker.run.service.sh --auth` fills its GitHub credentials from `gh` without printing them.
