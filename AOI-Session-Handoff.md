# Agent Onboarding Incentive (AOI): session handoff

Written 24 Dec 2026, for continuing on another PC. To pick up, open Claude Code in the `swapgm` workspace and say: "read AOI-Session-Handoff.md and continue".

## 1. What the programme is (final rules)

An agent earns **D50** when a consumer they (or their tellers) registered meets all of these:

- **KYC:** verified (`kyc_verified='Y'`), and not approved by the onboarding agent or their staff.
- **National ID:** a unique National ID, identity type **51** (Identity Card).
- **Spend:** at least **D50** (net of refunds) on airtime **8100**, CashPower **9100** or international **555/556**, within **24 hours** of registration.

Caps and limits:

- **Daily cap:** 15 rewards per agent per day are paid automatically. Rewards over that are **held for review**.
- **Phase cap:** 1,000 rewards (D50,000 budget). Held rewards keep their place in the cap.
- **End date:** the programme ends on 15 Jan 2027.
- **Exclusions:** marketer **877222022** and every account under it.
- **Payout route:** from the Finance pool wallet to the agent's main wallet, using the no-fee bulk channel (channel 22, surround system 3).

The FD confirmed these on 21 Dec 2026: KYC required, D50 (raised from D25), and automatic payout within the cap.

## 2. Where the code lives

| Repo | Branch | Latest commit | PR | Status |
|---|---|---|---|---|
| afropay-wallet-micro (IMS, `incentive-management-system`) | `feat/agent-onboarding-incentive` | `f4a3ba36` | #136 | **Merged** into development |
| afropay-admin-backend (`mfs-wallet-management`, proxy) | `feat/agent-onboarding-incentive` | `375f6752` | #39 | **Merged** into development |
| admin-dashboard | `feat/agent-onboarding-incentive--fixed` | `6cce225` | #146 | **Merged** into development (`80ea166`) |
| admin-dashboard (KYC import fix) | `fix/kyc-missing-omit-blank-segment-import` | `4474989` | #151 | Not confirmed; check it is merged |

As of 24 Dec, everything is merged into `development` on the remote. Work from `development`; the feature branches are done. (On 24 Dec, `gh pr view` failed with "Could not resolve to a Repository"; run `gh auth status` and `gh auth refresh` if it happens again.)

### IMS design (afropay-wallet-micro)

- **Package:** `com.swap.ims.agentincentive`. Tables are in schema `dfs_incentive_mgmt`, created by Flyway V32 (tracking), V33 (payout) and **V34** (`pool_entity_id` on payout, which applies on the next IMS start).
- **Scheduler:** runs every 5 minutes. Tracking and payout have separate switches, and both are off by default.
- **Payout statuses:** PENDING_REVIEW, APPROVED, PAYING, PAID, FAILED, BLOCKED, MANUAL_CHECK, REJECTED, CANCELLED.
- **Request ids:** `AOI-<id>-<attempt>`, with up to 3 attempts. A transfer with no clear outcome is settled from the transaction log after 30 minutes, so nothing is paid twice.
- **API:** `/api/v1/agent-incentive/*`. Reads need `report:VIEW`. Approve, reject, retry and exclusion changes need `incentiveManagement` WRITE (that permission is only for approvals and exclusions). IMS records the operator from the token through `check_token`.
- **`/payouts` rows:** each row now includes the agent's name and phone, the consumer's name and phone, `registeredAt`, `registeredBy`, and the qualifying transaction (id, service, amount, time).
- **Tests:** 111 pass. They need Docker for Testcontainers.

### Build and test commands

- **IMS:**
  - Run `mvn` directly; the module has no mvnw.
  - `JAVA_HOME="C:/Program Files/Microsoft/jdk-21.0.12.101-hotspot"`, then `mvn test`.
  - To redeploy locally: `mvn package -DskipTests` first (a stale jar once caused D25 payouts), then `docker compose up -d --build --no-deps incentive-management-system`.
- **admin-backend:** tests use a throwaway pom with the Lombok version bumped:
  ```
  sed 's#<version>1.16.12</version>#<version>1.18.38</version>#' pom.xml > pom-localtest.xml
  mvn -o -q -f pom-localtest.xml test -Dtest=...
  ```
  Delete `pom-localtest.xml` afterwards.
- **admin-dashboard:**
  - Unit tests: `npm run -s test:unit`.
  - Type check: `npx tsc --noEmit -p .`. Ignore the existing TS5097 errors in test files.
  - The local clone only tracks `production`. To track every branch, run:
    `git config --add remote.origin.fetch '+refs/heads/*:refs/remotes/origin/*'`

## 3. Done in this session (all merged into development)

- **Review fixes, IMS:**
  - The marketer check fails closed.
  - The payout queue is fair: BLOCKED payouts can't starve the others.
  - Held rewards keep their place in the cap.
  - KYC is checked before the identity lookups.
  - The National ID hash is hidden from the API (`@JsonIgnore`).
  - Payout uses the no-fee channel 22/3.
  - Each payout records the pool that paid it (V34), so changing the pool can't cause a second payment.
  - Turning off the National ID uniqueness check no longer stalls tracking.
  - Page numbers and exclusion reasons are capped.
- **Review fixes, backend:**
  - An IMS timeout now returns 504 ("may still have gone through").
  - The `/qualifications` and `/payouts/{id}` proxy routes are removed.
  - The operator check is removed; IMS records the operator from the token.
- **Review fixes, dashboard:**
  - IMS times show as sent, with no browser time-zone shift.
  - The cap card shows "N held keep their place".
  - The payouts table and the approve/reject dialog show the agent, the consumer and the qualifying transaction.
- **KYC fix:** #141 called `omitBlankKycSegment` without importing it, which breaks Save KYC. Fixed in **#151**.
- **Production indexes:** the indexes the job relies on, `t_wm_transaction_logs (from_entity_id, insert_date)` and `(parent_txn_id)`, exist in dev. They still need confirming in production (see below).
- **Production settings list:** written as `.properties`, including the 11 keys that were missing. The user's draft is in `afropay-wallet-micro/incentive-management-system/src/main/java/com/swap/ims/agentincentive/service/req.md`. That file is **untracked; don't commit it** (move it out of `src`).

## 4. Pending

### Before go-live (others)

- [ ] **Finance:**
  - pool wallet `pool-entity-id`, `pool-wallet-id`, `pool-user-type` and `pool-wallet-type`;
  - payout `service-id`.
- [ ] **Ops/IT:** confirm the agent main-wallet type in production (currently 1).
- [ ] **Programme code:** pick the production code (currently `AOI-DEV_PHASE`).
- [ ] **DBA:** run
  ```sql
  SELECT indexdef FROM pg_indexes
  WHERE schemaname = 'dfs_walletmgmt' AND tablename = 't_wm_transaction_logs';
  ```
  in production. If either index is missing, add it with `CREATE INDEX CONCURRENTLY`.
- [ ] **FD:**
  - accept that held rewards keep their place under the cap;
  - accept that only identity type 51 counts.
- [ ] **DevOps:** set the secret `AGENT_INCENTIVE_AUTH_CLIENT_SECRET`. Without it, every incentive request gets a 503.
- [ ] **Production release:** IMS applies the V34 migration on its first start with this code. Release IMS before or together with the dashboard; if the dashboard goes first, the new payout columns show "-" until IMS catches up.
- [ ] **Rollout:** run on one engine only. Turn tracking on first with payout off, then turn payout on.

### Open question just raised

- **Rewarding activation without KYC.** Is the reward based on consumer activation alone?
  - **If activation means register and spend D50 within 24 hours:** no code change. Set `kyc.require-verified=false` and `national-id.require-unique=false`. That leaves "one reward per phone number" as the only duplicate check, so get the FD's sign-off in writing.
  - **If activation means registration only, with no spend:** this needs a code change (a "registration-only" switch).

### Phase 3 (not started; waiting on Finance and Ops)

- Clawback for refunds after payout.
- Freeze of payouts.
- Weekly report.

### Housekeeping

- [ ] Update `Implementation Plan - Agent Incentive.md`: the move into IMS, the review fixes and the Phase 3 questions.
- [ ] Remove the stale worktree record (the folder is already gone): `git -C admin-dashboard worktree prune`.
- [ ] Local test data: payout #6 (D25, PENDING_REVIEW) in the local DB.
- [ ] Local IMS: rebuild the jar and image so V34 and the new `/payouts` fields are used.
- [ ] The `swapdev-local` folder changes are uncommitted. The user wants it under version control once it's cleaned up.

## 5. Ground rules (keep applying)

- **Commits:** one short line. No Co-Authored-By or "Generated with Claude Code" lines, and no em-dashes.
- **Pushing:** don't push, create PRs or post PR comments unless asked.
- **Unrelated local changes:** don't commit any of these:
  - limitCapping `bootstrap.properties`;
  - masterpass `application.properties`;
  - the user's pom edits;
  - wallet-core `core/.factorypath`;
  - the devops ingress edit;
  - `req.md`.
- **Real dev database** (tunnel on 5433, server 54.217.66.15): read only, and ask before any write. The local copy is Postgres on **5434** (`dfs-local-db`). Restore it with `.\postgres\refresh-dev-dump.ps1 -Restore`.
- **Engines:** never run both incentive engines. Local IMS must not reach dev.
- **Secrets:** keep them in the git-ignored `.env` files. Never put passwords in files or chat. The dev password was shared earlier and should be changed.
- **Local test agent** (local DB only): 84000001425, phone 872769672, device AOI-TEST-DEVICE, main wallet 1000009216.

## 6. Reference documents (workspace root)

- `Implementation Plan - Agent Incentive.md`: needs updating.
- `Agent Incentive - Technical Feasibility.md`
- `Agent Incentive - Questions for stakeholders.md`
- `Agent Incentive - PR drafts.md`
- `browser.test.md`
