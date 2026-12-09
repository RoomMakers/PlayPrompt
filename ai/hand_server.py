"""HandVR hand + arm tracker. Opens the webcam with OpenCV, runs MediaPipe Hand Landmarker
(fingers) and Pose Landmarker (shoulder / elbow / wrist), and streams lines to Processing over
UDP (127.0.0.1:8770).

Packets (ascii, one per line):
  H,<x>,<y>,<size>,<pinch>,<x0>,<y0>,...,<x20>,<y20>   one hand found (+21 joints)
  N                                                    no hand
  P,<aspect>,<vis>,<sx>,<sy>,<ex>,<ey>,<wx>,<wy>,<ox>,<oy>,<t>,<ang3>,<up3>,<wOverE3>
                                                       the shooting arm: shoulder, elbow, wrist,
                                                       other shoulder (for scale); t = ms clock
                                                       ang3/up3/wOverE3 = the same arm in 3D (pose world
                                                       landmarks): elbow angle (deg), wrist above shoulder and
                                                       wrist above elbow (shoulder widths). -1,0,0 if missing.
                                                       3D matters for real shooting form: the elbow points at
                                                       the hoop = at the webcam, so the 2D picture squashes the arm.
  Q                                                    no arm (body not visible)
  All x,y are 0..1 of the (already mirrored) image. aspect = width / height.
  size  : wrist -> middle-finger-MCP distance, 0..1  (bigger = hand closer to camera)
  pinch : 1 when thumb tip and index tip touch, else 0
  vis   : how sure the pose model is that shoulder, elbow and wrist are all visible (0..1)

Shooting hand: HANDVR_SHOOT_HAND = left (default) / right, or press H in the preview window to switch.
Both hands may be in the picture (guide hand + shooting hand): the tracker follows only the shooting
hand and its arm. The image is mirrored, so the user's left side is on the left of the picture.
The arm is the shooting-side arm. For the arm to be seen, sit back
so your shoulders, elbow and raised hand are all inside the webcam picture.

Shows a preview window with landmarks. Press Q in that window to quit.
"""
from __future__ import annotations

import math
import os
import shutil
import socket
import sys
import time
import urllib.request
from pathlib import Path

import cv2

HERE = Path(__file__).parent
HAND_URL = ("https://storage.googleapis.com/mediapipe-models/hand_landmarker/"
            "hand_landmarker/float16/1/hand_landmarker.task")
POSE_URL = ("https://storage.googleapis.com/mediapipe-models/pose_landmarker/"
            "pose_landmarker_lite/float16/1/pose_landmarker_lite.task")
HAND_MODEL = HERE / "models" / "hand_landmarker.task"
POSE_MODEL = HERE / "models" / "pose_landmarker_lite.task"
# LUCID_Mirror already downloaded the same pose model; copy it instead of downloading again.
POSE_MODEL_ELSEWHERE = HERE.parent.parent / "LUCID_Mirror" / "ai" / "models" / "pose_landmarker_lite.task"
UDP_ADDR = ("127.0.0.1", 8770)
SHOOT_HAND = "right" if os.environ.get("HANDVR_SHOOT_HAND", "left").lower().startswith("r") else "left"
PINCH_ON, PINCH_OFF = 0.32, 0.45   # hysteresis, relative to hand size

# MediaPipe pose landmark indices
L_SHOULDER, R_SHOULDER, L_ELBOW, R_ELBOW, L_WRIST, R_WRIST = 11, 12, 13, 14, 15, 16


def ensure_model(path: Path, url: str, copy_from: Path | None = None) -> None:
    if path.is_file() and path.stat().st_size > 1_000_000:
        return
    path.parent.mkdir(parents=True, exist_ok=True)
    if copy_from is not None and copy_from.is_file() and copy_from.stat().st_size > 1_000_000:
        shutil.copyfile(copy_from, path)
        print("Model copied:", path, flush=True)
        return
    print(f"Downloading {path.name} (once)...", flush=True)
    urllib.request.urlretrieve(url, path)
    print("Model saved:", path, flush=True)


def visibility(p) -> float:
    return min(float(getattr(p, "visibility", 1.0) or 0.0), float(getattr(p, "presence", 1.0) or 0.0))


def arm_packet(pose, hand_wrist, aspect: float, side_memory: list, world=None, force_side=None) -> str | None:
    """Pick the shooting arm and format its P packet. pose = 33 landmarks (x, y, visibility, presence).

    hand_wrist: (x, y) of the tracked hand's wrist, or None. side_memory[0] keeps the last side
    ("L"/"R") so the arm does not flip when the hand is briefly lost.
    """
    sides = {"L": (L_SHOULDER, L_ELBOW, L_WRIST, R_SHOULDER), "R": (R_SHOULDER, R_ELBOW, R_WRIST, L_SHOULDER)}
    if force_side is not None:
        side = force_side
    elif hand_wrist is not None:
        def gap(side):
            w = pose[sides[side][2]]
            return math.hypot((w.x - hand_wrist[0]) * aspect, w.y - hand_wrist[1])
        side = min(sides, key=gap)
        side_memory[0] = side
    else:
        side = side_memory[0] or min(sides, key=lambda s: pose[sides[s][2]].y)   # higher wrist
    s, e, w, o = (pose[i] for i in sides[side])
    vis = min(visibility(s), visibility(e), visibility(w))
    t = int(time.monotonic() * 1000)
    ang3, up3, w_over_e3 = -1.0, 0.0, 0.0
    if world is not None and len(world) > max(sides[side]):
        S, E, W, O = (world[i] for i in sides[side])           # metres, y points down
        u = (S.x - E.x, S.y - E.y, S.z - E.z)
        v = (W.x - E.x, W.y - E.y, W.z - E.z)
        nu, nv = math.sqrt(sum(c * c for c in u)), math.sqrt(sum(c * c for c in v))
        sw = max(math.sqrt((S.x - O.x) ** 2 + (S.y - O.y) ** 2 + (S.z - O.z) ** 2), 0.05)
        if nu > 1e-4 and nv > 1e-4:
            cos = sum(a * b for a, b in zip(u, v)) / (nu * nv)
            ang3 = math.degrees(math.acos(max(-1.0, min(1.0, cos))))
            up3 = (S.y - W.y) / sw
            w_over_e3 = (E.y - W.y) / sw
    return (f"P,{aspect:.4f},{vis:.3f},{s.x:.4f},{s.y:.4f},{e.x:.4f},{e.y:.4f},"
            f"{w.x:.4f},{w.y:.4f},{o.x:.4f},{o.y:.4f},{t},{ang3:.1f},{up3:.3f},{w_over_e3:.3f}\n")


def elbow_angle(pose_packet: str) -> float:
    v = [float(x) for x in pose_packet.strip().split(",")[1:]]
    a = v[0]
    sx, sy, ex, ey, wx, wy = v[2] * a, v[3], v[4] * a, v[5], v[6] * a, v[7]
    u = (sx - ex, sy - ey)
    w = (wx - ex, wy - ey)
    cos = (u[0] * w[0] + u[1] * w[1]) / max(math.hypot(*u) * math.hypot(*w), 1e-6)
    return math.degrees(math.acos(max(-1.0, min(1.0, cos))))


def make_detectors():
    import mediapipe as mp
    from mediapipe.tasks import python
    from mediapipe.tasks.python import vision

    hand = vision.HandLandmarker.create_from_options(vision.HandLandmarkerOptions(
        base_options=python.BaseOptions(model_asset_path=str(HAND_MODEL.resolve())),
        running_mode=vision.RunningMode.VIDEO,
        num_hands=2,                       # guide hand + shooting hand: we pick the shooting one
        min_hand_detection_confidence=0.5,
        min_hand_presence_confidence=0.5,
        min_tracking_confidence=0.5,
    ))
    pose = vision.PoseLandmarker.create_from_options(vision.PoseLandmarkerOptions(
        base_options=python.BaseOptions(model_asset_path=str(POSE_MODEL.resolve())),
        running_mode=vision.RunningMode.VIDEO,
        num_poses=1,
        min_pose_detection_confidence=0.5,
        min_pose_presence_confidence=0.5,
        min_tracking_confidence=0.5,
    ))
    return mp, hand, pose


def process(mp, hand_det, pose_det, bgr, stamp, state):
    """Run both models on one mirrored BGR frame. Returns the list of packets to send."""
    h, w = bgr.shape[:2]
    rgb = cv2.cvtColor(bgr, cv2.COLOR_BGR2RGB)
    frame = mp.Image(image_format=mp.ImageFormat.SRGB, data=rgb)
    out = []

    # pose first: it tells which arm (and so which hand) is the shooting one
    presult = pose_det.detect_for_video(frame, stamp)
    pose_lm = presult.pose_landmarks[0] if presult.pose_landmarks else None
    shoot_side, shoot_wrist = None, None
    if pose_lm is not None:
        # mirrored picture: the user's left shoulder is the one further left in the image
        left_in_image = "L" if pose_lm[L_SHOULDER].x < pose_lm[R_SHOULDER].x else "R"
        shoot_side = left_in_image if state["shoot"] == "left" else ("R" if left_in_image == "L" else "L")
        wi = L_WRIST if shoot_side == "L" else R_WRIST
        shoot_wrist = (pose_lm[wi].x, pose_lm[wi].y)

    hand_wrist = None
    result = hand_det.detect_for_video(frame, stamp)
    if result.hand_landmarks:
        hands = result.hand_landmarks
        if shoot_wrist is not None:              # the hand whose wrist sits on the shooting arm's wrist
            lm = min(hands, key=lambda h_: math.hypot((h_[0].x - shoot_wrist[0]) * w / h, h_[0].y - shoot_wrist[1]))
        else:                                    # no body: shooting hand = the one on that side of the picture
            lm = min(hands, key=lambda h_: h_[0].x if state["shoot"] == "left" else -h_[0].x)
        for other in hands:                      # guide hand: grey dots only
            if other is not lm:
                for p in other:
                    cv2.circle(bgr, (int(p.x * w), int(p.y * h)), 2, (140, 140, 140), -1)
        wrist, mcp = lm[0], lm[9]
        thumb, index = lm[4], lm[8]
        size = math.hypot(wrist.x - mcp.x, wrist.y - mcp.y) + 1e-6
        gap = math.hypot(thumb.x - index.x, thumb.y - index.y) / size
        if state["pinching"] and gap > PINCH_OFF:
            state["pinching"] = False
        elif not state["pinching"] and gap < PINCH_ON:
            state["pinching"] = True
        px, py = (thumb.x + index.x) / 2, (thumb.y + index.y) / 2
        joints = ",".join(f"{p.x:.4f},{p.y:.4f}" for p in lm)   # 21개 관절 (뼈대 손 그리기용)
        out.append(f"H,{px:.4f},{py:.4f},{size:.4f},{1 if state['pinching'] else 0},{joints}\n")
        hand_wrist = (wrist.x, wrist.y)
        for p in lm:
            cv2.circle(bgr, (int(p.x * w), int(p.y * h)), 3, (0, 255, 0), -1)
        cv2.circle(bgr, (int(px * w), int(py * h)), 12, (0, 0, 255) if state["pinching"] else (255, 200, 0), 2)
    else:
        out.append("N\n")

    if pose_lm is not None:
        world = presult.pose_world_landmarks[0] if presult.pose_world_landmarks else None
        packet = arm_packet(pose_lm, hand_wrist, w / h, state["side"], world, shoot_side)
        out.append(packet)
        v = [float(x) for x in packet.split(",")[1:]]
        pts = [(int(v[i] * w), int(v[i + 1] * h)) for i in (2, 4, 6)]
        ok = v[1] > 0.5
        color = (0, 200, 255) if ok else (90, 90, 90)
        cv2.line(bgr, pts[0], pts[1], color, 4)
        cv2.line(bgr, pts[1], pts[2], color, 4)
        for p in pts:
            cv2.circle(bgr, p, 6, color, -1)
        ang3 = v[11] if len(v) > 11 else -1
        label = f"elbow {ang3:.0f} deg (3D)" if ang3 >= 0 else f"elbow {elbow_angle(packet):.0f} deg"
        cv2.putText(bgr, label if ok else "arm: not visible (sit back)",
                    (10, 60), cv2.FONT_HERSHEY_SIMPLEX, 0.7, color, 2)
    else:
        out.append("Q\n")
        cv2.putText(bgr, "body not visible - sit back", (10, 60), cv2.FONT_HERSHEY_SIMPLEX, 0.7, (90, 90, 255), 2)
    cv2.putText(bgr, f"shooting hand: {state['shoot'].upper()}  (H = switch)", (10, h - 15),
                cv2.FONT_HERSHEY_SIMPLEX, 0.6, (255, 255, 255), 2)
    cv2.putText(bgr, "PINCH" if state["pinching"] else "open", (10, 30),
                cv2.FONT_HERSHEY_SIMPLEX, 0.8, (255, 255, 255), 2)
    return out


def main() -> None:
    ensure_model(HAND_MODEL, HAND_URL)
    ensure_model(POSE_MODEL, POSE_URL, POSE_MODEL_ELSEWHERE)
    mp, hand_det, pose_det = make_detectors()

    cam = cv2.VideoCapture(0, cv2.CAP_DSHOW if sys.platform == "win32" else 0)
    cam.set(cv2.CAP_PROP_FRAME_WIDTH, 640)
    cam.set(cv2.CAP_PROP_FRAME_HEIGHT, 480)
    if not cam.isOpened():
        raise SystemExit("Camera 0 could not open. Close other camera apps.")

    sock = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
    state = {"pinching": False, "side": [None], "shoot": SHOOT_HAND}
    stamp = 0
    print("HandVR tracker running (hand + arm) -> UDP 127.0.0.1:8770  (Q in preview window = quit)", flush=True)
    print("Sit back so your shoulders, elbow and raised hand fit in the picture.", flush=True)
    try:
        while True:
            ok, bgr = cam.read()
            if not ok:
                time.sleep(0.02)
                continue
            bgr = cv2.flip(bgr, 1)                      # mirror once, here
            stamp = max(stamp + 1, int(time.monotonic() * 1000))
            for packet in process(mp, hand_det, pose_det, bgr, stamp, state):
                sock.sendto(packet.encode(), UDP_ADDR)
            cv2.imshow("HandVR tracker (Q = quit)", bgr)
            k = cv2.waitKey(1) & 0xFF
            if k in (ord("q"), ord("Q")):
                break
            if k in (ord("h"), ord("H")):
                state["shoot"] = "right" if state["shoot"] == "left" else "left"
                print("shooting hand:", state["shoot"], flush=True)
    finally:
        hand_det.close()
        pose_det.close()
        cam.release()
        cv2.destroyAllWindows()


if __name__ == "__main__":
    main()
