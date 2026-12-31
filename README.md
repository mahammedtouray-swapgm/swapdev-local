# Local integration stack

Docker Compose stack for running the Swap services locally against a **copy** of the dev database.
It expects `afropay-wallet-core`, `afropay-wallet-micro` and `afropay-admin-backend` checked out next to `swapdev-local`.

## First-time setup

1. Copy `.env.example` to `.env` and fill it in. `.env` is git-ignored.
2. Put the dev server SSH key where `DEV_SSH_KEY` points (default `../swap-dev-server.pem`). It is only needed for `db-tunnel`.
3. Load the dev data into the local database:
   - macOS / Linux: `aws sso login --profile swapdev`, then `./postgres/refresh-dev-dump.sh --restore`.
     It opens its own EC2 Instance Connect tunnel (dev DB on localhost:5433, never 5434), dumps in a
     read-only session, closes the tunnel and restores into `dfs-local-db`. Set `DEV_DB_USER` and
     `DEV_DB_PASSWORD` in `.env`, or type them when asked. `--help` lists the options.
   - Windows: `.\postgres\refresh-dev-dump.ps1 -Restore` (through the old `db-tunnel`).
   Both run `postgres/after-restore/*.sql` and restart IMS and dfs-funding-management so their Flyway
   migrations recreate their schemas.
4. Build the service JARs with Maven, then `docker compose up -d`.

## Databases

| | Host port | What it is |
|---|---|---|
| `postgres` (`dfs-local-db`) | 5434 | Local copy of the dev database. Every service uses this one. |
| `db-tunnel` | 5433 | The **real** dev database over SSH. Only for taking dumps; never write to it. |

`postgres/after-restore/*.sql` runs after each restore, for local changes that dev does not have.
IMS creates its own tables through Flyway, and the refresh script restarts it after a restore so that happens.

## Services

Private services are only on the internal `backend` network: no port on the Mac, no internet. Everything
goes through **edge**:

| Port | What |
|---|---|
| http://localhost:8000/&lt;service&gt;/... | The app, the admin dashboard and your tools: `dfs-core`, `dfs-authorization-server`, `dfs-user-management`, `dfs-wallet-management`, `mfs-user-management`, `mfs-wallet-management`, `dfs-funding-management`; api2 paths (`/subscriber`, `/community`, `/agent`, `/ocassion`) go to the dev server's wallet-cms when `API2_UPSTREAM` is set, else 503 |
| http://localhost:8001 (this Mac only) | Crossmint webhooks only, for `ngrok http 8001`. Every other path is 404 |
| localhost:5434 (this Mac only) | postgres, for psql and the refresh script |

Only `dfs-funding-management` (Crossmint, Base Sepolia) and `dfs-config-server` (GitHub) are also on
`public`, without a port. For a service edge does not route: `docker compose exec <service> wget -qO- http://localhost:<port>/...`,
and logs with `docker compose logs -f <service>` (the sink's SMS codes too).

## Consumer app on this machine (log in, Home, Fund wallet)

`./funding-stack.sh` builds the missing Java 8 JARs (JDK 8 via `/usr/libexec/java_home -v 1.8`) and starts
only: postgres, redis, sink, mailpit, edge, dfs-authorization-server, dfs-user-management,
dfs-login-management, dfs-wallet-management, dfs-otp-management, dfs-core, dfs-funding-management,
dfs-service-management, dfs-balance-transfer and dfs-limit-capping. The last three move the dalasi of a funded
order (from the local card funding pool, `postgres/after-restore/70-card-funding-pool.sql`); Send money uses
them too.
`--down` stops them all. The app's settings are in its README. A new simulator device needs an SMS code: it
is in `docker compose logs sink`. dfs-core's own calls to `wallet-cms:8090` also go to the borrowed api2.

Not in this stack yet: Credit and Bills (dfs-spice-biller-gateway, dfs-accounting-service; they call
Gamswitch's test API).

**Test customer for Fund wallet:** `830000101`, same PIN as consumer 85000002263
(`postgres/after-restore/60-local-test-consumer-abroad.sql`). It logs in as a Gambian-format number,
and locally only the funding service reads 2208300… as Germany, so it pays in EUR. Gambian numbers
cannot fund by card.

More detail per service is in `endpoints.md` and `docs/`.

## Tokens

`.\mint-token.ps1 -EntityId <id> -EntityType <type> [-PermissionsJson '{...}']` gets a local access token for any test user from the local auth server, without the password step. Local stack only.

## dfs-funding-management

`./funding-stack.sh` (or `docker compose up -d --build dfs-funding-management` once the others run).

- Built inside Docker with Java 21 (`Dockerfile.java21`); no host JDK needed.
- Own schema `dfs_funding_mgmnt` (tables `t_fm_*`), created by Flyway when it starts. After a restore the
  refresh script restarts it and adds sample rates; on a database it migrated for the first time run
  `./postgres/refresh-dev-dump.sh --seed-funding`.
- Logs in through `dfs-authorization-server` with the local-only OAuth client `dfs-funding-management`
  (`postgres/after-restore/50-dfs-funding-management-oauth-client.sql`), and accepts tokens issued to
  `apiClient`, which `mint-token.ps1` uses. Only consumers (entity type 85) with a number in an open
  country are allowed; Gambian numbers are refused by design.
- Locally the limits stay under Crossmint staging's $10 per order: minimum $1, $10 per payment, $50 a day.
- Crossmint: put `CROSSMINT_PROJECT_ID`, `CROSSMINT_SERVER_API_KEY` and `CROSSMINT_WEBHOOK_SECRET` (the
  `whsec_…` signing key of the webhook endpoint, from the Crossmint console) in this folder's env file.
  `ngrok http 8001`, then register `<ngrok URL>/dfs-funding-management/webhooks/crossmint`.
- Step 5: `TREASURY_ADDRESS` (a Base Sepolia test wallet you control) turns on the PIN confirm and the
  treasury check. The PIN is checked by dfs-login-management, with the normal PIN lock.

```sh
TOKEN=$(curl -s -X POST -u apiClient:apiClientSecret \
  -H 'userData: 85000000001' -H 'userDataJson: {"entityId":"85000000001","entityType":"85","permissions":{}}' \
  'http://localhost:8000/dfs-authorization-server/oauth/token?grant_type=password&username=authorizationServer&password=authorizationPassword' \
  | sed -n 's/.*"access_token":"\([^"]*\)".*/\1/p')
curl -s -H "Authorization: Bearer $TOKEN" http://localhost:8000/dfs-funding-management/fund/config
curl -s -X POST -H "Authorization: Bearer $TOKEN" -H 'Idempotency-Key: local-test-0001' \
  -H 'Content-Type: application/json' -d '{"amount":10.00,"currency":"USD"}' \
  http://localhost:8000/dfs-funding-management/fund/quotes
```

## Keep local runs local

- Some services' `application-local.properties` point at the **real dev server**. Compose overrides those addresses to local services.
- `incentive-management-system` is also kept on the internal `backend` network, so it cannot reach the internet at all. Do the same for any service that can move money.
- Java services on both `backend` and `public` *can* reach the internet. Check a service's outside URLs before running payment flows.
- Only one Agent Onboarding Incentive engine may run: IMS. Leave `agent.incentive.*` off in `dfs-wallet-management`.

## Remote config (optional)

`dfs-config-server` runs only with the `remote-config` profile. `bash docker.run.service.sh --auth` fills its GitHub credentials from `gh` without printing them.
