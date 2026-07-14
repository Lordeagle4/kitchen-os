#!/usr/bin/env bash

kitchen::runtime::path() {
    local name="$1"

    if kitchen::project::exists "$name"; then
        kitchen::project::get "$name" '.runtime_path'
        return
    fi

    printf '%s/%s\n' "$KITCHEN_RUNTIMES_ROOT" "$name"
}

kitchen::runtime::compose_file() {
    local name="$1"
    local runtime

    runtime="$(kitchen::runtime::path "$name")"

    if [[ -f "$runtime/compose.yml" ]]; then
        printf '%s/compose.yml\n' "$runtime"
        return
    fi

    if [[ -f "$runtime/docker-compose.yml" ]]; then
        printf '%s/docker-compose.yml\n' "$runtime"
        return
    fi

    kitchen::fail "No Compose file found for project: $name"
}

kitchen::runtime::exists() {
    local name="$1"
    local runtime

    runtime="$(kitchen::runtime::path "$name")"

    [[ -f "$runtime/compose.yml" || -f "$runtime/docker-compose.yml" ]]
}

kitchen::runtime::require() {
    local name="$1"

    kitchen::runtime::exists "$name" ||
        kitchen::fail "Runtime does not exist for project: $name"
}

kitchen::runtime::compose() {
    local name="$1"

    shift

    docker compose \
        --project-name "$name" \
        --file "$(kitchen::runtime::compose_file "$name")" \
        "$@"
}

kitchen::runtime::start() {
    local name="$1"

    kitchen::runtime::require "$name"
    kitchen::runtime::compose "$name" up -d
}

kitchen::runtime::stop() {
    local name="$1"

    kitchen::runtime::require "$name"
    kitchen::runtime::compose "$name" stop
}

kitchen::runtime::restart() {
    local name="$1"

    kitchen::runtime::require "$name"
    kitchen::runtime::compose "$name" restart
}

kitchen::runtime::ps() {
    local name="$1"

    kitchen::runtime::require "$name"
    kitchen::runtime::compose "$name" ps
}

kitchen::runtime::logs() {
    local name="$1"
    local service="${2:-}"

    kitchen::runtime::require "$name"

    if [[ -n "$service" ]]; then
        kitchen::runtime::compose "$name" logs \
            --follow \
            --tail 100 \
            "$service"
        return
    fi

    kitchen::runtime::compose "$name" logs \
        --follow \
        --tail 100
}
