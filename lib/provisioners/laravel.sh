#!/usr/bin/env bash

kitchen::laravel::prepare_environment() {
    local name="$1"
    local workspace
    local database_name
    local database_user
    local database_password="$2"
    local redis_password
    local preview_url

    workspace="$(kitchen::workspace::path "$name")"
    database_name="$(kitchen::project::get "$name" '.database.name')"
    database_user="$(kitchen::project::get "$name" '.database.user')"
    preview_url="$(kitchen::project::get "$name" '.preview.url')"
    redis_password="$(kitchen::environment::shared_redis_password)"

    if [[ ! -f "$workspace/.env" ]]; then
        [[ -f "$workspace/.env.example" ]] ||
            kitchen::fail "Laravel workspace has no .env.example."

        cp "$workspace/.env.example" "$workspace/.env"
    fi

    kitchen::environment::set "$workspace/.env" "APP_NAME" "\"${name}\""
    kitchen::environment::set "$workspace/.env" "APP_ENV" "local"
    kitchen::environment::set "$workspace/.env" "APP_DEBUG" "true"
    kitchen::environment::set "$workspace/.env" "APP_URL" "$preview_url"

    kitchen::environment::set "$workspace/.env" "DB_CONNECTION" "pgsql"
    kitchen::environment::set "$workspace/.env" "DB_HOST" "kitchen-postgres"
    kitchen::environment::set "$workspace/.env" "DB_PORT" "5432"
    kitchen::environment::set "$workspace/.env" "DB_DATABASE" "$database_name"
    kitchen::environment::set "$workspace/.env" "DB_USERNAME" "$database_user"
    kitchen::environment::set "$workspace/.env" "DB_PASSWORD" "$database_password"

    kitchen::environment::set "$workspace/.env" "REDIS_CLIENT" "phpredis"
    kitchen::environment::set "$workspace/.env" "REDIS_HOST" "kitchen-redis"
    kitchen::environment::set "$workspace/.env" "REDIS_PASSWORD" "$redis_password"
    kitchen::environment::set "$workspace/.env" "REDIS_PORT" "6379"

    chmod 644 "$workspace/.env"
}

kitchen::laravel::create_runtime() {
    local name="$1"
    local workspace
    local runtime
    local preview_host

    workspace="$(kitchen::workspace::path "$name")"
    runtime="$(kitchen::runtime::path "$name")"
    preview_host="$(kitchen::project::get "$name" '.preview.host')"

    mkdir -p "$runtime"

    cp -a \
        "$KITCHEN_TEMPLATES_ROOT/laravel/docker" \
        "$runtime/"

    cat > "$runtime/compose.yml" <<YAML
services:
  app:
    build:
      context: ${runtime}
      dockerfile: docker/php/Dockerfile
    restart: unless-stopped
    working_dir: /var/www/html
    volumes:
      - ${workspace}:/var/www/html
    networks:
      - kitchen_private

  web:
    image: nginx:1.28-alpine
    restart: unless-stopped
    depends_on:
      - app
    volumes:
      - ${workspace}:/var/www/html:ro
      - ${runtime}/docker/nginx/default.conf:/etc/nginx/conf.d/default.conf:ro
    networks:
      - kitchen_private
      - proxy
    labels:
      traefik.enable: "true"
      traefik.docker.network: proxy
      traefik.http.routers.${name}.rule: Host(\`${preview_host}\`)
      traefik.http.routers.${name}.entrypoints: websecure
      traefik.http.routers.${name}.tls: "true"
      traefik.http.routers.${name}.tls.certresolver: letsencrypt
      traefik.http.services.${name}.loadbalancer.server.port: "80"

networks:
  kitchen_private:
    external: true

  proxy:
    external: true
YAML
}

kitchen::laravel::install() {
    local name="$1"
    local workspace

    workspace="$(kitchen::workspace::path "$name")"

    kitchen::info "Building PHP runtime..."
    kitchen::runtime::compose "$name" build app

    kitchen::info "Preparing Laravel permissions..."
    kitchen::permissions::prepare_laravel "$name"

    kitchen::info "Installing Composer dependencies..."
    kitchen::runtime::compose "$name" run \
        --rm \
        --no-deps \
        app \
        sh -lc '
            git config --global --add safe.directory /var/www/html
            composer install --no-interaction --prefer-dist
        '

    kitchen::info "Starting Laravel runtime..."
    kitchen::runtime::start "$name"

    if ! grep -qE '^APP_KEY=.+$' "$workspace/.env"; then
        kitchen::runtime::compose "$name" exec -T app \
            php artisan key:generate --force
    fi

    kitchen::runtime::compose "$name" exec -T app \
        php artisan config:clear

    kitchen::runtime::compose "$name" exec -T app \
        php artisan migrate --force

    kitchen::runtime::compose "$name" exec -T app \
        php artisan optimize:clear
}

kitchen::laravel::provision() {
    local name="$1"
    local workspace
    local runtime_type
    local identifier
    local database_name
    local database_user
    local database_password

    kitchen::workspace::require "$name"

    workspace="$(kitchen::workspace::path "$name")"
    runtime_type="$(kitchen::workspace::detect_runtime "$name")"

    [[ "$runtime_type" == "laravel" ]] ||
        kitchen::fail "Workspace is not a Laravel application."

    [[ ! -e "$KITCHEN_RUNTIMES_ROOT/$name" ]] ||
        kitchen::fail "Runtime already exists for project: $name"

    [[ ! -e "$(kitchen::project::manifest_path "$name")" ]] ||
        kitchen::fail "Project manifest already exists for project: $name"

    identifier="$(kitchen::normalise_identifier "$name")"
    database_name="kitchen_${identifier}"
    database_user="kitchen_${identifier}"
    database_password="$(openssl rand -hex 24)"

    kitchen::project::create \
        "$name" \
        "laravel" \
        "$database_name" \
        "$database_user" >/dev/null

    kitchen::database::provision_postgres \
        "$database_name" \
        "$database_user" \
        "$database_password"

    kitchen::laravel::prepare_environment "$name" "$database_password"
    kitchen::laravel::create_runtime "$name"
    kitchen::laravel::install "$name"

    printf '\nProject provisioned successfully.\n'
    printf 'Manifest:  %s\n' "$(kitchen::project::manifest_path "$name")"
    printf 'Workspace: %s\n' "$workspace"
    printf 'Runtime:   %s\n' "$(kitchen::runtime::path "$name")"
    printf 'Preview:   %s\n' "$(kitchen::project::preview_url "$name")"
}
