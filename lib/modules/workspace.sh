#!/usr/bin/env bash

kitchen::workspace::path() {
    local name="$1"

    kitchen::validate_name "$name"

    printf '%s/%s\n' "$KITCHEN_WORKSPACES_ROOT" "$name"
}

kitchen::workspace::exists() {
    local name="$1"

    [[ -d "$(kitchen::workspace::path "$name")" ]]
}

kitchen::workspace::require() {
    local name="$1"
    local path

    path="$(kitchen::workspace::path "$name")"

    [[ -d "$path" ]] ||
        kitchen::fail "Workspace does not exist: $path"
}

kitchen::workspace::detect_runtime() {
    local name="$1"
    local path

    path="$(kitchen::workspace::path "$name")"

    if [[ -f "$path/artisan" ]]; then
        printf 'laravel\n'
        return
    fi

    if [[ -f "$path/package.json" ]]; then
        if grep -q '"next"' "$path/package.json"; then
            printf 'nextjs\n'
        elif grep -q '"@nestjs/core"' "$path/package.json"; then
            printf 'nestjs\n'
        else
            printf 'node\n'
        fi

        return
    fi

    if [[ -f "$path/go.mod" ]]; then
        printf 'go\n'
        return
    fi

    if [[ -f "$path/Cargo.toml" ]]; then
        printf 'rust\n'
        return
    fi

    printf 'unknown\n'
}

kitchen::workspace::clone() {
    local repository="$1"
    local name="${2:-}"
    local destination

    [[ -n "$repository" ]] ||
        kitchen::fail "Repository is required."

    if [[ -z "$name" ]]; then
        name="${repository##*/}"
        name="${name%.git}"
    fi

    kitchen::validate_name "$name"

    destination="$(kitchen::workspace::path "$name")"

    [[ ! -e "$destination" ]] ||
        kitchen::fail "Workspace already exists: $destination"

    git clone "$repository" "$destination"

    printf 'Workspace: %s\n' "$destination"
    printf 'Runtime:   %s\n' "$(kitchen::workspace::detect_runtime "$name")"
}
