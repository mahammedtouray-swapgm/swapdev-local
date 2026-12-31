#!/usr/bin/env bash
# Refreshes the local copy of the dev database (macOS / Linux; same steps as refresh-dev-dump.ps1).
#
#   ./postgres/refresh-dev-dump.sh                 new dump only
#   ./postgres/refresh-dev-dump.sh --restore       new dump, then reload the local database
#   ./postgres/refresh-dev-dump.sh --restore-only  reload the local database from the existing dump
#   ./postgres/refresh-dev-dump.sh --seed-funding  only add sample funding rates (if none yet)
#
# 1. Opens an SSH tunnel to the dev server through EC2 Instance Connect (as in aws.connect.sh), with the
#    real dev database on localhost:5433. 5434 is the local copy, so the two never mix.
# 2. Takes a pg_dump through it in a read-only session, into postgres/dev-dump/swapdevdb.dump.
#    The previous dump is kept as swapdevdb.previous.dump until the new one succeeds. The tunnel is
#    closed when the script ends.
# 3. With --restore: recreates swapdevdb in the local container dfs-local-db, restores the dump and
#    runs every postgres/after-restore/*.sql in name order.
# 4. Restarts IMS and dfs-funding-management if they run, so their Flyway migrations recreate their schemas;
#    then adds sample funding rates (dev-seed-rates.sql) if there are none.
#
# The dev database is only ever read. Writes go to the local dfs-local-db container only.
#
# Before the first run: `aws sso login --profile swapdev` (lasts 4 hours) and an SSH key at
# ~/.ssh/swap-dev (see aws.server.md). The dev database login is read from the environment or .env:
#   DEV_DB_USER, DEV_DB_PASSWORD   (prompted for when not set)
# Optional: AWS_PROFILE_NAME, DEV_INSTANCE_ID, DEV_OS_USER, DEV_SSH_KEY_FILE, DEV_DB_REMOTE_PORT.

set -euo pipefail

here="$(cd -- "$(dirname -- "$0")" && pwd)"
compose_dir="$(dirname -- "$here")"
dump_dir="$here/dev-dump"
after_dir="$here/after-restore"
dump_file="$dump_dir/swapdevdb.dump"
new_file="$dump_dir/swapdevdb.new.dump"
prev_file="$dump_dir/swapdevdb.previous.dump"
funding_seed="$compose_dir/../afropay-wallet-micro/dfs-funding-management/scripts/dev-seed-rates.sql"

db=swapdevdb
local_user=client_user
local_name=dfs-local-db
image=postgres:16          # must be >= the dev server's major version (16)
tunnel_port=5433

step() { printf '\033[36m==> %s\033[0m\n' "$*"; }
ok()   { printf '\033[32m%s\033[0m\n' "$*"; }
warn() { printf '\033[33m%s\033[0m\n' "$*"; }
fail() { printf '\033[31mERROR: %s\033[0m\n' "$*" >&2; exit 1; }

# A value from the environment, else from swapdev-local/.env (never printed).
setting() {
    local key=$1 default=${2:-} value=${!1:-}
    if [[ -z "$value" && -f "$compose_dir/.env" ]]; then
        value=$(sed -n "s/^[[:space:]]*$key[[:space:]]*=[[:space:]]*//p" "$compose_dir/.env" | tail -n 1)
        value=${value%\"}; value=${value#\"}; value=${value%\'}; value=${value#\'}
    fi
    printf '%s' "${value:-$default}"
}

running() { [[ "$(docker inspect -f '{{.State.Running}}' "$1" 2>/dev/null)" == "true" ]]; }

mode=dump
case "${1:-}" in
    "")             mode=dump ;;
    --restore)      mode=restore ;;
    --restore-only) mode=restore-only ;;
    --seed-funding) mode=seed ;;
    -h|--help)      sed -n '2,8p' "$0"; exit 0 ;;
    *)              fail "Unknown option: $1 (see --help)" ;;
esac

docker info >/dev/null 2>&1 || fail "Docker is not running."

# ---------------------------------------------------------------- tunnel + dump
tunnel_pid=""
close_tunnel() {
    if [[ -n "$tunnel_pid" ]] && kill -0 "$tunnel_pid" 2>/dev/null; then
        kill "$tunnel_pid" 2>/dev/null || true
        wait "$tunnel_pid" 2>/dev/null || true
    fi
    tunnel_pid=""
}
trap close_tunnel EXIT

open_tunnel() {
    close_tunnel
    # The pushed key is valid for 60 seconds, so push it right before connecting.
    aws ec2-instance-connect send-ssh-public-key --profile "$aws_profile" --instance-id "$instance_id" \
        --instance-os-user "$os_user" --ssh-public-key "file://$ssh_key.pub" >/dev/null \
        || fail "Could not push the SSH key. Run: aws sso login --profile $aws_profile"
    ssh -i "$ssh_key" -N \
        -L "127.0.0.1:$tunnel_port:localhost:$remote_port" \
        -o "ProxyCommand=aws ec2-instance-connect open-tunnel --profile $aws_profile --instance-id $instance_id" \
        -o ExitOnForwardFailure=yes -o ServerAliveInterval=30 -o ServerAliveCountMax=3 \
        -o StrictHostKeyChecking=accept-new -o BatchMode=yes \
        "$os_user@$instance_id" &
    tunnel_pid=$!

    step "Waiting for the dev DB on localhost:$tunnel_port"
    for _ in $(seq 1 20); do
        kill -0 "$tunnel_pid" 2>/dev/null || fail "The SSH tunnel closed. Is port $tunnel_port free, and is the SSO login current?"
        if docker run --rm "$image" pg_isready -q -h host.docker.internal -p "$tunnel_port" -d "$db" >/dev/null 2>&1; then
            return 0
        fi
        sleep 3
    done
    fail "The dev DB is not reachable through the tunnel on port $tunnel_port."
}

if [[ "$mode" == dump || "$mode" == restore ]]; then
    aws_profile=$(setting AWS_PROFILE_NAME swapdev)
    instance_id=$(setting DEV_INSTANCE_ID i-09425b0451aa78ea6)
    os_user=$(setting DEV_OS_USER mahammed)
    ssh_key=$(setting DEV_SSH_KEY_FILE "$HOME/.ssh/swap-dev")
    ssh_key=${ssh_key/#\~/$HOME}
    remote_port=$(setting DEV_DB_REMOTE_PORT 5434)
    dev_user=$(setting DEV_DB_USER)
    PGPASSWORD=$(setting DEV_DB_PASSWORD)

    command -v aws >/dev/null || fail "The AWS CLI is required."
    [[ -f "$ssh_key" && -f "$ssh_key.pub" ]] || fail "No SSH key at $ssh_key (see aws.server.md)."
    aws sts get-caller-identity --profile "$aws_profile" >/dev/null 2>&1 \
        || fail "AWS session expired. Run: aws sso login --profile $aws_profile"
    if [[ -z "$dev_user" ]]; then read -rp "Dev database user: " dev_user; fi
    if [[ -z "$PGPASSWORD" ]]; then read -rsp "Dev database password for $dev_user: " PGPASSWORD; echo; fi
    export PGPASSWORD
    # Every statement of the dump session is read-only, whatever the user's rights.
    export PGOPTIONS='-c default_transaction_read_only=on'

    mkdir -p "$dump_dir"
    open_tunnel

    # The tunnel can drop mid-dump; retry once. A failed attempt never replaces the current dump.
    start=$SECONDS
    for attempt in 1 2; do
        step "Dumping the dev DB (read-only, a few minutes), attempt $attempt of 2"
        rm -f "$new_file"
        if docker run --rm -e PGPASSWORD -e PGOPTIONS -v "$dump_dir:/dump" "$image" \
            pg_dump -h host.docker.internal -p "$tunnel_port" -U "$dev_user" -d "$db" \
            -Fc -Z 6 --no-owner --no-privileges -f /dump/swapdevdb.new.dump; then
            break
        fi
        rm -f "$new_file"
        [[ $attempt -eq 2 ]] && fail "pg_dump failed twice. The previous dump is unchanged."
        warn "pg_dump failed; reopening the tunnel and retrying in 10s"
        sleep 10
        open_tunnel
    done
    close_tunnel
    unset PGPASSWORD PGOPTIONS

    [[ -s "$new_file" ]] || fail "pg_dump produced no file."
    [[ -f "$dump_file" ]] && mv -f "$dump_file" "$prev_file"
    mv -f "$new_file" "$dump_file"
    ok "Dump saved: $dump_file ($(du -h "$dump_file" | cut -f1), $((SECONDS - start))s)"
fi

[[ "$mode" == dump ]] && exit 0

# ---------------------------------------------------------------- restore
seed_funding_rates() {
    [[ -f "$funding_seed" ]] || { warn "No $funding_seed; skipping sample rates."; return 0; }
    local has_table count
    has_table=$(docker exec "$local_name" psql -U "$local_user" -d "$db" -tAc \
        "select to_regclass('dfs_funding_mgmnt.t_fm_rates') is not null")
    if [[ "$has_table" != t ]]; then
        warn "dfs_funding_mgmnt is not migrated yet: start dfs-funding-management, then run $0 --seed-funding"
        return 0
    fi
    count=$(docker exec "$local_name" psql -U "$local_user" -d "$db" -tAc "select count(*) from dfs_funding_mgmnt.t_fm_rates")
    if [[ "$count" != 0 ]]; then ok "Funding rates already set ($count rows)."; return 0; fi
    step "Adding sample funding rates (local only)"
    docker exec -i "$local_name" psql -U "$local_user" -d "$db" -v ON_ERROR_STOP=1 -q < "$funding_seed"
    ok "Sample rates added: USD/GMD, EUR/GMD, EUR/USD."
}

wait_healthy() {
    local name=$1
    for _ in $(seq 1 60); do
        [[ "$(docker inspect -f '{{.State.Health.Status}}' "$name" 2>/dev/null)" == healthy ]] && return 0
        running "$name" || return 1
        sleep 3
    done
    return 1
}

if ! running "$local_name"; then
    step "Starting the local postgres service"
    docker compose --project-directory "$compose_dir" up -d postgres
fi
for i in $(seq 1 20); do
    docker exec "$local_name" pg_isready -q -U "$local_user" -d postgres && break
    [[ $i -eq 20 ]] && fail "Local postgres ($local_name) is not ready."
    sleep 2
done

if [[ "$mode" == seed ]]; then seed_funding_rates; exit 0; fi

[[ -f "$dump_file" ]] || fail "No dump at $dump_file. Run without --restore-only first."

step "Recreating $db in the local container $local_name (services using it are disconnected)"
docker exec "$local_name" psql -U "$local_user" -d postgres -v ON_ERROR_STOP=1 -q \
    -c "DROP DATABASE IF EXISTS $db WITH (FORCE);" -c "CREATE DATABASE $db OWNER $local_user;"

step "Restoring the dump"
start=$SECONDS
docker cp "$dump_file" "$local_name:/tmp/swapdevdb.dump"
restore_exit=0
docker exec "$local_name" pg_restore -U "$local_user" -d "$db" --no-owner --no-privileges -j 4 /tmp/swapdevdb.dump \
    || restore_exit=$?
docker exec "$local_name" rm -f /tmp/swapdevdb.dump
[[ $restore_exit -eq 0 ]] || fail "pg_restore reported errors (exit $restore_exit). See the output above."
ok "Restored in $((SECONDS - start))s"

if [[ -d "$after_dir" ]]; then
    for sql in "$after_dir"/*.sql; do
        [[ -e "$sql" ]] || continue
        step "Applying after-restore/$(basename "$sql")"
        docker exec -i "$local_name" psql -U "$local_user" -d "$db" -v ON_ERROR_STOP=1 -q < "$sql"
    done
fi

check=$(docker exec "$local_name" psql -U "$local_user" -d "$db" -tAc "select
  (select count(*) from information_schema.tables where table_schema like 'dfs%' and table_type='BASE TABLE')||' tables, '||
  (select count(*) from dfs_usermgmt.t_um_user_info)||' users, '||
  (select count(*) from dfs_walletmgmt.t_wm_transaction_logs)||' transactions'")
ok "Local $db ready on localhost:5434: $check"

for svc in dfs-incentive-management dfs-funding-management; do
    if running "$svc"; then
        step "Restarting $svc so Flyway recreates its schema in the restored database"
        docker restart "$svc" >/dev/null
    else
        warn "$svc is not running. Its Flyway migrations run the next time it starts."
    fi
done

if running dfs-funding-management; then
    if wait_healthy dfs-funding-management; then seed_funding_rates
    else warn "dfs-funding-management did not become healthy: docker compose logs dfs-funding-management"; fi
fi
