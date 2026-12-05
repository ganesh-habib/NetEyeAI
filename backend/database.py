import sqlite3
from pathlib import Path
from datetime import datetime

DB_PATH = Path(__file__).parent / "telemetry.db"

def init_db():
    conn = sqlite3.connect(DB_PATH)
    cursor = conn.cursor()
    cursor.execute("""
        CREATE TABLE IF NOT EXISTS telemetry (
            idempotency_key TEXT PRIMARY KEY,
            timestamp TEXT,
            latitude REAL,
            longitude REAL,
            gps_accuracy REAL,
            speed_mps REAL,
            bearing_deg REAL,
            dbm REAL,
            rsrp REAL,
            rsrq REAL,
            sinr REAL,
            network_type TEXT,
            level INTEGER,
            target_latitude REAL,
            target_longitude REAL,
            target_distance_km REAL,
            target_bearing_deg REAL,
            trip_id TEXT,
            uploaded_at TEXT
        )
    """)
    conn.commit()
    conn.close()

def insert_telemetry_batch(records):
    conn = sqlite3.connect(DB_PATH)
    cursor = conn.cursor()

    uploaded_at = datetime.utcnow().isoformat()

    inserted_count = 0
    for r in records:
        try:
            cursor.execute("""
                INSERT INTO telemetry (
                    idempotency_key, timestamp, latitude, longitude, gps_accuracy, speed_mps, bearing_deg,
                    dbm, rsrp, rsrq, sinr, network_type, level, target_latitude, target_longitude, target_distance_km,
                    target_bearing_deg, trip_id, uploaded_at
                ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)
            """, (
                r.idempotency_key, r.timestamp.isoformat() if hasattr(r.timestamp, 'isoformat') else r.timestamp,
                r.latitude, r.longitude, r.gps_accuracy, r.speed_mps, r.bearing_deg,
                r.dbm, r.rsrp, r.rsrq, r.sinr, r.network_type, r.level,
                r.target_latitude, r.target_longitude, r.target_distance_km, r.target_bearing_deg,
                r.trip_id, uploaded_at
            ))
            inserted_count += 1
        except sqlite3.IntegrityError:
            # Ignore duplicates based on idempotency_key
            pass

    conn.commit()
    conn.close()
    return inserted_count
