import os
import pymysql
from pymysql.cursors import DictCursor

def get_db_connection():
    return pymysql.connect(
        host=os.getenv("DB_HOST", "db"),
        port=int(os.getenv("DB_PORT", 3306)),
        user=os.getenv("DB_USER", "edu_user"),
        password=os.getenv("DB_PASSWORD", "edu_password"),
        database=os.getenv("DB_NAME", "educonnect_db"),
        charset="utf8mb4",
        cursorclass=DictCursor,
        autocommit=False
    )