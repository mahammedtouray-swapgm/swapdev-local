#!/bin/sh
set -eu

SCRIPT_DIR=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)
cd "$SCRIPT_DIR"

SKIP_AUTH=1
if [ "$#" -gt 0 ]; then
    SKIP_AUTH=0
fi
SKIP_BUILD=1
ARG_COUNT=$#
while [ "$ARG_COUNT" -gt 0 ]; do
    ARG=$1
    shift
    ARG_COUNT=$((ARG_COUNT - 1))
    case "$ARG" in
        --auth|-a) SKIP_AUTH=0 ;;
        --build|-b) SKIP_BUILD=0 ;;
        *) set -- "$@" "$ARG" ;;
    esac
done

if [ "$SKIP_AUTH" -eq 0 ]; then
    if ! command -v gh >/dev/null 2>&1; then
        echo "GitHub CLI (gh) is required. Install it and run 'gh auth login' first." >&2
        exit 1
    fi

    CONFIG_GIT_USERNAME=$(gh api user --jq .login) || {
        echo "Could not read the authenticated GitHub username. Run 'gh auth login'." >&2
        exit 1
    }
    CONFIG_GIT_PASSWORD=$(gh auth token) || {
        echo "Could not read the GitHub token. Run 'gh auth login'." >&2
        exit 1
    }

    if [ -z "$CONFIG_GIT_USERNAME" ] || [ -z "$CONFIG_GIT_PASSWORD" ]; then
        echo "GitHub CLI returned empty credentials. Run 'gh auth login'." >&2
        exit 1
    fi

    export CONFIG_GIT_USERNAME CONFIG_GIT_PASSWORD
    trap 'unset CONFIG_GIT_USERNAME CONFIG_GIT_PASSWORD' EXIT

    if [ "$SKIP_BUILD" -eq 1 ]; then
        docker compose --profile remote-config up "$@"
    else
        docker compose --profile remote-config up --build "$@"
    fi

fi

echo "Skipping auth checks"

if [ "$SKIP_BUILD" -eq 1 ]; then
    echo "And skipping build step too."
    docker compose up "$@"
else
    docker compose up --build "$@"
fi
