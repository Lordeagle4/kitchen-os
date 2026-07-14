#!/usr/bin/env bash

kitchen::git::status() {
    local name="$1"
    local workspace

    workspace="$(kitchen::workspace::path "$name")"

    git -C "$workspace" status --short --branch
}

kitchen::git::branch() {
    local name="$1"
    local workspace
    local branch

    workspace="$(kitchen::workspace::path "$name")"
    branch="$(git -C "$workspace" branch --show-current)"

    printf '%s\n' "${branch:-detached}"
}

kitchen::git::origin() {
    local name="$1"
    local workspace

    workspace="$(kitchen::workspace::path "$name")"

    git -C "$workspace" remote get-url origin 2>/dev/null || true
}

kitchen::git::prepare_container() {
    local name="$1"

    kitchen::runtime::compose "$name" run \
        --rm \
        --no-deps \
        app \
        git config --global --add safe.directory /var/www/html
}
