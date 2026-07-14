#!/usr/bin/env bash

kitchen::environment::set() {
    local file="$1"
    local key="$2"
    local value="$3"
    local temporary

    temporary="$(mktemp)"

    awk \
        -v key="$key" \
        -v value="$value" \
        '
        BEGIN {
            replaced = 0
        }

        $0 ~ "^" key "=" {
            print key "=" value
            replaced = 1
            next
        }

        {
            print
        }

        END {
            if (replaced == 0) {
                print key "=" value
            }
        }
        ' "$file" > "$temporary"

    cat "$temporary" > "$file"
    rm -f "$temporary"
}

kitchen::environment::shared_redis_password() {
    local file="$KITCHEN_SHARED_ROOT/redis/.env"
    local password

    [[ -f "$file" ]] ||
        kitchen::fail "Shared Redis environment file is missing."

    password="$(sed -n 's/^REDIS_PASSWORD=//p' "$file" | head -n 1)"

    [[ -n "$password" ]] ||
        kitchen::fail "Shared Redis password is missing."

    printf '%s\n' "$password"
}
