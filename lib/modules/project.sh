#!/usr/bin/env bash

kitchen::project::manifest_path() {
    local name="$1"

    kitchen::validate_name "$name"

    printf '%s/%s.json\n' "$KITCHEN_PROJECTS_ROOT" "$name"
}

kitchen::project::exists() {
    local name="$1"

    [[ -f "$(kitchen::project::manifest_path "$name")" ]]
}

kitchen::project::require() {
    local name="$1"
    local manifest

    manifest="$(kitchen::project::manifest_path "$name")"

    [[ -f "$manifest" ]] ||
        kitchen::fail "Project manifest does not exist: $manifest"
}

kitchen::project::get() {
    local name="$1"
    local expression="$2"
    local manifest

    kitchen::project::require "$name"

    manifest="$(kitchen::project::manifest_path "$name")"

    jq -er "$expression" "$manifest"
}

kitchen::project::create() {
    local name="$1"
    local runtime="$2"
    local database_name="$3"
    local database_user="$4"
    local workspace
    local runtime_path
    local manifest
    local preview_host

    kitchen::validate_name "$name"

    workspace="$(kitchen::workspace::path "$name")"
    runtime_path="$KITCHEN_RUNTIMES_ROOT/$name"
    manifest="$(kitchen::project::manifest_path "$name")"
    preview_host="${name}.${KITCHEN_PREVIEW_DOMAIN}"

    [[ ! -e "$manifest" ]] ||
        kitchen::fail "Project manifest already exists: $manifest"

    jq -n \
        --arg name "$name" \
        --arg runtime "$runtime" \
        --arg workspace "$workspace" \
        --arg runtime_path "$runtime_path" \
        --arg database_name "$database_name" \
        --arg database_user "$database_user" \
        --arg preview_host "$preview_host" \
        --arg created_at "$(kitchen::timestamp)" \
        '{
            schema_version: 1,
            name: $name,
            runtime: $runtime,
            workspace: $workspace,
            runtime_path: $runtime_path,
            database: {
                driver: "pgsql",
                host: "kitchen-postgres",
                port: 5432,
                name: $database_name,
                user: $database_user
            },
            redis: {
                host: "kitchen-redis",
                port: 6379
            },
            preview: {
                host: $preview_host,
                url: ("https://" + $preview_host)
            },
            created_at: $created_at
        }' > "$manifest"

    chmod 640 "$manifest"

    printf '%s\n' "$manifest"
}

kitchen::project::show() {
    local name="$1"

    kitchen::project::require "$name"

    jq . "$(kitchen::project::manifest_path "$name")"
}

kitchen::project::preview_url() {
    local name="$1"

    kitchen::project::get "$name" '.preview.url'
}
