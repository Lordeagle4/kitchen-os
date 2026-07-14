#!/usr/bin/env bash

KITCHEN_DOCTOR_PASSED=0
KITCHEN_DOCTOR_WARNED=0
KITCHEN_DOCTOR_FAILED=0

kitchen::doctor::pass() {
    KITCHEN_DOCTOR_PASSED=$((KITCHEN_DOCTOR_PASSED + 1))
    printf '✓ %s\n' "$1"
}

kitchen::doctor::warn() {
    KITCHEN_DOCTOR_WARNED=$((KITCHEN_DOCTOR_WARNED + 1))
    printf '! %s\n' "$1"
}

kitchen::doctor::fail() {
    KITCHEN_DOCTOR_FAILED=$((KITCHEN_DOCTOR_FAILED + 1))
    printf '✗ %s\n' "$1"
}

kitchen::doctor::section() {
    printf '\n%s\n' "$1"
    printf '%*s\n' "${#1}" '' | tr ' ' '-'
}

kitchen::doctor::command_exists() {
    local command="$1"

    if command -v "$command" >/dev/null 2>&1; then
        kitchen::doctor::pass "Command available: $command"
        return
    fi

    kitchen::doctor::fail "Command missing: $command"
}

kitchen::doctor::docker() {
    if ! command -v docker >/dev/null 2>&1; then
        kitchen::doctor::fail "Docker is not installed"
        return
    fi

    if docker info >/dev/null 2>&1; then
        kitchen::doctor::pass "Docker daemon is reachable"
    else
        kitchen::doctor::fail "Docker daemon is not reachable"
    fi

    if docker compose version >/dev/null 2>&1; then
        kitchen::doctor::pass "Docker Compose is available"
    else
        kitchen::doctor::fail "Docker Compose is unavailable"
    fi
}

kitchen::doctor::network() {
    local network="$1"

    if docker network inspect "$network" >/dev/null 2>&1; then
        kitchen::doctor::pass "Docker network exists: $network"
    else
        kitchen::doctor::fail "Docker network missing: $network"
    fi
}

kitchen::doctor::container_running() {
    local container="$1"
    local running

    running="$(
        docker inspect \
            --format '{{.State.Running}}' \
            "$container" \
            2>/dev/null ||
            true
    )"

    if [[ "$running" == "true" ]]; then
        kitchen::doctor::pass "Container running: $container"
    else
        kitchen::doctor::fail "Container not running: $container"
    fi
}

kitchen::doctor::container_health() {
    local container="$1"
    local health

    health="$(
        docker inspect \
            --format '{{if .State.Health}}{{.State.Health.Status}}{{else}}none{{end}}' \
            "$container" \
            2>/dev/null ||
            true
    )"

    case "$health" in
        healthy)
            kitchen::doctor::pass "Container healthy: $container"
            ;;

        none)
            kitchen::doctor::warn "Container has no healthcheck: $container"
            ;;

        "")
            kitchen::doctor::fail "Container does not exist: $container"
            ;;

        *)
            kitchen::doctor::fail "Container health is $health: $container"
            ;;
    esac
}

kitchen::doctor::shared_postgres() {
    local container

    if [[ ! -f "$KITCHEN_SHARED_ROOT/postgres/compose.yml" ]]; then
        kitchen::doctor::fail "Shared PostgreSQL Compose file is missing"
        return
    fi

    container="$(
        docker compose \
            --project-directory "$KITCHEN_SHARED_ROOT/postgres" \
            --file "$KITCHEN_SHARED_ROOT/postgres/compose.yml" \
            ps -q postgres \
            2>/dev/null ||
            true
    )"

    if [[ -z "$container" ]]; then
        kitchen::doctor::fail "Shared PostgreSQL container is not created"
        return
    fi

    kitchen::doctor::container_running "$container"
    kitchen::doctor::container_health "$container"

    if docker compose \
        --project-directory "$KITCHEN_SHARED_ROOT/postgres" \
        --file "$KITCHEN_SHARED_ROOT/postgres/compose.yml" \
        exec -T postgres \
        pg_isready \
        --username=kitchen_admin \
        --dbname=postgres >/dev/null 2>&1; then
        kitchen::doctor::pass "Shared PostgreSQL accepts connections"
    else
        kitchen::doctor::fail "Shared PostgreSQL does not accept connections"
    fi
}

kitchen::doctor::shared_redis() {
    local container
    local password

    if [[ ! -f "$KITCHEN_SHARED_ROOT/redis/compose.yml" ]]; then
        kitchen::doctor::fail "Shared Redis Compose file is missing"
        return
    fi

    container="$(
        docker compose \
            --project-directory "$KITCHEN_SHARED_ROOT/redis" \
            --file "$KITCHEN_SHARED_ROOT/redis/compose.yml" \
            ps -q redis \
            2>/dev/null ||
            true
    )"

    if [[ -z "$container" ]]; then
        kitchen::doctor::fail "Shared Redis container is not created"
        return
    fi

    kitchen::doctor::container_running "$container"
    kitchen::doctor::container_health "$container"

    password="$(
        kitchen::environment::shared_redis_password 2>/dev/null ||
        true
    )"

    if [[ -z "$password" ]]; then
        kitchen::doctor::fail "Shared Redis password could not be read"
        return
    fi

    if docker compose \
        --project-directory "$KITCHEN_SHARED_ROOT/redis" \
        --file "$KITCHEN_SHARED_ROOT/redis/compose.yml" \
        exec -T redis \
        redis-cli \
        --no-auth-warning \
        -a "$password" \
        ping 2>/dev/null |
        grep -q '^PONG$'; then
        kitchen::doctor::pass "Shared Redis accepts authenticated connections"
    else
        kitchen::doctor::fail "Shared Redis connection failed"
    fi
}

kitchen::doctor::traefik() {
    local running

    running="$(
        docker inspect \
            --format '{{.State.Running}}' \
            traefik \
            2>/dev/null ||
            true
    )"

    if [[ "$running" == "true" ]]; then
        kitchen::doctor::pass "Traefik is running"
    else
        kitchen::doctor::fail "Traefik is not running"
    fi
}

kitchen::doctor::directory() {
    local path="$1"
    local description="$2"

    if [[ -d "$path" ]]; then
        kitchen::doctor::pass "$description exists: $path"
    else
        kitchen::doctor::fail "$description missing: $path"
    fi
}

kitchen::doctor::host() {
    kitchen::doctor::section "Host"

    kitchen::doctor::command_exists git
    kitchen::doctor::command_exists docker
    kitchen::doctor::command_exists jq
    kitchen::doctor::command_exists curl
    kitchen::doctor::command_exists setfacl

    kitchen::doctor::docker

    kitchen::doctor::directory \
        "$KITCHEN_WORKSPACES_ROOT" \
        "Workspace root"

    kitchen::doctor::directory \
        "$KITCHEN_RUNTIMES_ROOT" \
        "Runtime root"

    kitchen::doctor::directory \
        "$KITCHEN_SHARED_ROOT" \
        "Shared services root"

    kitchen::doctor::directory \
        "$KITCHEN_PROJECTS_ROOT" \
        "Project manifest root"
}

kitchen::doctor::infrastructure() {
    kitchen::doctor::section "Infrastructure"

    kitchen::doctor::network "$KITCHEN_PROXY_NETWORK"
    kitchen::doctor::network "$KITCHEN_PRIVATE_NETWORK"

    kitchen::doctor::traefik
    kitchen::doctor::shared_postgres
    kitchen::doctor::shared_redis
}

kitchen::doctor::manifest() {
    local name="$1"
    local manifest

    manifest="$(kitchen::project::manifest_path "$name")"

    if [[ ! -f "$manifest" ]]; then
        kitchen::doctor::fail "Project manifest is missing: $manifest"
        return
    fi

    kitchen::doctor::pass "Project manifest exists"

    if jq empty "$manifest" >/dev/null 2>&1; then
        kitchen::doctor::pass "Project manifest contains valid JSON"
    else
        kitchen::doctor::fail "Project manifest contains invalid JSON"
        return
    fi

    local required_expression

    for required_expression in \
        '.schema_version' \
        '.name' \
        '.runtime' \
        '.workspace' \
        '.runtime_path' \
        '.database.name' \
        '.database.user' \
        '.preview.host' \
        '.preview.url'
    do
        if jq -e "$required_expression != null" "$manifest" >/dev/null 2>&1; then
            kitchen::doctor::pass "Manifest field exists: $required_expression"
        else
            kitchen::doctor::fail "Manifest field missing: $required_expression"
        fi
    done
}

kitchen::doctor::workspace() {
    local name="$1"
    local workspace
    local expected_runtime

    workspace="$(kitchen::workspace::path "$name")"

    if [[ -d "$workspace" ]]; then
        kitchen::doctor::pass "Workspace exists: $workspace"
    else
        kitchen::doctor::fail "Workspace is missing: $workspace"
        return
    fi

    if [[ -d "$workspace/.git" ]]; then
        kitchen::doctor::pass "Workspace is a Git repository"
    else
        kitchen::doctor::warn "Workspace is not a Git repository"
    fi

    expected_runtime="$(
        kitchen::workspace::detect_runtime "$name"
    )"

    if [[ "$expected_runtime" == "unknown" ]]; then
        kitchen::doctor::warn "Workspace runtime could not be detected"
    else
        kitchen::doctor::pass "Detected workspace runtime: $expected_runtime"
    fi

    if [[ -f "$workspace/.env" ]]; then
        kitchen::doctor::pass "Workspace .env exists"
    else
        kitchen::doctor::fail "Workspace .env is missing"
    fi
}

kitchen::doctor::runtime() {
    local name="$1"
    local runtime

    runtime="$(kitchen::runtime::path "$name")"

    if [[ -d "$runtime" ]]; then
        kitchen::doctor::pass "Runtime directory exists: $runtime"
    else
        kitchen::doctor::fail "Runtime directory is missing: $runtime"
        return
    fi

    if kitchen::runtime::exists "$name"; then
        kitchen::doctor::pass "Runtime Compose file exists"
    else
        kitchen::doctor::fail "Runtime Compose file is missing"
        return
    fi

    if kitchen::runtime::compose "$name" config >/dev/null 2>&1; then
        kitchen::doctor::pass "Runtime Compose configuration is valid"
    else
        kitchen::doctor::fail "Runtime Compose configuration is invalid"
    fi

    local service
    local container
    local running

    for service in app web; do
        container="$(
            kitchen::runtime::compose "$name" ps -q "$service" 2>/dev/null ||
            true
        )"

        if [[ -z "$container" ]]; then
            kitchen::doctor::fail "Runtime service is not created: $service"
            continue
        fi

        running="$(
            docker inspect \
                --format '{{.State.Running}}' \
                "$container" \
                2>/dev/null ||
                true
        )"

        if [[ "$running" == "true" ]]; then
            kitchen::doctor::pass "Runtime service running: $service"
        else
            kitchen::doctor::fail "Runtime service stopped: $service"
        fi
    done
}

kitchen::doctor::laravel_cli() {
    local name="$1"

    if kitchen::runtime::compose "$name" exec -T app \
        php artisan about >/dev/null 2>&1; then
        kitchen::doctor::pass "Laravel boots through CLI"
    else
        kitchen::doctor::fail "Laravel cannot boot through CLI"
        return
    fi

    local application_key

    application_key="$(
        kitchen::runtime::compose "$name" exec -T app \
            php artisan tinker \
            --execute='echo filled(config("app.key")) ? "yes" : "no";' \
            2>/dev/null |
            tail -n 1 |
            tr -d '\r[:space:]'
    )"

    if [[ "$application_key" == "yes" ]]; then
        kitchen::doctor::pass "Laravel APP_KEY is configured"
    else
        kitchen::doctor::fail "Laravel APP_KEY is missing"
    fi
}

kitchen::doctor::laravel_permissions() {
    local name="$1"

    if kitchen::runtime::compose "$name" exec -T \
        --user www-data \
        app \
        test -r /var/www/html/.env >/dev/null 2>&1; then
        kitchen::doctor::pass ".env is readable by PHP-FPM"
    else
        kitchen::doctor::fail ".env is not readable by PHP-FPM"
    fi

    # shellcheck disable=SC2016
    if kitchen::runtime::compose "$name" exec -T \
        --user www-data \
        app \
        sh -lc '
            file="storage/logs/.kitchen-doctor-$$"
            touch "$file" &&
            rm -f "$file"
        ' >/dev/null 2>&1; then
        kitchen::doctor::pass "storage/logs is writable by PHP-FPM"
    else
        kitchen::doctor::fail "storage/logs is not writable by PHP-FPM"
    fi

    # shellcheck disable=SC2016
    if kitchen::runtime::compose "$name" exec -T \
        --user www-data \
        app \
        sh -lc '
            file="bootstrap/cache/.kitchen-doctor-$$"
            touch "$file" &&
            rm -f "$file"
        ' >/dev/null 2>&1; then
        kitchen::doctor::pass "bootstrap/cache is writable by PHP-FPM"
    else
        kitchen::doctor::fail "bootstrap/cache is not writable by PHP-FPM"
    fi
}

kitchen::doctor::laravel_database() {
    local name="$1"
    local expected_database
    local expected_user
    local actual

    expected_database="$(
        kitchen::project::get "$name" '.database.name'
    )"

    expected_user="$(
        kitchen::project::get "$name" '.database.user'
    )"

    # shellcheck disable=SC2016
    actual="$(
        kitchen::runtime::compose "$name" exec -T app \
            php artisan tinker \
            --execute='
                $row = DB::selectOne(
                    "select current_database() as database, current_user as username"
                );

                echo $row->database."|".$row->username;
            ' 2>/dev/null |
            tail -n 1 |
            tr -d '\r'
    )"

    if [[ "$actual" == "${expected_database}|${expected_user}" ]]; then
        kitchen::doctor::pass \
            "Laravel connects as ${expected_user} to ${expected_database}"
    else
        kitchen::doctor::fail \
            "Laravel database connection mismatch: ${actual:-unavailable}"
    fi

    if kitchen::runtime::compose "$name" exec -T app \
        php artisan migrate:status >/dev/null 2>&1; then
        kitchen::doctor::pass "Laravel migration status is readable"
    else
        kitchen::doctor::fail "Laravel migration status failed"
    fi
}

kitchen::doctor::laravel_redis() {
    local name="$1"
    local result

    result="$(
        kitchen::runtime::compose "$name" exec -T app \
            php artisan tinker \
            --execute='
                echo \Illuminate\Support\Facades\Redis::connection()->ping();
            ' 2>/dev/null |
            tail -n 1 |
            tr -d '\r[:space:]'
    )"

    case "$result" in
        PONG|1)
            kitchen::doctor::pass "Laravel connects to shared Redis"
            ;;

        *)
            kitchen::doctor::fail \
                "Laravel Redis connection failed: ${result:-no response}"
            ;;
    esac
}

kitchen::doctor::git() {
    local name="$1"
    local workspace
    local status
    local origin

    workspace="$(kitchen::workspace::path "$name")"

    if ! git -C "$workspace" rev-parse \
        --is-inside-work-tree >/dev/null 2>&1; then
        kitchen::doctor::warn "Git checks skipped"
        return
    fi

    status="$(
        git -C "$workspace" status --porcelain
    )"

    if [[ -z "$status" ]]; then
        kitchen::doctor::pass "Git working tree is clean"
    else
        kitchen::doctor::warn "Git working tree contains uncommitted changes"
    fi

    origin="$(
        git -C "$workspace" remote get-url origin 2>/dev/null ||
        true
    )"

    if [[ -n "$origin" ]]; then
        kitchen::doctor::pass "Git origin is configured"
    else
        kitchen::doctor::warn "Git origin is not configured"
    fi
}

kitchen::doctor::preview() {
    local name="$1"
    local url
    local status

    url="$(
        kitchen::project::preview_url "$name"
    )"

    status="$(
        curl \
            --silent \
            --show-error \
            --output /dev/null \
            --write-out '%{http_code}' \
            --max-time 15 \
            "$url" 2>/dev/null ||
            true
    )"

    case "$status" in
        200|201|202|204|301|302|303|307|308)
            kitchen::doctor::pass \
                "Preview is reachable: $url [$status]"
            ;;

        000|"")
            kitchen::doctor::fail \
                "Preview could not be reached: $url"
            ;;

        *)
            kitchen::doctor::fail \
                "Preview returned HTTP $status: $url"
            ;;
    esac
}

kitchen::doctor::project() {
    local name="$1"
    local runtime

    kitchen::validate_name "$name"

    kitchen::doctor::section "Project: $name"

    kitchen::doctor::manifest "$name"
    kitchen::doctor::workspace "$name"
    kitchen::doctor::runtime "$name"

    if ! kitchen::project::exists "$name"; then
        return
    fi

    runtime="$(
        kitchen::project::get "$name" '.runtime' 2>/dev/null ||
        true
    )"

    case "$runtime" in
        laravel)
            kitchen::doctor::section "Laravel"

            kitchen::doctor::laravel_cli "$name"
            kitchen::doctor::laravel_permissions "$name"
            kitchen::doctor::laravel_database "$name"
            kitchen::doctor::laravel_redis "$name"
            ;;

        "")
            kitchen::doctor::fail "Manifest runtime is missing"
            ;;

        *)
            kitchen::doctor::warn \
                "No runtime-specific checks exist for: $runtime"
            ;;
    esac

    kitchen::doctor::section "Git"
    kitchen::doctor::git "$name"

    kitchen::doctor::section "Preview"
    kitchen::doctor::preview "$name"
}

kitchen::doctor::summary() {
    kitchen::doctor::section "Summary"

    printf 'Passed:   %d\n' "$KITCHEN_DOCTOR_PASSED"
    printf 'Warnings: %d\n' "$KITCHEN_DOCTOR_WARNED"
    printf 'Failed:   %d\n' "$KITCHEN_DOCTOR_FAILED"

    if (( KITCHEN_DOCTOR_FAILED > 0 )); then
        return 1
    fi

    return 0
}

kitchen::doctor::run() {
    local name="${1:-}"

    KITCHEN_DOCTOR_PASSED=0
    KITCHEN_DOCTOR_WARNED=0
    KITCHEN_DOCTOR_FAILED=0

    printf 'Kitchen Doctor\n'

    kitchen::doctor::host
    kitchen::doctor::infrastructure

    if [[ -n "$name" ]]; then
        kitchen::doctor::project "$name"
    fi

    kitchen::doctor::summary
}
