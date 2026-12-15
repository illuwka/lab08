#!/usr/bin/env bash
set -euo pipefail

# Резервне копіювання та безпечне відновлення SQLite у Docker Compose.
# Використання:
#   ./scripts/db_backup.sh backup
#   ./scripts/db_backup.sh restore ./backups/database_YYYYMMDD_HHMMSS.db
#   ./scripts/db_backup.sh check

SERVICE_NAME="${SERVICE_NAME:-web}"
if [[ -z "${DB_PATH:-}" && -z "${DATABASE_PATH:-}" && -f .env ]]; then
    DATABASE_PATH="$(sed -n 's/^DATABASE_PATH=//p' .env | head -n 1)"
fi
DB_PATH="${DB_PATH:-${DATABASE_PATH:-/app/data/database.db}}"
DATA_DIR="$(dirname "$DB_PATH")"
BACKUP_DIR="${BACKUP_DIR:-./backups}"

usage() {
    echo "Використання: $0 {backup|restore <файл_резервної_копії>|check}"
    exit 1
}

check_permissions() {
    echo "Перевірка доступу сервісу '$SERVICE_NAME' до $DATA_DIR..."
    docker compose exec -T "$SERVICE_NAME" sh -c '
        set -e
        ls -ld "$1"
        test -r "$1" && test -w "$1"
        probe="$1/.permission-check-$$"
        : > "$probe"
        rm -f "$probe"
        echo "OK: каталог доступний для читання та запису."
    ' sh "$DATA_DIR"
}

create_backup() {
    mkdir -p "$BACKUP_DIR"
    local timestamp container_tmp host_backup
    timestamp="$(date -u +%Y%m%d_%H%M%S)"
    container_tmp="/tmp/sqlite_backup_${timestamp}_$$.db"
    host_backup="${BACKUP_DIR}/database_${timestamp}.db"

    echo "Створення узгодженої копії SQLite ($DB_PATH)..."
    docker compose exec -T "$SERVICE_NAME" \
        python scripts/sqlite_backup.py backup "$DB_PATH" "$container_tmp"
    docker compose cp "${SERVICE_NAME}:${container_tmp}" "$host_backup"
    docker compose exec -T "$SERVICE_NAME" rm -f "$container_tmp"
    echo "Резервну копію збережено: $host_backup"
}

restore_backup() {
    local backup_file
    backup_file="${1:-}"
    if [[ -z "$backup_file" || ! -f "$backup_file" ]]; then
        echo "Помилка: файл резервної копії '$backup_file' не знайдено." >&2
        exit 1
    fi
    backup_file="$(cd "$(dirname "$backup_file")" && pwd)/$(basename "$backup_file")"

    echo "Зупинка '$SERVICE_NAME' перед заміною БД..."
    docker compose stop "$SERVICE_NAME"
    if ! docker compose run --rm --no-deps \
        -v "$backup_file:/tmp/restore.db:ro" \
        --entrypoint python "$SERVICE_NAME" \
        scripts/sqlite_backup.py restore /tmp/restore.db "$DB_PATH"; then
        echo "Відновлення не вдалося; запускаю '$SERVICE_NAME' знову." >&2
        docker compose up -d "$SERVICE_NAME" || true
        return 1
    fi
    docker compose up -d "$SERVICE_NAME"
    echo "Базу даних відновлено; сервіс '$SERVICE_NAME' запущено."
}

case "${1:-}" in
    backup)
        create_backup
        ;;
    restore)
        restore_backup "${2:-}"
        ;;
    check)
        check_permissions
        ;;
    *)
        usage
        ;;
esac
