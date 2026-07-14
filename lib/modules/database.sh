#!/usr/bin/env bash

kitchen::database::postgres_compose() {
    docker compose \
        --project-directory "$KITCHEN_SHARED_ROOT/postgres" \
        --file "$KITCHEN_SHARED_ROOT/postgres/compose.yml" \
        "$@"
}

kitchen::database::role_exists() {
    local role="$1"

    kitchen::database::postgres_compose exec -T postgres \
        psql \
        --username=kitchen_admin \
        --dbname=postgres \
        --tuples-only \
        --no-align \
        --command="SELECT 1 FROM pg_roles WHERE rolname = '${role}';"
}

kitchen::database::database_exists() {
    local database="$1"

    kitchen::database::postgres_compose exec -T postgres \
        psql \
        --username=kitchen_admin \
        --dbname=postgres \
        --tuples-only \
        --no-align \
        --command="SELECT 1 FROM pg_database WHERE datname = '${database}';"
}

kitchen::database::ensure_role() {
    local role="$1"
    local password="$2"

    if [[ "$(kitchen::database::role_exists "$role")" == "1" ]]; then
        kitchen::database::postgres_compose exec -T postgres \
            psql \
            --username=kitchen_admin \
            --dbname=postgres \
            --set=app_user="$role" \
            --set=app_password="$password" \
            --set=ON_ERROR_STOP=1 <<'SQL'
ALTER ROLE :"app_user" PASSWORD :'app_password';
SQL
        return
    fi

    kitchen::database::postgres_compose exec -T postgres \
        psql \
        --username=kitchen_admin \
        --dbname=postgres \
        --set=app_user="$role" \
        --set=app_password="$password" \
        --set=ON_ERROR_STOP=1 <<'SQL'
CREATE ROLE :"app_user"
WITH
    LOGIN
    PASSWORD :'app_password'
    NOSUPERUSER
    NOCREATEDB
    NOCREATEROLE
    NOREPLICATION;
SQL
}

kitchen::database::ensure_database() {
    local database="$1"
    local owner="$2"

    if [[ "$(kitchen::database::database_exists "$database")" == "1" ]]; then
        return
    fi

    kitchen::database::postgres_compose exec -T postgres \
        createdb \
        --username=kitchen_admin \
        --owner="$owner" \
        "$database"
}

kitchen::database::provision_postgres() {
    local database="$1"
    local user="$2"
    local password="$3"

    kitchen::info "Provisioning PostgreSQL role: $user"
    kitchen::database::ensure_role "$user" "$password"

    kitchen::info "Provisioning PostgreSQL database: $database"
    kitchen::database::ensure_database "$database" "$user"
}
