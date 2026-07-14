#!/usr/bin/env bash

# shellcheck disable=SC2034

set -Eeuo pipefail

readonly KITCHEN_WORKSPACES_ROOT="/srv/workspaces"
readonly KITCHEN_RUNTIMES_ROOT="/srv/runtimes"
readonly KITCHEN_SHARED_ROOT="/srv/shared"
readonly KITCHEN_PROJECTS_ROOT="/srv/kitchen/projects"
readonly KITCHEN_TEMPLATES_ROOT="/srv/docker/templates"
readonly KITCHEN_PREVIEW_DOMAIN="preview.awtechs.com"
readonly KITCHEN_PRIVATE_NETWORK="kitchen_private"
readonly KITCHEN_PROXY_NETWORK="proxy"

kitchen::fail() {
    printf 'Error: %s\n' "$1" >&2
    exit 1
}

kitchen::info() {
    printf '%s\n' "$1"
}

kitchen::require_command() {
    command -v "$1" >/dev/null 2>&1 ||
        kitchen::fail "Required command not found: $1"
}

kitchen::validate_name() {
    local name="$1"

    if [[ ! "$name" =~ ^[a-zA-Z0-9][a-zA-Z0-9._-]*$ ]]; then
        kitchen::fail "Invalid project name: $name"
    fi
}

kitchen::normalise_identifier() {
    local value="$1"

    printf '%s' "$value" |
        tr '[:upper:].-' '[:lower:]__'
}

kitchen::timestamp() {
    date --utc '+%Y-%m-%dT%H:%M:%SZ'
}
