"""Create, validate, and restore standalone SQLite backup files."""

import argparse
import os
import shutil
import sqlite3
import tempfile
from pathlib import Path


def integrity_check(path: Path) -> None:
    connection = sqlite3.connect(f"file:{path}?mode=ro", uri=True)
    try:
        result = connection.execute("PRAGMA integrity_check").fetchone()[0]
    finally:
        connection.close()
    if result != "ok":
        raise RuntimeError(f"SQLite integrity check failed for {path}: {result}")


def create_backup(source_path: Path, backup_path: Path) -> None:
    backup_path.parent.mkdir(parents=True, exist_ok=True)
    source = sqlite3.connect(source_path)
    destination = sqlite3.connect(backup_path)
    try:
        source.backup(destination)
    finally:
        destination.close()
        source.close()
    integrity_check(backup_path)


def restore_backup(backup_path: Path, database_path: Path) -> None:
    integrity_check(backup_path)
    database_path.parent.mkdir(parents=True, exist_ok=True)
    descriptor, temporary_name = tempfile.mkstemp(
        prefix=f".{database_path.name}.restore-", dir=database_path.parent
    )
    os.close(descriptor)
    temporary_path = Path(temporary_name)
    try:
        shutil.copyfile(backup_path, temporary_path)
        os.chmod(temporary_path, 0o600)
        os.replace(temporary_path, database_path)
        for suffix in ("-wal", "-shm"):
            Path(f"{database_path}{suffix}").unlink(missing_ok=True)
    finally:
        temporary_path.unlink(missing_ok=True)


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__)
    subparsers = parser.add_subparsers(dest="command", required=True)

    backup_parser = subparsers.add_parser("backup", help="create a consistent SQLite backup")
    backup_parser.add_argument("source", type=Path)
    backup_parser.add_argument("destination", type=Path)

    restore_parser = subparsers.add_parser("restore", help="validate and atomically restore a backup")
    restore_parser.add_argument("source", type=Path)
    restore_parser.add_argument("destination", type=Path)

    args = parser.parse_args()
    if args.command == "backup":
        create_backup(args.source, args.destination)
        print(f"SQLite backup created: {args.destination}")
    else:
        restore_backup(args.source, args.destination)
        print(f"SQLite database restored: {args.destination}")


if __name__ == "__main__":
    main()
