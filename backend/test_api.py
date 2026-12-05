from fastapi.testclient import TestClient
from main import app
from datetime import datetime

client = TestClient(app)

def test_health():
    with TestClient(app) as client:
        response = client.get("/health")
        assert response.status_code == 200
        print("HEALTH:", response.json())

def test_predict():
    with TestClient(app) as client:
        seq = [
            {
                "latitude": 10.0, "longitude": 10.0, "dbm": -100, "level": 2, "network_type": "5G NSA", "timestamp": datetime.utcnow().isoformat()
            } for _ in range(10)
        ]

        req_a = {
            "sequence": seq,
            "target_latitude": 10.1,
            "target_longitude": 10.1,
            "target_distance_km": 2.5,
            "target_bearing": 180.0
        }

        response = client.post("/predict", json=req_a)
        assert response.status_code == 200
        print("PREDICT:", response.json())

if __name__ == "__main__":
    test_health()
    test_predict()