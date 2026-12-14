#!/usr/bin/env bash
set -euo pipefail

# Скрипт резервного копіювання, відновлення та перевірки прав доступу до SQLite БД у Docker Compose.
# Використання:
#   ./scripts/db_backup.sh backup
#   ./scripts/db_backup.sh restore ./backups/database_20261214_112000.db
#   ./scripts/db_backup.sh check

SERVICE_NAME="${SERVICE_NAME:-web}"
DB_PATH="${DB_PATH:-/app/data/database.db}"
DATA_DIR="$(dirname "$DB_PATH")"
BACKUP_DIR="${BACKUP_DIR:-./backups}"

usage() {
    echo "Використання: $0 {backup|restore <файл_бекапу>|check}"
    exit 1
}

check_permissions() {
    echo "Перевірка прав доступу до $DATA_DIR у сервісі '$SERVICE_NAME'..."
    docker compose exec -T "$SERVICE_NAME" sh -c "
        ls -ld '$DATA_DIR'
        ls -la '$DATA_DIR'
        test -r '$DATA_DIR' && test -w '$DATA_DIR' && echo 'OK: директорія $DATA_DIR доступна для читання та запису.'
    "
}

create_backup() {
    mkdir -p "$BACKUP_DIR"
    local timestamp
    timestamp="$(date +%Y%m%d_%H%M%S)"
    local container_tmp="/tmp/sqlite_backup_${timestamp}.db"
    local host_backup="${BACKUP_DIR}/database_${timestamp}.db"

    echo "Створення консистентної резервної копії SQLite ($DB_PATH)..."
    docker compose exec -T "$SERVICE_NAME" python -c "
import sqlite3
src = sqlite3.connect('$DB_PATH')
dst = sqlite3.connect('$container_tmp')
src.backup(dst)
dst.close()
src.close()
"
    docker compose cp "${SERVICE_NAME}:${container_tmp}" "$host_backup"
    docker compose exec -T "$SERVICE_NAME" rm -f "$container_tmp"

    echo "Резервну копію збережено: $host_backup"
}

restore_backup() {
    local backup_file="${1:-}"
    if [[ -z "$backup_file" || ! -f "$backup_file" ]]; then
        echo "Помилка: файл резервної копії '$backup_file' не знайдено." >&2
        exit 1
    fi

    echo "Перевірка прав доступу до $DATA_DIR перед відновленням..."
    docker compose exec -T "$SERVICE_NAME" sh -c "mkdir -p '$DATA_DIR' && test -w '$DATA_DIR'"

    echo "Відновлення бази даних з '$backup_file' у ${SERVICE_NAME}:${DB_PATH}..."
    docker compose cp "$backup_file" "${SERVICE_NAME}:${DB_PATH}"
    docker compose restart "$SERVICE_NAME"
    echo "Базу даних відновлено, сервіс '$SERVICE_NAME' перезапущено."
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
