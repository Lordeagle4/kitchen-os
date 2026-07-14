#!/usr/bin/env bash

kitchen::permissions::prepare_laravel() {
    local name="$1"
    local workspace
    local php_uid

    workspace="$(kitchen::workspace::path "$name")"

    mkdir -p \
        "$workspace/storage/framework/cache/data" \
        "$workspace/storage/framework/sessions" \
        "$workspace/storage/framework/views" \
        "$workspace/storage/logs" \
        "$workspace/bootstrap/cache"

    chmod 644 "$workspace/.env"

    php_uid="$(
        kitchen::runtime::compose "$name" run \
            --rm \
            --no-deps \
            --entrypoint id \
            app \
            -u www-data |
            tail -n 1
    )"

    [[ "$php_uid" =~ ^[0-9]+$ ]] ||
        kitchen::fail "Could not determine PHP-FPM UID."

    setfacl -R -m "u:${php_uid}:rwX" \
        "$workspace/storage" \
        "$workspace/bootstrap/cache"

    setfacl -R -d -m "u:${php_uid}:rwX" \
        "$workspace/storage" \
        "$workspace/bootstrap/cache"
}
