"""HandVR hand tracker. Opens the webcam with OpenCV, runs MediaPipe Hand Landmarker,
and streams one line per frame to Processing over UDP (127.0.0.1:8770).

Packet (ascii):  H,<x>,<y>,<size>,<pinch>,<x0>,<y0>,...,<x20>,<y20>\n   one hand found (+21 joints)
                 N\n                            no hand
  x,y   : pinch point (between thumb tip and index tip), 0..1, already mirrored
  size  : wrist -> middle-finger-MCP distance, 0..1  (bigger = hand closer to camera)
  pinch : 1 when thumb tip and index tip touch, else 0

Shows a small preview window with landmarks. Press Q in that window to quit.
"""
from __future__ import annotations

import math
import socket
import sys
import time
import urllib.request
from pathlib import Path

import cv2

MODEL_URL = ("https://storage.googleapis.com/mediapipe-models/hand_landmarker/"
             "hand_landmarker/float16/1/hand_landmarker.task")
MODEL = Path(__file__).parent / "models" / "hand_landmarker.task"
UDP_ADDR = ("127.0.0.1", 8770)
PINCH_ON, PINCH_OFF = 0.32, 0.45   # hysteresis, relative to hand size


def ensure_model() -> None:
    if MODEL.is_file() and MODEL.stat().st_size > 1_000_000:
        return
    MODEL.parent.mkdir(parents=True, exist_ok=True)
    print("Downloading MediaPipe hand_landmarker model (once)...", flush=True)
    urllib.request.urlretrieve(MODEL_URL, MODEL)
    print("Model saved:", MODEL, flush=True)


def main() -> None:
    ensure_model()
    import mediapipe as mp
    from mediapipe.tasks import python
    from mediapipe.tasks.python import vision

    options = vision.HandLandmarkerOptions(
        base_options=python.BaseOptions(model_asset_path=str(MODEL.resolve())),
        running_mode=vision.RunningMode.VIDEO,
        num_hands=1,
        min_hand_detection_confidence=0.5,
        min_hand_presence_confidence=0.5,
        min_tracking_confidence=0.5,
    )
    cam = cv2.VideoCapture(0, cv2.CAP_DSHOW if sys.platform == "win32" else 0)
    cam.set(cv2.CAP_PROP_FRAME_WIDTH, 640)
    cam.set(cv2.CAP_PROP_FRAME_HEIGHT, 480)
    if not cam.isOpened():
        raise SystemExit("Camera 0 could not open. Close other camera apps.")

    sock = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
    pinching = False
    stamp = 0
    print("HandVR tracker running -> UDP 127.0.0.1:8770  (Q in preview window = quit)", flush=True)

    with vision.HandLandmarker.create_from_options(options) as detector:
        while True:
            ok, bgr = cam.read()
            if not ok:
                time.sleep(0.02)
                continue
            bgr = cv2.flip(bgr, 1)                      # mirror once, here
            rgb = cv2.cvtColor(bgr, cv2.COLOR_BGR2RGB)
            stamp = max(stamp + 1, int(time.monotonic() * 1000))
            frame = mp.Image(image_format=mp.ImageFormat.SRGB, data=rgb)
            result = detector.detect_for_video(frame, stamp)

            if result.hand_landmarks:
                lm = result.hand_landmarks[0]
                wrist, mcp = lm[0], lm[9]
                thumb, index = lm[4], lm[8]
                size = math.hypot(wrist.x - mcp.x, wrist.y - mcp.y) + 1e-6
                gap = math.hypot(thumb.x - index.x, thumb.y - index.y) / size
                if pinching and gap > PINCH_OFF:
                    pinching = False
                elif not pinching and gap < PINCH_ON:
                    pinching = True
                px, py = (thumb.x + index.x) / 2, (thumb.y + index.y) / 2
                joints = ",".join(f"{p.x:.4f},{p.y:.4f}" for p in lm)   # 21개 관절 (뼈대 손 그리기용)
                sock.sendto(f"H,{px:.4f},{py:.4f},{size:.4f},{1 if pinching else 0},{joints}\n".encode(), UDP_ADDR)

                h, w = bgr.shape[:2]
                for p in lm:
                    cv2.circle(bgr, (int(p.x * w), int(p.y * h)), 3, (0, 255, 0), -1)
                cv2.circle(bgr, (int(px * w), int(py * h)), 12,
                           (0, 0, 255) if pinching else (255, 200, 0), 2)
                cv2.putText(bgr, "PINCH" if pinching else "open", (10, 30),
                            cv2.FONT_HERSHEY_SIMPLEX, 0.8, (255, 255, 255), 2)
            else:
                sock.sendto(b"N\n", UDP_ADDR)

            cv2.imshow("HandVR tracker (Q = quit)", bgr)
            if cv2.waitKey(1) & 0xFF in (ord("q"), ord("Q")):
                break

    cam.release()
    cv2.destroyAllWindows()


if __name__ == "__main__":
    main()
