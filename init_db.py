"""Ініціалізує таблиці в базі даних SQLite. Запуск: python init_db.py"""
from pathlib import Path

from app import app
import models

if __name__ == "__main__":
    Path(app.config["DATABASE"]).parent.mkdir(parents=True, exist_ok=True)
    with app.app_context():
        models.init_db()
    print(f"База даних ініціалізована: {app.config['DATABASE']}")
