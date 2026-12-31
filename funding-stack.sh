#!/usr/bin/env bash
# Starts only what the consumer app needs for log in, Home and Fund wallet on this machine,
# not the remote dev server. Builds a Java 8 service's JAR on the Mac first when it has none.
#
#   ./funding-stack.sh            build missing JARs, then start
#   ./funding-stack.sh --rebuild  build every Java 8 JAR again, then start
#   ./funding-stack.sh --down     stop these services (data and images stay)
#
# The app: EXPO_PUBLIC_API1_BASE_URL=http://localhost:8000/dfs-core/api/v1,
#          EXPO_PUBLIC_API2_BASE_URL=http://localhost:8000, EXPO_PUBLIC_FUNDING_BASE_URL=http://localhost:8000
# (a phone on Wi-Fi: this Mac's IP instead of localhost). Crossmint webhooks: ngrok http 8001.
set -euo pipefail
cd "$(dirname "$0")"

SERVICES=(postgres redis sink mailpit edge
          dfs-authorization-server dfs-user-management dfs-login-management
          dfs-wallet-management dfs-otp-management dfs-core dfs-funding-management
          dfs-service-management dfs-balance-transfer dfs-limit-capping)

MICRO=../afropay-wallet-micro
JAVA8_JARS=(
  "$MICRO/dfs-authorization-server"
  "$MICRO/dfs-user-management"
  "$MICRO/dfs-login-management"
  "$MICRO/dfs-wallet-management"
  "$MICRO/dfs-otp-management"
  "$MICRO/dfs-service-management"
  "$MICRO/dfs-balance-transfer"
  "$MICRO/dfs-limitCapping-management"
  "../afropay-wallet-core"
)
REBUILD=false
for arg in "$@"; do
  case "$arg" in
    --rebuild) REBUILD=true ;;
  esac
done

if [[ " $* " == *" --down "* ]]; then
  docker compose stop "${SERVICES[@]}"
  exit 0
fi

java8=$(/usr/libexec/java_home -v 1.8 2>/dev/null || true)
for dir in "${JAVA8_JARS[@]}"; do
  target="$dir/target"
  [[ "$dir" == *afropay-wallet-core ]] && target="$dir/core/target"
  if [[ "$REBUILD" != true ]] && compgen -G "$target/*.jar" >/dev/null; then
    continue
  fi
  [[ -n "$java8" ]] || { echo "JDK 8 not found (/usr/libexec/java_home -v 1.8)"; exit 1; }
  echo "==> building $(basename "$dir") with JDK 8"
  (
    cd "$dir"
    export JAVA_HOME="$java8"
    # Some poms declare a dependency twice, which Maven 3.9 refuses: use the repo's wrapper, else
    # an older Maven the wrappers already downloaded, else the Mac's mvn.
    old_mvn=$(find ~/.m2/wrapper/dists -path "*apache-maven-3.[5-8]*/bin/mvn" 2>/dev/null | sort | tail -1)
    if [[ -f ./mvnw ]]; then sh ./mvnw -B -q package -DskipTests
    elif [[ -n "$old_mvn" ]]; then "$old_mvn" -B -q package -DskipTests
    else mvn -B -q -ntp package -DskipTests; fi
  )
done

docker compose up -d --build "${SERVICES[@]}"
echo
echo "Started. Waiting for health (Ctrl-C stops waiting, not the services):"
for i in $(seq 1 60); do
  pending=$(docker compose ps --format '{{.Name}} {{.Health}}' "${SERVICES[@]}" | awk '$2 != "healthy" && $2 != "" {print $1}')
  [[ -z "$pending" ]] && break
  sleep 5
done
docker compose ps --format 'table {{.Name}}\t{{.Status}}' "${SERVICES[@]}"
