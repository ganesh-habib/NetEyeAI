import os
from dotenv import load_dotenv
from fastapi import FastAPI, HTTPException, Depends, Security
from fastapi.security.api_key import APIKeyHeader
from contextlib import asynccontextmanager
from datetime import datetime
from .schemas import PredictionRequest, PredictionResponse, TelemetryUploadRequest, TelemetryUploadResponse
from .services import prediction_service
from .database import init_db, insert_telemetry_batch

load_dotenv()

API_KEY = os.getenv("TELEMETRY_API_KEY", "neteye_telemetry_secret_key_123")
api_key_header = APIKeyHeader(name="X-API-Key", auto_error=True)

def get_api_key(api_key_header: str = Security(api_key_header)):
    if api_key_header == API_KEY:
        return api_key_header
    raise HTTPException(status_code=403, detail="Could not validate credentials")

@asynccontextmanager
async def lifespan(app: FastAPI):
    prediction_service.load_artifacts()
    init_db()
    yield
    print("Backend shutting down.")

app = FastAPI(
    title="NetEyeAI Prediction API",
    description="API for route-aware network prediction.",
    version="1.1.0",
    lifespan=lifespan
)

@app.get("/health")
async def health_check():
    return {
        "status": "degraded" if not prediction_service.is_loaded else "healthy",
        "model_loaded": prediction_service.is_loaded,
        "load_error": prediction_service.load_error,
        "timestamp": datetime.utcnow()
    }

@app.post("/predict", response_model=PredictionResponse)
async def predict_network(request: PredictionRequest):
    try:
        return prediction_service.predict(request)
    except Exception as e:
        raise HTTPException(status_code=500, detail=f"Prediction failed: {str(e)}")

@app.post("/telemetry", response_model=TelemetryUploadResponse)
async def upload_telemetry(request: TelemetryUploadRequest, api_key: str = Depends(get_api_key)):
    try:
        if len(request.records) > 500:
            raise HTTPException(status_code=400, detail="Batch too large. Max 500 records.")

        inserted = insert_telemetry_batch(request.records)
        rejected = len(request.records) - inserted

        return TelemetryUploadResponse(
            accepted=inserted,
            rejected=rejected,
            status="Success"
        )
    except Exception as e:
        raise HTTPException(status_code=500, detail=f"Telemetry upload failed: {str(e)}")

if __name__ == "__main__":
    import uvicorn
    uvicorn.run(app, host="0.0.0.0", port=8000)
