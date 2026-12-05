import numpy as np
import joblib
from pathlib import Path
from datetime import datetime
from typing import List, Tuple
from .schemas import Measurement, PredictionRequest, PredictionResponse

class PredictionService:
    def __init__(self):
        self.model = None
        self.scaler_seq = None
        self.scaler_tgt = None
        self.label_encoder = None
        self.base_dir = Path(__file__).parent.parent

        # 4-class mapping
        self.level_map = {
            0: "Poor/No Network",
            1: "Fair",
            2: "Good",
            3: "Excellent"
        }
        self.is_loaded = False
        self.load_error = "Model not loaded yet."

    def load_artifacts(self):
        try:
            model_path = self.base_dir / "ai_model" / "data" / "models" / "lgbm_route_aware_4class.pkl"
            scaler_seq_path = self.base_dir / "ai_model" / "data" / "models" / "scaler_seq_4class.pkl"
            scaler_tgt_path = self.base_dir / "ai_model" / "data" / "models" / "scaler_tgt_4class.pkl"
            le_path = self.base_dir / "ai_model" / "data" / "models" / "label_encoder_net_4class.pkl"

            if not model_path.exists() or not scaler_seq_path.exists() or not scaler_tgt_path.exists() or not le_path.exists():
                self.is_loaded = False
                self.load_error = "Model artifacts missing. Operating in graceful degradation mode."
                print(f"⚠️ {self.load_error}")
                return

            self.model = joblib.load(str(model_path))
            self.scaler_seq = joblib.load(str(scaler_seq_path))
            self.scaler_tgt = joblib.load(str(scaler_tgt_path))
            self.label_encoder = joblib.load(str(le_path))

            self.is_loaded = True
            self.load_error = ""
            print("✅ Experimental 4-Class Route-Aware LightGBM loaded.")
        except Exception as e:
            self.is_loaded = False
            self.load_error = f"Error loading models: {e}"
            print(f"⚠️ {self.load_error}")

    def preprocess(self, req: PredictionRequest) -> np.ndarray:
        # 1. Process Sequence (10 timesteps x 8 features)
        seq_data = []
        # Need to reconstruct dBm_trend (dBm[t] - dBm[t-5]). Since we have 10 steps, for i < 5 we assume 0.0 trend
        # Or more accurately, we just calculate it manually across the 10 steps we received.
        dbms = [m.dbm for m in req.sequence]

        for i, m in enumerate(req.sequence):
            # Encode network type
            try:
                net_enc = self.label_encoder.transform([m.network_type])[0]
            except ValueError:
                net_enc = 0

            hour = m.timestamp.hour
            hour_sin = np.sin(2 * np.pi * hour / 24)
            hour_cos = np.cos(2 * np.pi * hour / 24)

            dbm_trend = 0.0
            if i >= 5:
                dbm_trend = m.dbm - dbms[i-5]

            # Feature order: ['latitude', 'longitude', 'rsrp_dbm', 'current_level', 'network_type_enc', 'hour_sin', 'hour_cos', 'dBm_trend']
            seq_data.append([
                m.latitude,
                m.longitude,
                m.dbm,
                float(m.level),
                float(net_enc),
                hour_sin,
                hour_cos,
                dbm_trend
            ])

        seq_np = np.array(seq_data)
        scaled_seq = self.scaler_seq.transform(seq_np)
        flat_seq = scaled_seq.flatten() # 10 * 8 = 80 features

        # 2. Process Context (4 features)
        # Order: ['target_latitude', 'target_longitude', 'target_distance_km', 'target_bearing_deg']
        ctx_np = np.array([[req.target_latitude, req.target_longitude, req.target_distance_km, req.target_bearing]])
        scaled_ctx = self.scaler_tgt.transform(ctx_np)

        # 3. Combine
        final_input = np.hstack([flat_seq, scaled_ctx[0]]) # 80 + 4 = 84 features
        return final_input.reshape(1, -1)

    def predict(self, req: PredictionRequest) -> PredictionResponse:
        if not self.is_loaded:
            return PredictionResponse(
                prediction_available=False,
                status="AI forecast unavailable",
                target_latitude=req.target_latitude,
                target_longitude=req.target_longitude,
                timestamp=datetime.utcnow(),
                error_message=self.load_error
            )

        try:
            X_input = self.preprocess(req)

            probs = self.model.predict_proba(X_input)[0]
            pred_class = int(np.argmax(probs))
            confidence = float(probs[pred_class])

            status = f"Experimental AI Estimate: {self.level_map.get(pred_class, 'Unknown')}"

            return PredictionResponse(
                prediction_available=True,
                predicted_level=pred_class,
                status=status,
                probabilities=probs.tolist(),
                confidence=confidence,
                target_latitude=req.target_latitude,
                target_longitude=req.target_longitude,
                timestamp=datetime.utcnow()
            )
        except Exception as e:
            return PredictionResponse(
                prediction_available=False,
                status="AI forecast failed",
                target_latitude=req.target_latitude,
                target_longitude=req.target_longitude,
                timestamp=datetime.utcnow(),
                error_message=str(e)
            )

prediction_service = PredictionService()
