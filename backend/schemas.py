from pydantic import BaseModel, Field
from typing import List, Optional
from datetime import datetime

class Measurement(BaseModel):
    latitude: float = Field(..., example=-3.0421)
    longitude: float = Field(..., example=-60.0061)
    dbm: float = Field(..., example=-105.0)
    level: int = Field(..., ge=0, le=4, example=2)
    network_type: str = Field(..., example="4G")
    timestamp: datetime = Field(..., example="2023-08-21T12:55:21")

class PredictionRequest(BaseModel):
    sequence: List[Measurement] = Field(..., min_items=10, max_items=10)
    target_latitude: float = Field(..., example=-3.01)
    target_longitude: float = Field(..., example=-60.05)
    target_distance_km: float = Field(..., example=2.5)
    target_bearing: float = Field(..., example=180.0)

class PredictionResponse(BaseModel):
    prediction_available: bool
    predicted_level: int = -1
    status: str
    probabilities: List[float] = []
    confidence: float = 0.0
    prediction_horizon: str = "2-5 km"
    target_latitude: float
    target_longitude: float
    timestamp: datetime
    error_message: str = ""

class TelemetryRecord(BaseModel):
    idempotency_key: str
    timestamp: datetime
    latitude: float
    longitude: float
    gps_accuracy: Optional[float] = None
    speed_mps: Optional[float] = None
    bearing_deg: Optional[float] = None
    dbm: float
    rsrp: Optional[float] = None
    rsrq: Optional[float] = None
    sinr: Optional[float] = None
    network_type: str
    level: int
    target_latitude: Optional[float] = None
    target_longitude: Optional[float] = None
    target_distance_km: Optional[float] = None
    target_bearing_deg: Optional[float] = None
    trip_id: str

class TelemetryUploadRequest(BaseModel):
    records: List[TelemetryRecord]

class TelemetryUploadResponse(BaseModel):
    accepted: int
    rejected: int
    status: str
