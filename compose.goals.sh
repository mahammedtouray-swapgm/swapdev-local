#!/bin/sh
# Run only the containers your goal needs, e.g. login, the agent incentive, KYC.
#
#   ./compose.goals.sh -r aoi                 start the agent incentive stack, stop everything else
#   ./compose.goals.sh -r login,kyc           several goals at once (or repeat -r)
#   ./compose.goals.sh -r aoi --keep          start the goal, leave other running containers alone
#   ./compose.goals.sh -r aoi --build         rebuild the goal's images first
#   ./compose.goals.sh -r aoi --stop          stop the goal's containers
#   ./compose.goals.sh --list                 show the goals and their services
#
# Edit the goals below when a flow needs another service. Names are compose service names.
set -eu

# The whole script sits in { ... } so the shell reads all of it before running any of it:
# editing this file while a run is in progress can then no longer break that run.
{
cd "$(dirname -- "$0")"

BASE="postgres redis sink mailpit"
AUTH="$BASE dfs-authorization-server dfs-user-management dfs-otp-management"
# Dashboard sign-in: dfs-core checks the password with dfs-login-management, then gets a token.
SIGNIN="dfs-authorization-server dfs-login-management dfs-core"

goal_services() {
    case "$1" in
        base)      echo "$BASE" ;;
        auth)      echo "$AUTH" ;;
        login)     echo "$AUTH dfs-login-management dfs-wallet-management dfs-core edge" ;;
        dashboard) echo "$BASE $SIGNIN dfs-user-management dfs-wallet-management mfs-user-management mfs-wallet-management edge" ;;
        wallet)    echo "$BASE dfs-authorization-server dfs-user-management dfs-wallet-management dfs-service-management dfs-limit-capping dfs-balance-transfer dfs-core edge" ;;
        kyc)       echo "$BASE dfs-authorization-server dfs-user-management dfs-wallet-management dfs-kyc-management farex dfs-core edge" ;;
        aoi)       echo "$BASE $SIGNIN dfs-user-management dfs-wallet-management dfs-service-management dfs-limit-capping dfs-balance-transfer incentive-management-system mfs-user-management mfs-wallet-management edge" ;;
        tunnel)    echo "db-tunnel" ;;
        all)       docker compose config --services ;;
        *)         return 1 ;;
    esac
}

GOALS="base auth login dashboard wallet kyc aoi tunnel all"

describe() {
    case "$1" in
        base)      echo "database, redis, SMS/mail stand-ins" ;;
        auth)      echo "tokens, login, users, OTP" ;;
        login)     echo "consumer login and registration through dfs-core" ;;
        dashboard) echo "admin dashboard backends behind edge (localhost:8000)" ;;
        wallet)    echo "transfers: wallet, services, limits, balance transfer" ;;
        kyc)       echo "KYC with the face API mock" ;;
        aoi)       echo "Agent Onboarding Incentive: IMS, payouts, dashboard review" ;;
        tunnel)    echo "SSH tunnel to the REAL dev database (localhost:5433), read-only use" ;;
        all)       echo "every service" ;;
    esac
}

usage() {
    echo "Usage: ./compose.goals.sh -r|--role <goal[,goal...]> [--keep] [--build] [--stop]"
    echo "       ./compose.goals.sh --list"
    echo
    echo "Goals:"
    for g in $GOALS; do printf '  %-10s %s\n' "$g" "$(describe "$g")"; done
}

ROLES=""
KEEP=0
BUILD=0
STOP=0
LIST=0
while [ "$#" -gt 0 ]; do
    case "$1" in
        -r|--role)
            [ "$#" -ge 2 ] || { echo "Missing value for $1" >&2; usage >&2; exit 2; }
            ROLES="$ROLES $(echo "$2" | tr ',' ' ')"; shift 2 ;;
        --role=*) ROLES="$ROLES $(echo "${1#*=}" | tr ',' ' ')"; shift ;;
        -k|--keep)  KEEP=1; shift ;;
        -b|--build) BUILD=1; shift ;;
        -s|--stop)  STOP=1; shift ;;
        -l|--list)  LIST=1; shift ;;
        -h|--help)  usage; exit 0 ;;
        *) echo "Unknown option: $1" >&2; usage >&2; exit 2 ;;
    esac
done

if [ "$LIST" -eq 1 ]; then
    for g in $GOALS; do
        [ "$g" = all ] && continue
        printf '%-10s %s\n           %s\n' "$g" "$(describe "$g")" "$(goal_services "$g" | tr ' ' '\n' | awk '!s[$0]++' | tr '\n' ' ')"
    done
    exit 0
fi

[ -n "$(echo "$ROLES" | tr -d ' ')" ] || { echo "A goal is required." >&2; usage >&2; exit 2; }

# Collecting services, without duplicates, and checking each one exists in the compose file.
KNOWN=$(docker compose config --services)
SERVICES=""
for r in $ROLES; do
    s=$(goal_services "$r") || { echo "Unknown goal: $r" >&2; usage >&2; exit 2; }
    SERVICES="$SERVICES $s"
done
SERVICES=$(echo "$SERVICES" | tr ' ' '\n' | awk 'NF && !s[$0]++' | tr '\n' ' ')
for s in $SERVICES; do
    echo "$KNOWN" | grep -qx "$s" || { echo "Goal lists '$s', which is not a service in docker-compose.yml" >&2; exit 1; }
done

# One run at a time: a second run would stop the services the first one is starting.
LOCK=".goal.lock"
if ! mkdir "$LOCK" 2>/dev/null; then
    echo "Another compose.goals.sh run is in progress (goal: $(cat "$LOCK/goal" 2>/dev/null || echo unknown))." >&2
    echo "Wait for it to finish. If none is running, remove the stale lock: rm -r $LOCK" >&2
    exit 3
fi
echo "$ROLES" > "$LOCK/goal"
trap 'rm -rf "$LOCK"' EXIT INT TERM

if [ "$STOP" -eq 1 ]; then
    echo "Stopping:$(printf ' %s' $SERVICES)"
    # shellcheck disable=SC2086
    docker compose stop $SERVICES
    exit 0
fi

if [ "$KEEP" -eq 0 ]; then
    OTHERS=""
    for s in $(docker compose ps --services --status running); do
        case " $SERVICES " in *" $s "*) ;; *) OTHERS="$OTHERS $s" ;; esac
    done
    if [ -n "$OTHERS" ]; then
        echo "Stopping services outside the goal:$OTHERS"
        # shellcheck disable=SC2086
        docker compose stop $OTHERS
    fi
fi

echo "Starting goal(s)$(printf ' %s' $ROLES):"
echo "  $SERVICES"
# --wait blocks until the services with health checks are healthy.
UP_OK=0
if [ "$BUILD" -eq 1 ]; then
    # shellcheck disable=SC2086
    docker compose up -d --build --wait --no-deps $SERVICES || UP_OK=$?
else
    # shellcheck disable=SC2086
    docker compose up -d --wait --no-deps $SERVICES || UP_OK=$?
fi

echo
docker compose ps --format 'table {{.Service}}\t{{.Status}}\t{{.Ports}}'
if [ "$UP_OK" -ne 0 ]; then
    echo
    echo "Some services did not become healthy. See: docker compose logs <service>" >&2
    exit "$UP_OK"
fi

exit 0
}
