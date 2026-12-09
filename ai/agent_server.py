"""HandVR scene agent.

Processing (HandVR.pde)  --UDP 8771-->  this agent  --UDP 8772-->  Processing

Incoming JSON (utf-8):
  {"type":"state",  "state":{...}}                       heartbeat, once a second
  {"type":"prompt", "text":"...", "state":{...}}         the user typed a command
  {"type":"moved",  "id":"red", "from":[x,z], "to":[x,z], "state":{...}}
                                                         the user moved a ball by hand
Outgoing JSON:
  {"type":"pong",    "mode":"llm"|"rules"}
  {"type":"status",  "text":"..."}
  {"type":"actions", "say":"...", "actions":[{"op":...}, ...]}

Brains (HANDVR_BRAIN = claude-code | anthropic | gemini | rules forces one; default: first available):
  claude-code : the Claude Code CLI ("claude -p") installed and logged in on this PC.
                Uses your Claude subscription, no API key needed.
  anthropic   : Anthropic Messages API (key in ANTHROPIC_API_KEY or ai/api_key.txt, starts with sk-ant-)
  gemini      : Google Gemini API (key in GEMINI_API_KEY or ai/gemini_key.txt)
  rules       : offline keyword parser (Korean / English). Used when nothing else is available.

You can also type a command into this console window and press Enter.
"""
from __future__ import annotations

import json
import math
import os
import re
import shutil
import socket
import subprocess
import sys
import tempfile
import threading
import time
import urllib.error
import urllib.request
from pathlib import Path

LISTEN = ("127.0.0.1", 8771)
SKETCH = ("127.0.0.1", 8772)
MODEL = os.environ.get("HANDVR_MODEL", "claude-haiku-5-5")
API_URL = "https://api.anthropic.com/v1/messages"
KEY_FILE = Path(__file__).parent / "api_key.txt"
# Google Gemini (has a free tier): key in GEMINI_API_KEY or ai/gemini_key.txt. Used first when present.
GEMINI_MODEL = os.environ.get("HANDVR_GEMINI_MODEL", "gemini-3.8-flash")
# If the first model is not available for this key (HTTP 404), the next ones are tried in order.
GEMINI_FALLBACKS = ["gemini-3.5-flash", "gemini-flash-latest", "gemini-2.5-flash"]
GEMINI_URL = "https://generativelanguage.googleapis.com/v1beta/models/{model}:generateContent"
GEMINI_KEY_FILE = Path(__file__).parent / "gemini_key.txt"

# Claude Code CLI: model alias or full name ("haiku" is the fastest), and how long one answer may take.
CLAUDE_CODE_MODEL = os.environ.get("HANDVR_CLAUDE_MODEL", "haiku")
CLAUDE_CODE_TIMEOUT = 60

ROOM_W, ROOM_D = 4.0, 8.0          # x: -4..4   z: 0..8   (player starts at z=0.8 looking toward +z)
X_CENTER = 0.0
Z_FRONT, Z_MID = 2.0, 4.0          # default spots when the user names no place
# 공 자리 "앞/왼쪽/뒤..." 는 지금 서 있는 곳과 보는 방향 기준 (친구 feat/court-theme): (앞으로 m, 오른쪽으로 m)
# 벽에 붙는 물건(농구대·점수판·두더지·창문·문)은 rel 로 보내고 스케치(Placement.pde)가 벽을 찾는다
REL_SPOTS = {
    "front": (2.0, 0.0), "front_left": (2.0, -1.5), "front_right": (2.0, 1.5),
    "left": (1.0, -1.8), "right": (1.0, 1.8),
    "back": (-1.5, 0.0), "back_left": (-1.5, -1.5), "back_right": (-1.5, 1.5),
    "far_front": (4.0, 0.0), "far_left": (4.0, -1.5), "far_right": (4.0, 1.5),
}
WALLS = ("back", "left", "right", "near")  # near = the wall behind the start spot (z = 0)
RELS = ("front", "left", "right", "behind")  # relative to where the player stands and looks (the sketch works out the wall)
MOLE_WALLS = WALLS   # whack-a-mole machine stands against a wall (default back, left of the hoop)
HOOP_Z = 7.2                       # default hoop spot (pole) near the far wall, rim faces the player
BALL_COLORS = ["red", "blue", "green", "yellow", "orange", "purple", "pink", "white"]
THEMES = ("default", "space", "game", "court")   # room look: 기본 / 우주 / 게임방 (Render.pde) / 농구장 (Theme.pde)


# ----------------------------------------------------------------------------- helpers

def clamp(v, lo, hi):
    return max(lo, min(hi, v))


def balls_of(state):
    return {b["id"]: b for b in state.get("balls", [])}


def next_id(color, taken):
    if color not in taken:
        return color
    n = 2
    while f"{color}{n}" in taken:
        n += 1
    return f"{color}{n}"


def ring_boxes(cx, cz, radius, count, tag):
    """Boxes on a circle around (cx, cz)."""
    out = []
    for i in range(count):
        a = 2 * math.pi * i / count
        x = clamp(cx + radius * math.cos(a), -ROOM_W + 0.3, ROOM_W - 0.3)
        z = clamp(cz + radius * math.sin(a), 0.3, ROOM_D - 0.3)
        out.append({"op": "add_box", "x": round(x, 2), "z": round(z, 2),
                    "w": 0.36, "h": 0.55, "d": 0.36, "tag": tag})
    return out


BIN_WALL = 0.05          # same as Box.WALL in Box.pde
PUT_IN_GAP = 0.8         # seconds between balls when several are put into a container
SHOT_GAP = 1.3           # seconds between shots when several balls are shot


def bin_size_for(n, r=0.22):
    """Side of a square container that holds n balls in one layer (1.2 m holds 4, 1.75 m holds 9)."""
    cols = max(2, math.ceil(math.sqrt(n)))
    return round(cols * (2 * r + 0.1) + 2 * BIN_WALL + 0.1, 2)


def free_slot(box, r, others):
    """A spot inside the container where a ball of radius r does not touch the balls already there.

    Slots are a grid that fits the inside of the box; if all are taken, the ball goes on top
    (into the hollow between four balls, or the middle), and physics settles it.
    """
    gap = 0.06
    half_x = box["w"] / 2 - BIN_WALL - r - 0.02
    half_z = box["d"] / 2 - BIN_WALL - r - 0.02

    def axis(half):
        if half <= 0:
            return [0.0]
        n = int(2 * half // (2 * r + gap)) + 1
        return [0.0] if n == 1 else [-half + 2 * half * i / (n - 1) for i in range(n)]

    xs, zs = axis(half_x), axis(half_z)
    slots = sorted(((box["x"] + dx, box["z"] + dz) for dx in xs for dz in zs),
                   key=lambda p: (p[0] - box["x"]) ** 2 + (p[1] - box["z"]) ** 2)
    for sx, sz in slots:
        if all(math.hypot(sx - ox, sz - oz) >= r + orr + gap for (ox, oz), orr in others):
            return sx, sz
    # full: second layer, between the balls below
    hollows = [((xs[i] + xs[i + 1]) / 2, (zs[j] + zs[j + 1]) / 2)
               for i in range(len(xs) - 1) for j in range(len(zs) - 1)] or [(0.0, 0.0)]
    taken = sum(1 for (ox, oz), _ in others) - len(slots)
    hx, hz = hollows[max(taken, 0) % len(hollows)]
    return box["x"] + hx, box["z"] + hz


def expand(actions, state):
    """Turn high-level actions into what the sketch understands.

    - gives new balls an id
    - expands {"op":"surround"} into a ring of add_box (around the ball's position
      *after* the moves earlier in the same plan)
    - turns {"op":"add_container"} into an open-top add_box, and {"op":"put_in"} into a move to a
      free spot inside a container (making a container first when the room has none)
    - clamps positions into the room
    """
    balls = balls_of(state)
    pos = {i: (b["x"], b["z"]) for i, b in balls.items()}
    taken = set(pos)
    out = []
    bins = [dict(b) for b in state.get("boxes", []) if b.get("open")]     # containers, oldest first
    radius = {i: float(b.get("r", 0.22)) for i, b in balls.items()}
    kinds = {i: b.get("kind", "plain") for i, b in balls.items()}
    hoops = len(state.get("hoops", []))
    mole = bool(state.get("mole_machine"))                                # a whack-a-mole machine exists
    n_shot = 0
    created = set()                                                       # balls made in this plan: shoot after they land
    n_put = 0                                                             # put_in so far: each one starts later
    put_left = sum(1 for a in actions if isinstance(a, dict) and a.get("op") == "put_in")

    def add_bin(a):
        default = bin_size_for(max(put_left, 1))
        w = clamp(float(a.get("w", default)), 0.6, 3.0)
        d = clamp(float(a.get("d", default)), 0.6, 3.0)
        box = {"op": "add_box", "open": True,
               "x": round(clamp(float(a.get("x", 0)), -ROOM_W + w / 2 + 0.05, ROOM_W - w / 2 - 0.05), 2),
               "z": round(clamp(float(a.get("z", 3.0)), d / 2 + 0.05, ROOM_D - d / 2 - 0.05), 2),
               "w": w, "h": clamp(float(a.get("h", 0.5)), 0.25, 1.2), "d": d,
               "tag": str(a.get("tag") or "container")}
        out.append(box)
        bins.append(box)
        return len(bins) - 1

    def inside(box, x, z):
        return abs(x - box["x"]) < box["w"] / 2 and abs(z - box["z"]) < box["d"] / 2
    for a in actions:
        if not isinstance(a, dict):
            continue
        op = a.get("op")
        if op == "move" and a.get("id") in pos:
            x = clamp(float(a.get("x", pos[a["id"]][0])), -ROOM_W + 0.4, ROOM_W - 0.4)
            z = clamp(float(a.get("z", pos[a["id"]][1])), 0.4, ROOM_D - 0.4)
            pos[a["id"]] = (x, z)
            out.append({"op": "move", "id": a["id"], "x": round(x, 2), "z": round(z, 2)})
        elif op == "create_ball":
            kind = "basketball" if "basketball" in (a.get("kind"), a.get("color")) else "plain"
            color = "orange" if kind == "basketball" else a.get("color", "red")
            if color not in BALL_COLORS:
                color = "white"
            base = "basketball" if kind == "basketball" else color
            new_id = a.get("id") if a.get("id") and a.get("id") not in taken else next_id(base, taken)
            taken.add(new_id)
            x = clamp(float(a.get("x", 0)), -ROOM_W + 0.4, ROOM_W - 0.4)
            z = clamp(float(a.get("z", Z_FRONT if kind == "basketball" else Z_MID)), 0.4, ROOM_D - 0.4)
            r = 0.18 if kind == "basketball" else clamp(float(a.get("r", 0.2)), 0.08, 0.5)
            pos[new_id] = (x, z)
            radius[new_id] = r
            kinds[new_id] = kind
            created.add(new_id)
            out.append({"op": "create_ball", "id": new_id, "color": color, "kind": kind,
                        "x": round(x, 2), "z": round(z, 2), "r": r})
        elif op == "add_hoop":
            if a.get("rel") in RELS:                                      # 나 기준 방향의 벽을 등지고 (스케치가 계산)
                out.append({"op": "add_hoop", "rel": a["rel"]})
            elif a.get("wall") in WALLS:                                  # 그 벽을 등지고, 방 안쪽을 보고
                hp = {"op": "add_hoop", "wall": a["wall"]}
                if isinstance(a.get("pos"), (int, float)):
                    hp["pos"] = round(float(a["pos"]), 2)
                out.append(hp)
            else:
                out.append({"op": "add_hoop", "x": round(clamp(float(a.get("x", 0)), -ROOM_W + 0.7, ROOM_W - 0.7), 2),
                            "z": round(clamp(float(a.get("z", HOOP_Z)), 2.0, ROOM_D - 0.6), 2)})
            hoops += 1
        elif op == "remove_hoop":
            out.append({"op": "remove_hoop"})
            hoops = 0
        elif op == "add_mole_machine":
            wall = a.get("wall") if a.get("wall") in MOLE_WALLS else "back"
            mm = {"op": "add_mole_machine", "wall": wall}
            if a.get("rel") in RELS:                                      # 나 기준 방향: 벽·위치는 스케치가 계산
                mm = {"op": "add_mole_machine", "rel": a["rel"]}
            elif isinstance(a.get("pos"), (int, float)):                    # along the wall: x for back, z for left/right
                mm["pos"] = round(clamp(float(a["pos"]), -ROOM_W + 0.95, ROOM_W - 0.95) if wall in ("back", "near")
                                  else clamp(float(a["pos"]), 1.8, ROOM_D - 0.95), 2)
            out.append(mm)
            mole = True
        elif op == "start_mole_game":
            if not mole:                                                  # no machine yet: put one down first
                out.append({"op": "add_mole_machine", "wall": "back"})
                mole = True
            out.append({"op": "start_mole_game"})
        elif op == "remove_mole_machine":
            out.append({"op": "remove_mole_machine"})
            mole = False
        elif op == "add_scoreboard":
            wall = a.get("wall") if a.get("wall") in WALLS else "left"
            sb = {"op": "add_scoreboard", "wall": wall}
            if a.get("rel") in RELS:
                sb = {"op": "add_scoreboard", "rel": a["rel"]}
            elif isinstance(a.get("pos"), (int, float)):
                sb["pos"] = round(float(a["pos"]), 2)
            out.append(sb)
        elif op == "remove_scoreboard":
            out.append({"op": "remove_scoreboard", "wall": a.get("wall") if a.get("wall") in WALLS else ""})
        elif op == "reset_score":
            out.append({"op": "reset_score"})
        elif op == "shoot":
            ids = [a["id"]] if a.get("id") in pos else [i for i in pos if kinds.get(i) == "basketball"][:1]
            if not ids or hoops == 0:                                    # no hoop: nothing to shoot at
                continue
            out.append({"op": "shoot", "id": ids[0],
                        "delay": round(SHOT_GAP * n_shot + (1.0 if ids[0] in created else 0), 2)})
            n_shot += 1
        elif op == "remove" and a.get("id") in pos:
            pos.pop(a["id"])
            out.append({"op": "remove", "id": a["id"]})
        elif op == "surround" and a.get("id") in pos:
            tag = "around:" + a["id"]
            out.append({"op": "clear_boxes", "tag": tag})
            cx, cz = pos[a["id"]]
            radius = clamp(float(a.get("radius", 0.85)), 0.5, 2.0)
            count = int(clamp(int(a.get("count", 6)), 3, 12))
            out.extend(ring_boxes(cx, cz, radius, count, tag))
        elif op == "add_container":
            add_bin(a)
        elif op == "put_in" and a.get("id") in pos:
            tag = a.get("tag") or a.get("container")
            k = next((i for i in range(len(bins) - 1, -1, -1) if bins[i].get("tag") == tag), None) if tag else None
            if k is None:
                k = len(bins) - 1 if bins else add_bin({})
            box = bins[k]
            put_left -= 1
            if inside(box, *pos[a["id"]]):
                continue                                                  # already in this container
            r = radius.get(a["id"], 0.22)
            others = [(pos[i], radius.get(i, 0.22)) for i in pos if i != a["id"] and inside(box, *pos[i])]
            x, z = free_slot(box, r, others)
            pos[a["id"]] = (x, z)
            out.append({"op": "move", "id": a["id"], "x": round(x, 2), "z": round(z, 2),
                        "delay": round(PUT_IN_GAP * n_put, 2)})           # one ball at a time
            n_put += 1
        elif op == "add_box":
            out.append({"op": "add_box",
                        "x": round(clamp(float(a.get("x", 0)), -ROOM_W + 0.2, ROOM_W - 0.2), 2),
                        "z": round(clamp(float(a.get("z", Z_MID)), 0.2, ROOM_D - 0.2), 2),
                        "w": clamp(float(a.get("w", 0.4)), 0.1, 3.0),
                        "h": clamp(float(a.get("h", 0.6)), 0.1, 2.5),
                        "d": clamp(float(a.get("d", 0.4)), 0.1, 3.0),
                        "tag": str(a.get("tag", "box"))})
        elif op == "clear_boxes":
            tag = str(a.get("tag", ""))
            bins[:] = [] if not tag else [b for b in bins if b.get("tag") != tag]
            out.append({"op": "clear_boxes", "tag": tag})
        elif op == "set_color" and a.get("id") in pos and a.get("color") in BALL_COLORS:
            out.append({"op": "set_color", "id": a["id"], "color": a["color"]})
        elif op == "set_gravity":
            out.append({"op": "set_gravity", "value": clamp(float(a.get("value", 9.8)), 0.0, 30.0)})
        elif op == "add_window":
            wall = a.get("wall") if a.get("wall") in WALLS else "back"
            w = {"op": "add_window", "wall": wall}
            if a.get("rel") in RELS:
                w = {"op": "add_window", "rel": a["rel"]}
            elif isinstance(a.get("pos"), (int, float)):                  # along the wall: x for back/near, z for left/right
                w["pos"] = round(clamp(float(a["pos"]), -ROOM_W + 1.2, ROOM_W - 1.2) if wall in ("back", "near")
                                 else clamp(float(a["pos"]), 1.2, ROOM_D - 1.2), 2)
            out.append(w)
        elif op in ("open_window", "close_window"):
            w = {"op": op, "side": a.get("side") if a.get("side") in ("left", "right", "both") else "both"}
            if a.get("wall") in WALLS:
                w["wall"] = a["wall"]
            out.append(w)
        elif op == "add_door":                                           # 문 + 옆방 (한 개만, 새로 달면 옮겨짐)
            if a.get("rel") in RELS:
                out.append({"op": "add_door", "rel": a["rel"]})
            elif a.get("wall") in WALLS:
                d = {"op": "add_door", "wall": a["wall"]}
                if isinstance(a.get("pos"), (int, float)):
                    d["pos"] = round(float(a["pos"]), 2)
                out.append(d)
            else:
                out.append({"op": "add_door", "rel": "front"})
        elif op in ("open_door", "close_door", "remove_door"):
            out.append({"op": op})
        elif op == "remove_window":
            out.append({"op": "remove_window", "wall": a.get("wall") if a.get("wall") in WALLS else ""})
        elif op == "set_theme" and a.get("theme") in THEMES:               # only the look of the room changes
            out.append({"op": "set_theme", "theme": a["theme"]})
        elif op == "reset":
            bins.clear()
            hoops = 0
            mole = False
            out.append({"op": "reset"})
    return out


# ----------------------------------------------------------------------------- rule brain

COLOR_WORDS = {
    "red": ["빨간", "빨강", "붉은", "레드", "red"],
    "blue": ["파란", "파랑", "푸른", "블루", "blue"],
    "green": ["초록", "녹색", "그린", "green"],
    "yellow": ["노란", "노랑", "옐로", "yellow"],
    "orange": ["주황", "오렌지", "orange"],
    "purple": ["보라", "퍼플", "purple"],
    "pink": ["분홍", "핑크", "pink"],
    "white": ["하얀", "흰", "화이트", "white"],
}
KO_COLOR = {"red": "빨간", "blue": "파란", "green": "초록", "yellow": "노란", "orange": "주황",
            "purple": "보라", "pink": "분홍", "white": "하얀"}
W_OBSTACLE = ["장애물", "울타리", "벽", "막아", "둘러", "가둬", "obstacle", "wall", "fence"]
W_REMOVE = ["없애", "지워", "삭제", "치워", "제거", "remove", "delete", "clear"]
W_CREATE = ["만들", "추가", "생성", "하나 더", "create", "add", "spawn"]
W_RESET = ["리셋", "초기화", "처음으로", "reset"]
W_RESTORE = ["정리", "원래대로", "되돌", "다시 배치", "제자리", "restore", "tidy"]
W_ALL = ["모든", "전부", "모두", "all"]
W_NEAR = ["옆", "근처", "곁"]
W_BIN = ["상자", "박스", "바구니", "통에", "통을", "통 ", "basket", "crate", "container", "bin"]
W_PUT = ["넣", "담", "put", "into", "inside"]
W_HOOP = ["농구대", "골대", "골망", "hoop"]
W_BASKETBALL = ["농구공", "농구고", "basketball"]
W_SCOREBOARD = ["점수판", "스코어보드", "전광판", "scoreboard"]
W_SCORE_RESET = ["점수 초기화", "점수 리셋", "점수 0", "점수 지워", "reset score"]
W_SHOOT = ["슛", "던져", "쏴", "골 넣", "shoot"]
W_MOLE = ["두더지", "mole", "whack"]
W_START = ["시작", "스타트", "해보자", "게임 하자", "start", "play"]
W_THEME = ["배경", "분위기", "테마", "느낌", "theme", "background", "mood"]
W_SPACE = ["우주", "은하", "행성", "space", "galaxy"]
W_GAME = ["게임방", "게임 방", "게임장", "오락실", "피시방", "pc방", "arcade", "game room", "gameroom", "네온"]
W_DEFAULT = ["기본", "원래", "처음", "보통", "되돌", "default"]
W_COURT = ["농구장", "농구 코트", "농구코트", "코트", "체육관", "court", "gym"]
W_SURFACE = ["바닥", "벽", "천장", "floor", "wall", "ceiling"]          # "바닥도 벽도" after a theme = same request
W_OBSTACLE_ONLY = ["장애물", "울타리", "막아", "둘러", "가둬", "obstacle", "fence"]
W_WINDOW = ["창문", "window"]
NOT_DOOR = ["창문", "문장", "질문", "주문", "문제", "문자", "문의", "방문", "문구", "소문", "신문"]


def is_door(clause):
    """'문' 이 들어 있지만 창문·질문 같은 다른 낱말이 아닐 때"""
    t = clause
    for w in NOT_DOOR:
        t = t.replace(w, "")
    return "문" in t or "door" in t
W_OPEN = ["열어", "열기", "열고", "열자", "열어줘", "열려", "open"]
W_CLOSE = ["닫아", "닫기", "닫고", "닫자", "닫아줘", "close", "shut"]
THEME_KO = {"default": "기본", "space": "우주", "game": "게임방", "court": "농구장"}


REL_KO = {"front": "앞쪽", "left": "왼쪽", "right": "오른쪽", "behind": "뒤쪽"}


def find_rel(clause):
    """'내 앞에 / 왼쪽에 / 오른쪽에 / 뒤에' 처럼 벽 이름 없이 말하면 나 기준 방향. '왼쪽 벽에' 처럼 벽을 말하면 None"""
    if "벽" in clause or "wall" in clause:
        return None
    if has(clause, ["왼쪽", "왼편", "좌측", "left"]):
        return "left"
    if has(clause, ["오른쪽", "오른편", "우측", "right"]):
        return "right"
    if has(clause, ["뒤에", "뒤쪽", "뒷쪽", "등 뒤", "뒤로", "behind"]):
        return "behind"
    if has(clause, ["앞에", "앞쪽", "앞으로", "정면", "눈앞", "in front"]):
        return "front"
    return None


def has(text, words):
    return any(w in text for w in words)


def split_clauses(text):
    """Split a sentence into steps: '... 배치하고, ... 옮긴 다음 ... 만들어줘' -> 3 clauses."""
    t = text.strip()
    # sequencing '뒤/후' only when it follows a verb form ending in ㄴ (옮긴 뒤, 만든 후)
    chars = list(t)
    for m in list(re.finditer(r"(\S) (뒤|후)(에)?(?= |,|$)", t)):
        prev = m.group(1)
        if "가" <= prev <= "힣" and (ord(prev) - 0xAC00) % 28 == 4:
            for i in range(m.start(2), m.end()):
                chars[i] = "|"
    t = "".join(chars)
    for verb in ("만들고", "세우고", "세워고", "놓고", "달고", "넣고", "바꾸고", "열고", "닫고", "설치하고", "만들어서", "세워서", "놓아서", "달아서", "바꿔서", "해서"):
        t = t.replace(verb + " ", verb + "|")                   # '농구대 만들고 공 만들어서 슛해줘' -> 3 steps
    parts = re.split(r"\||,|\.|;|그리고|다음에|다음|하고|\bthen\b|\band\b", t)
    return [p.strip() for p in parts if p.strip()]


def find_colors(clause):
    """Colors mentioned, in order of appearance: [(index, color)]."""
    found = []
    for color, words in COLOR_WORDS.items():
        for w in words:
            i = clause.find(w)
            if i >= 0:
                found.append((i, color, len(w)))
                break
    return sorted(found)


def player_frame(state):
    """(x, z, forward, right) of the player now. forward/right are unit (dx, dz) on the floor (see Player.pde)."""
    p = state.get("player") or {}
    yaw = float(p.get("yaw", 0.0))
    return (float(p.get("x", 0.0)), float(p.get("z", 0.8)),
            (math.sin(yaw), math.cos(yaw)), (math.cos(yaw), -math.sin(yaw)))


def rel_spot(state, ahead, right, margin=0.4):
    """A floor point `ahead` m in front of and `right` m to the right of the player, kept inside the room."""
    px, pz, (fx, fz), (rx, rz) = player_frame(state)
    return (round(clamp(px + fx * ahead + rx * right, -ROOM_W + margin, ROOM_W - margin), 2),
            round(clamp(pz + fz * ahead + rz * right, margin, ROOM_D - margin), 2))


W_LEFT = ["왼쪽", "좌측", "왼편", "left"]
W_RIGHT = ["오른쪽", "우측", "오른편", "right"]
W_FRONT = ["앞", "정면", "front", "ahead"]
W_BEHIND = ["뒤", "뒷", "back", "behind"]
W_FAR = ["멀리", "안쪽", "저쪽", "far"]
W_CENTER = ["가운데", "중앙", "중간", "센터", "center", "middle"]


def find_direction(clause):
    """Player-relative direction words -> name in REL_SPOTS, "center" (room centre) or None."""
    left, right = has(clause, W_LEFT), has(clause, W_RIGHT)
    front, behind, far = has(clause, W_FRONT), has(clause, W_BEHIND), has(clause, W_FAR)
    side = "left" if left else "right" if right else ""
    if far:
        return "far_" + side if side else "far_front"
    if front and not behind:
        return "front_" + side if side else "front"
    if behind and not front:
        return "back_" + side if side else "back"
    if side:
        return side
    if has(clause, W_CENTER):
        return "center"
    return None


def find_location(clause, state):
    """(x, z) of the floor place named in the clause, relative to the player now; (None, None) if none is named."""
    d = find_direction(clause)
    if d is None:
        return None, None
    if d == "center":
        return X_CENTER, Z_MID
    return rel_spot(state, *REL_SPOTS[d])


class RuleBrain:
    """Keyword parser + remembered layout ('constraints') for re-arranging."""

    def __init__(self):
        self.place = {}       # ball id -> (x, z) the user asked for
        self.surround = {}    # ball id -> True

    def reset(self):
        self.place.clear()
        self.surround.clear()

    def ids_for(self, color, state):
        return [b["id"] for b in state.get("balls", []) if b["color"] == color]

    def handle_prompt(self, text, state):
        actions, said = [], []
        balls = balls_of(state)
        pos = {i: (b["x"], b["z"]) for i, b in balls.items()}
        taken = set(balls)
        low = text.lower()
        new_bb = []                                   # basketballs created earlier in this sentence
        hoop_count = len(state.get("hoops", []))
        last_window = False
        last_mole = False
        last_door = False
        theme_said = False                            # a background was asked for earlier in this sentence

        for clause in split_clauses(low):
            colors = find_colors(clause)
            x, z = find_location(clause, state)
            targets = []
            if has(clause, W_ALL):
                targets = list(pos)
            for _, color, _ in colors:
                targets += [i for i in self.ids_for(color, state) if i not in targets]

            window_clause = has(clause, W_WINDOW) or (last_window and (has(clause, W_OPEN) or has(clause, W_CLOSE)))
            last_window = window_clause                   # "창문 달고 열어줘": 두 번째 조각도 창문 이야기
            door_clause = not window_clause and (is_door(clause) or
                                                 (last_door and (has(clause, W_OPEN) or has(clause, W_CLOSE))))
            last_door = door_clause                       # "문 달고 열어줘"
            mole_before, last_mole = last_mole, has(clause, W_MOLE)
            if window_clause:
                # "창문 설치해줘" / "그 네모칸에 창문 달아줘" / "왼쪽 창문 열어줘" / "창문 닫아줘" / "창문 치워줘"
                side = ("left" if has(clause, ["왼쪽 창", "왼쪽 짝", "왼쪽만", "왼짝", "left"]) else
                        "right" if has(clause, ["오른쪽 창", "오른쪽 짝", "오른쪽만", "오른짝", "right"]) else "both")
                side_ko = {"left": "왼쪽 ", "right": "오른쪽 ", "both": ""}[side]
                wall = ("left" if has(clause, ["왼쪽 벽", "왼벽", "좌측 벽"]) else
                        "right" if has(clause, ["오른쪽 벽", "오른벽", "우측 벽"]) else None)
                if has(clause, W_REMOVE):
                    actions.append({"op": "remove_window", "wall": wall or ""})
                    said.append("창문을 치웠어요")
                elif has(clause, W_OPEN):
                    actions.append(dict({"op": "open_window", "side": side}, **({"wall": wall} if wall else {})))
                    said.append(f"{side_ko}창문을 열었어요")
                elif has(clause, W_CLOSE):
                    actions.append(dict({"op": "close_window", "side": side}, **({"wall": wall} if wall else {})))
                    said.append(f"{side_ko}창문을 닫았어요")
                elif find_rel(clause) and side == "both":   # "창문 내 오른쪽에 설치해줘": 나 기준 방향의 벽
                    rel = find_rel(clause)
                    actions.append({"op": "add_window", "rel": rel})
                    said.append(f"내 {REL_KO[rel]} 벽에 창문을 달았어요. 손잡이를 집어 옆으로 당기거나 '창문 열어줘' 라고 하면 열려요")
                else:
                    wall = wall or "back"
                    actions.append({"op": "add_window", "wall": wall})
                    said.append(("정면 벽 네모칸" if wall == "back" else {"left": "왼쪽 벽", "right": "오른쪽 벽"}[wall])
                                + "에 창문을 달았어요. 손잡이를 집어 옆으로 당기거나 '창문 열어줘' 라고 하면 열려요")
            elif door_clause:
                # "문 설치해줘" / "내 왼쪽에 문 달아줘" / "문 열어줘" / "문 닫아줘" / "문 치워줘"
                if has(clause, W_REMOVE):
                    actions.append({"op": "remove_door"})
                    said.append("문을 치웠어요")
                elif has(clause, W_OPEN):
                    actions.append({"op": "open_door"})
                    said.append("문을 열었어요. 걸어서 옆방으로 갈 수 있어요")
                elif has(clause, W_CLOSE):
                    actions.append({"op": "close_door"})
                    said.append("문을 닫았어요")
                elif "벽" in clause and has(clause, ["왼쪽", "좌측", "오른쪽", "우측", "뒷벽", "정면", "앞벽"]):
                    wall = ("left" if has(clause, ["왼쪽", "좌측"]) else "right" if has(clause, ["오른쪽", "우측"]) else "back")
                    actions.append({"op": "add_door", "wall": wall})
                    said.append({"left": "왼쪽", "right": "오른쪽", "back": "정면"}[wall]
                                + " 벽에 문을 달았어요. 손잡이를 집거나 '문 열어줘' 라고 하면 열려요")
                else:
                    rel = find_rel(clause) or "front"
                    actions.append({"op": "add_door", "rel": rel})
                    said.append(f"내 {REL_KO[rel]} 벽에 문을 달았어요. 손잡이를 집거나 '문 열어줘' 라고 하면 열리고, 걸어서 옆방으로 갈 수 있어요")
            elif has(clause, W_SPACE) or has(clause, W_GAME) or has(clause, W_COURT) or has(clause, W_THEME):
                # "우주 분위기로 바꿔줘" / "게임방 배경으로" / "농구장 배경 만들어줘" / "원래 배경으로": only the look changes
                theme_said = True
                theme = ("default" if has(clause, W_DEFAULT) or has(clause, W_REMOVE) else
                         "space" if has(clause, W_SPACE) else "game" if has(clause, W_GAME) else
                         "court" if has(clause, W_COURT) else None)
                if theme:
                    actions.append({"op": "set_theme", "theme": theme})
                    said.append(f"방을 {THEME_KO[theme]} 분위기로 바꿨어요" if theme != "court" else "바닥과 벽을 농구장으로 바꿨어요")
                    if theme == "court" and has(clause, W_HOOP):              # "농구장에 농구대도 세워줘"
                        hoop_count += 1
                        actions.append({"op": "add_hoop", "x": X_CENTER, "z": HOOP_Z})
                        said.append("농구대를 세웠어요")
                else:
                    said.append("배경은 기본, 우주, 게임방, 농구장 중에서 고를 수 있어요")
            elif theme_said and has(clause, W_SURFACE) and not colors and not has(clause, W_OBSTACLE_ONLY):
                continue                                  # "...농구장 배경 만들어줘. 바닥도 벽도" -> already done
            elif has(clause, W_SCORE_RESET):
                actions.append({"op": "reset_score"})
                said.append("점수를 0으로 되돌렸어요")
            elif has(clause, W_RESET):
                self.reset()
                actions.append({"op": "reset"})
                said.append("처음 상태로 되돌렸어요")
            elif mole_before and has(clause, W_START) and not has(clause, W_REMOVE):   # "두더지잡기 설치하고 시작해줘"
                actions.append({"op": "start_mole_game"})
                said.append("두더지잡기 시작! 30초 동안 망치로 두더지를 잡아보세요")
            elif has(clause, W_MOLE):
                if has(clause, W_REMOVE):
                    actions.append({"op": "remove_mole_machine"})
                    said.append("두더지잡기 기계를 치웠어요")
                elif has(clause, W_START):
                    actions.append({"op": "start_mole_game"})
                    said.append("두더지잡기 시작! 30초 동안 망치로 두더지를 잡아보세요")
                elif find_rel(clause):                   # "내 앞에 / 왼쪽에 두더지잡기 설치해줘": 나 기준 방향의 벽
                    rel = find_rel(clause)
                    actions.append({"op": "add_mole_machine", "rel": rel})
                    said.append(f"내 {REL_KO[rel]} 벽에 두더지잡기 기계를 놓았어요. '시작해줘' 라고 하면 시작해요")
                else:
                    wall = ("left" if has(clause, ["왼쪽", "좌측", "왼편", "left"]) else
                            "right" if has(clause, ["오른쪽", "우측", "오른편", "right"]) else "back")
                    wall_ko = {"left": "왼쪽", "right": "오른쪽", "back": "뒤쪽"}[wall]
                    actions.append({"op": "add_mole_machine", "wall": wall})
                    said.append(f"{wall_ko} 벽에 두더지잡기 기계를 놓았어요. '두더지잡기 시작해줘' 라고 하면 시작해요")
            elif has(clause, W_SCOREBOARD):
                wall = ("right" if has(clause, ["오른쪽", "우측", "오른편", "right"]) else
                        "back" if has(clause, ["뒤", "뒷벽", "정면", "앞벽", "back", "front"]) else "left")
                wall_ko = {"left": "왼쪽", "right": "오른쪽", "back": "뒤쪽"}[wall]
                if has(clause, W_REMOVE):
                    sides = [w for w in ("left", "right", "back") if w == wall] if has(clause, ["왼", "오른", "우측", "좌측", "뒤", "정면"]) else []
                    actions.append({"op": "remove_scoreboard", "wall": sides[0] if sides else ""})
                    said.append("점수판을 치웠어요")
                elif find_rel(clause):                   # "점수판 내 왼쪽에": 나 기준 방향의 벽
                    rel = find_rel(clause)
                    actions.append({"op": "add_scoreboard", "rel": rel})
                    said.append(f"내 {REL_KO[rel]} 벽에 점수판을 달았어요")
                else:
                    actions.append({"op": "add_scoreboard", "wall": wall})
                    said.append(f"{wall_ko} 벽에 점수판을 달았어요")
            elif has(clause, W_HOOP) and not has(clause, W_SHOOT):
                if has(clause, W_REMOVE):
                    hoop_count = 0
                    actions.append({"op": "remove_hoop"})
                    said.append("농구대를 치웠어요")
                elif find_rel(clause) and not has(clause, ["가운데", "중앙", "한가운데"]):   # "내 왼쪽에 농구대": 나 기준 방향
                    rel = find_rel(clause)
                    hoop_count += 1
                    actions.append({"op": "add_hoop", "rel": rel})
                    said.append(f"내 {REL_KO[rel]} 벽 앞에 농구대를 세웠어요")
                elif "벽" in clause and has(clause, ["왼쪽", "좌측", "오른쪽", "우측", "뒷벽", "뒤쪽 벽", "정면"]):
                    wall = ("left" if has(clause, ["왼쪽", "좌측"]) else "right" if has(clause, ["오른쪽", "우측"]) else "back")
                    hoop_count += 1
                    actions.append({"op": "add_hoop", "wall": wall})
                    said.append({"left": "왼쪽", "right": "오른쪽", "back": "정면"}[wall] + " 벽 앞에 농구대를 세웠어요")
                else:                                          # 자리를 말 안 함: 정면 벽 가운데 / "가운데": 방 가운데
                    hz = 5.0 if has(clause, ["가운데", "중앙", "한가운데"]) else HOOP_Z
                    hoop_count += 1
                    actions.append({"op": "add_hoop", "x": X_CENTER, "z": hz})
                    said.append("농구대를 세웠어요")
            elif has(clause, W_BASKETBALL) or (has(clause, W_SHOOT) and not colors):
                bbs = [b["id"] for b in state.get("balls", []) if b.get("kind") == "basketball" and b["id"] in pos]
                bbs += [i for i in new_bb if i not in bbs]
                if has(clause, W_REMOVE):
                    for i in bbs:
                        actions.append({"op": "remove", "id": i})
                        pos.pop(i, None)
                    said.append("농구공을 치웠어요")
                elif has(clause, W_SHOOT) and hoop_count == 0:
                    said.append("농구대가 없어요. 먼저 '농구대 만들어줘' 라고 해주세요")
                elif has(clause, W_SHOOT):
                    if not bbs:
                        new_id = next_id("basketball", taken)
                        taken.add(new_id)
                        new_bb.append(new_id)
                        actions.append({"op": "create_ball", "kind": "basketball", "id": new_id, "x": 0, "z": Z_FRONT})
                        bbs = [new_id]
                    for i in bbs:
                        actions.append({"op": "shoot", "id": i})
                    said.append("농구대로 슛!")
                else:
                    new_id = next_id("basketball", taken)
                    taken.add(new_id)
                    new_bb.append(new_id)
                    pos[new_id] = (X_CENTER if x is None else x, Z_FRONT if z is None else z)
                    actions.append({"op": "create_ball", "kind": "basketball", "id": new_id,
                                    "x": pos[new_id][0], "z": pos[new_id][1]})
                    said.append("농구공을 만들었어요")
            elif has(clause, W_SHOOT) and targets and hoop_count == 0:
                said.append("농구대가 없어요. 먼저 '농구대 만들어줘' 라고 해주세요")
            elif has(clause, W_SHOOT) and targets:
                for i in targets:
                    actions.append({"op": "shoot", "id": i})
                said.append(f"{self.name(targets, balls)}을 농구대로 던졌어요")
            elif has(clause, W_BIN):
                if has(clause, W_PUT) and targets:
                    for i in targets:
                        actions.append({"op": "put_in", "id": i})
                    said.append(f"{self.name(targets, balls)}을 상자에 넣었어요")
                elif has(clause, W_REMOVE):
                    actions.append({"op": "clear_boxes", "tag": "container"})
                    said.append("상자를 치웠어요")
                else:
                    actions.append({"op": "add_container", "x": X_CENTER if x is None else x,
                                    "z": 3.0 if z is None else z})
                    said.append("공을 넣을 수 있는 상자를 놓았어요")
            elif has(clause, W_OBSTACLE):
                if has(clause, W_REMOVE):
                    if targets:
                        for i in targets:
                            self.surround.pop(i, None)
                            actions.append({"op": "clear_boxes", "tag": "around:" + i})
                    else:
                        self.surround.clear()
                        actions.append({"op": "clear_boxes", "tag": ""})
                    said.append("장애물을 치웠어요")
                elif targets:
                    for i in targets:
                        self.surround[i] = True
                        actions.append({"op": "surround", "id": i})
                    said.append(f"{self.name(targets, balls)} 주변에 장애물을 둘렀어요")
                else:
                    cx = X_CENTER if x is None else x
                    cz = Z_MID if z is None else z
                    actions.append({"op": "add_box", "x": cx, "z": cz, "tag": "box"})
                    said.append("장애물을 하나 놓았어요")
            elif has(clause, W_REMOVE) and targets:
                for i in targets:
                    self.place.pop(i, None)
                    self.surround.pop(i, None)
                    actions.append({"op": "clear_boxes", "tag": "around:" + i})
                    actions.append({"op": "remove", "id": i})
                    pos.pop(i, None)
                said.append(f"{self.name(targets, balls)}을 없앴어요")
            elif has(clause, W_CREATE) and colors:
                for _, color, _ in colors:
                    new_id = next_id(color, taken)
                    taken.add(new_id)
                    cx = X_CENTER if x is None else x
                    cz = Z_MID if z is None else z
                    self.place[new_id] = (cx, cz)
                    pos[new_id] = (cx, cz)
                    actions.append({"op": "create_ball", "id": new_id, "color": color, "x": cx, "z": cz})
                said.append("새 공을 만들었어요")
            elif "중력" in clause or "gravity" in clause:
                if has(clause, ["없", "무중력", "0", "zero"]):
                    g = 0.0
                elif has(clause, ["약", "낮", "줄", "가볍", "low", "weak"]):
                    g = 2.5
                elif has(clause, ["강", "세", "높", "올", "무겁", "high", "strong"]):
                    g = 20.0
                else:
                    g = 9.8
                actions.append({"op": "set_gravity", "value": g})
                said.append(f"중력을 {g}로 바꿨어요")
            elif has(clause, W_RESTORE) and not targets:
                actions += self.restore_all(pos)
                said.append("기억해 둔 배치로 다시 정리했어요")
            elif targets and len(colors) >= 2 and has(clause, W_NEAR):
                # "초록 구체 옆에 빨간 구체를 놓아줘": the color right before 옆/근처 is the reference
                ref_color = None
                for idx, color, wlen in colors:
                    tail = clause[idx + wlen: idx + wlen + 9]
                    if has(tail, W_NEAR):
                        ref_color = color
                ref_ids = self.ids_for(ref_color, state) if ref_color else []
                if ref_ids and ref_ids[0] in pos:
                    rx, rz = pos[ref_ids[0]]
                    movers = [i for i in targets if i not in ref_ids]
                    for k, i in enumerate(movers):
                        tx, tz = rx + 0.6 * (k + 1), rz
                        self.place[i] = (tx, tz)
                        pos[i] = (tx, tz)
                        actions.append({"op": "move", "id": i, "x": tx, "z": tz})
                    said.append(f"{self.name(movers, balls)}을 {KO_COLOR.get(ref_color, ref_color)} 공 옆으로 옮겼어요")
            elif targets and (x is not None or z is not None):
                for k, i in enumerate(targets):
                    cur = pos.get(i, (0, Z_MID))
                    tx = cur[0] if x is None else x
                    tz = (Z_MID if x is not None else cur[1]) if z is None else z
                    tz += 0.55 * k                       # several balls of one color: line them up
                    self.place[i] = (tx, tz)
                    pos[i] = (tx, tz)
                    actions.append({"op": "move", "id": i, "x": tx, "z": tz})
                said.append(f"{self.name(targets, balls)}을 옮겼어요")
            else:
                said.append(f"'{clause}' 는 이해하지 못했어요")

        # obstacles follow their ball if it was moved in this plan
        for i in list(self.surround):
            if i in pos and any(a.get("op") == "move" and a.get("id") == i for a in actions) \
                    and not any(a.get("op") == "surround" and a.get("id") == i for a in actions):
                actions.append({"op": "surround", "id": i})
        return actions, ". ".join(said) + "."

    def handle_moved(self, ball_id, state):
        """The user moved a ball by hand: put the remembered layout back together."""
        balls = balls_of(state)
        if ball_id not in balls:
            return [], ""
        actions, said = [], []
        name = self.name([ball_id], balls)
        if ball_id in self.place:
            x, z = self.place[ball_id]
            actions.append({"op": "move", "id": ball_id, "x": x, "z": z})
            said.append(f"{name}이 옮겨져서 지정한 자리로 되돌렸어요")
            if ball_id in self.surround:
                actions.append({"op": "surround", "id": ball_id})
        elif ball_id in self.surround:
            actions.append({"op": "surround", "id": ball_id})
            said.append(f"{name}이 옮겨져서 새 위치 주변에 장애물을 다시 둘렀어요")
        return actions, ". ".join(said) + ("." if said else "")

    def restore_all(self, pos):
        actions = []
        for i, (x, z) in self.place.items():
            if i in pos:
                actions.append({"op": "move", "id": i, "x": x, "z": z})
        for i in self.surround:
            if i in pos:
                actions.append({"op": "surround", "id": i})
        return actions

    def learn(self, actions):
        """Remember the layout an LLM plan produced, so the offline fallback can restore it."""
        for a in actions:
            if a.get("op") == "move":
                self.place[a["id"]] = (a["x"], a["z"])
            elif a.get("op") == "surround":
                self.surround[a["id"]] = True
            elif a.get("op") == "remove":
                self.place.pop(a["id"], None)
                self.surround.pop(a["id"], None)
            elif a.get("op") == "reset":
                self.reset()

    @staticmethod
    def name(ids, balls):
        colors = []
        for i in ids:
            c = KO_COLOR.get(balls.get(i, {}).get("color", ""), i)
            if c not in colors:
                colors.append(c)
        return ", ".join(colors) + " 공" if colors else "공"


# ----------------------------------------------------------------------------- LLM brain

SYSTEM_PROMPT = f"""You control a small 3D room rendered in Processing. The user also reaches into the room
with their real hand (webcam tracking) and can grab, carry and throw the balls.

Room coordinates (metres): x from -{ROOM_W} to {ROOM_W}; z from 0 (the near wall, behind the start position) to
{ROOM_D} (the far wall). The floor is y = 0. The player starts at x=0, z=0.8 looking toward +z, but walks and turns:
"player" in the state is where they stand now ("facing" in degrees: 0 = toward +z, 90 = toward +x).

Places the user names for BALLS are RELATIVE TO THE PLAYER NOW: 앞 = in front of them, 뒤 = behind them, 왼쪽 / 오른쪽 =
on their left / right, 앞 왼쪽 = ahead and to the left, 멀리 / 저쪽 = far ahead. The state lists these floor points
under "spots" (already inside the room): use them as x, z. 가운데 / 중앙 means the centre of the room (x=0, z={Z_MID}).
Things that stand against a wall (hoop, scoreboard, mole machine, window, door) use "rel" instead (see below).

You change the room only by calling the apply_actions tool once. Available ops:
  move        {{id, x, z}}                 glide an existing ball to a spot on the floor
  create_ball {{color, x, z, r?, kind?}}   color is one of {BALL_COLORS}. kind "basketball" makes an orange
                                           basketball (r 0.18, the only ball that fits through the hoop).
  remove      {{id}}
  surround    {{id, radius?, count?}}      ring of obstacle boxes around a ball (replaces that ball's old ring)
  add_box     {{x, z, w?, h?, d?, tag?}}   one SOLID obstacle box (nothing fits inside it)
  add_container {{x, z, w?, d?, h?, tag?}} an open-top box that balls can be put into (0.5 high, tag "container").
                                           Leave w/d out: it is sized for the balls put into it in the same plan
                                           (1.2 holds 4 balls, 1.75 holds 9). Use this for any box/basket that holds balls.
  put_in      {{id, tag?}}                 lift a ball over the wall and drop it into a container (the one with that tag,
                                           default the newest; one is created if the room has none). One put_in per ball.
                                           Free spots are chosen for you and the balls go in one after another.
  clear_boxes {{tag?}}                     remove boxes; tag "around:<ball id>" for one ring, empty for all
  add_hoop    {{x?, z?}}                   a basketball hoop (rim 2.3 m high, faces the player). Default x=0, z={HOOP_Z}
                                           (centre of the far side: "가운데 뒤쪽"). Keep z >= 3.
                                           (x, z) is the pole; the rim sticks out about 0.5 m toward the player.
              or  {{rel}}  / {{wall, pos?}}  stand with its back to a wall, facing into the room (rel = relative to the
                                           player, see below; wall = that wall). Use rel for "내 앞에/왼쪽에 농구대".
  remove_hoop {{}}                         remove all hoops
  shoot       {{id}}                       throw that ball at the nearest hoop. Needs a hoop: if the room has none and the
                                           user did not ask for one, do not shoot; say a hoop is needed. Shots go one by one.
  add_scoreboard {{wall, pos?}}            score display on a wall: wall "left" (x=-{ROOM_W}), "right" (x={ROOM_W}) or "back"
                                           (far wall, z={ROOM_D}). pos = centre along the wall (z for left/right, x for back);
                                           leave it out to place it next to the hoop. One per wall (a new one replaces it).
  remove_scoreboard {{wall?}}              remove the scoreboard on that wall, or all of them
  reset_score {{}}                         set goals / shots / streak back to 0
  add_mole_machine {{wall?, pos?}}         a whack-a-mole arcade machine (waist-high, 9 holes, light-up sign) standing
                                           against a wall: wall "back" (default, left of the hoop), "left" or "right".
                                           pos = centre along the wall (x for back, z for left/right); leave it out
                                           for the default spot. One per room; a new one replaces it.
                                           When the user just says "두더지잡기" (whack-a-mole), put the machine down.
  start_mole_game {{}}                     start a 30-second whack-a-mole game: moles pop up and the user hits them with
                                           the hammer. If there is no machine it is put down first. "시작" = start.
  remove_mole_machine {{}}                 remove the whack-a-mole machine
  set_color   {{id, color}}
  set_gravity {{value}}                    9.8 is normal
  (Placing relative to the player) add_hoop, add_mole_machine, add_scoreboard, add_window and add_door also take rel instead of wall/pos:
                                           rel "front" | "left" | "right" | "behind" = in that direction from where the player
                                           stands and looks RIGHT NOW. The sketch draws a line from the player that way and
                                           puts the object on the wall it hits, at the spot it hits (moved aside if taken).
                                           Use rel when the user says 내 앞에 / 앞쪽에 / 왼쪽에 / 오른쪽에 / 뒤에 WITHOUT naming a
                                           wall (no "벽"). Use wall when they name one ("왼쪽 벽에", "뒷벽에"). Never guess
                                           a wall for a relative request: you do not know which way the player faces.
                                           wall may also be "near" = the wall behind the start spot (z=0).
  add_window  {{wall?, pos?}}               a double casement window (2 m wide, 1.2 m high, 1.2-2.4 m above the floor) on a
                                           wall: "back" (default) puts it in the square ("네모칸", the poster frame) at the
                                           centre of the far wall; "left" / "right" side walls also work. One per wall.
                                           pos = centre along the wall (x for back, z for left/right); leave it out.
  open_window {{side?, wall?}}             open the window panes inward: side "left", "right" or "both" (default).
                                           wall leaves out = every window. If there is no window, one is put up first.
                                           The user can also grab a handle with their hand and pull it sideways.
  close_window {{side?, wall?}}            close the panes
  remove_window {{wall?}}                  take the window down (wall left out = all)
  add_door    {{rel?}} / {{wall, pos?}}       a door in a wall (only one; adding again moves it). Behind it is a small
                                           side room (6 m along the wall, 5 m deep). When the door is open the user
                                           can WALK through into that room. No rel/wall = "front" (in front of me).
  open_door   {{}} / close_door {{}}           open or close the door (adds one in front of the player if none)
  remove_door {{}}                         take the door away (a player in the side room is brought back)
  set_theme   {{theme}}                    change only the LOOK of the room (background, floor grid, wall lines,
                                           decorations); objects, positions and games stay as they are.
                                           theme is one of {list(THEMES)}: "space" = 우주 (stars, planets),
                                           "game" = 게임방 / 오락실 / PC방 (neon lights), "court" = 농구장 / 체육관
                                           (wooden floor with court lines, gym walls, ceiling lights; it adds no hoop),
                                           "default" = 기본 / 원래. Words like 배경, 바닥, 벽, 천장 next to a theme
                                           are about set_theme, not obstacles.
                                           Use it for "~배경으로 바꿔줘", "~분위기로 바꿔줘", "~테마", "~느낌으로".
                                           If the user asks for a theme that is not in the list (e.g. 바다), do not
                                           change anything and say which themes exist.
  reset       {{}}                         back to the start (theme goes back to "default" too)

Rules:
- Use ball ids exactly as they appear in the state.
- Keep balls at least 0.5 apart and inside the room.
- Actions run in order; a surround placed after a move wraps the ball at its new spot.
- In the state, a box with "open": true is a container. To take a ball out of a container, just move it elsewhere.
- Never use move to put a ball into a container; use put_in so it lands in a free spot.
- Balls with "kind": "basketball" are for the hoop. "hoops", "scoreboards" and "score" in the state show what exists.
- Only create what the user asks for (a hoop, a scoreboard, balls); do not add extra objects on your own.
- "say" is one short Korean sentence telling the user what you did.

When you are told the user moved something by hand, look at the new state and the earlier instructions,
then re-arrange so those instructions hold again (for example: put a ball back where it was asked to be,
or rebuild the obstacle ring around a ball at its new position). If the earlier instructions say nothing
about that ball, change nothing and say so."""

TOOL = {
    "name": "apply_actions",
    "description": "Apply a list of changes to the 3D room, in order.",
    "input_schema": {
        "type": "object",
        "properties": {
            "say": {"type": "string", "description": "One short Korean sentence for the user."},
            "actions": {
                "type": "array",
                "items": {
                    "type": "object",
                    "properties": {
                        "op": {"type": "string", "enum": ["move", "create_ball", "remove", "surround", "add_box",
                                                          "add_container", "put_in", "add_hoop", "remove_hoop",
                                                          "shoot", "add_scoreboard", "remove_scoreboard",
                                                          "reset_score", "add_mole_machine", "start_mole_game",
                                                          "remove_mole_machine", "clear_boxes", "set_color",
                                                          "set_gravity", "set_theme", "add_window", "open_window",
                                                          "close_window", "remove_window", "add_door", "open_door",
                                                          "close_door", "remove_door", "reset"]},
                        "side": {"type": "string", "enum": ["left", "right", "both"]},
                        "theme": {"type": "string", "enum": list(THEMES)},
                        "id": {"type": "string"}, "color": {"type": "string"},
                        "x": {"type": "number"}, "z": {"type": "number"}, "r": {"type": "number"},
                        "w": {"type": "number"}, "h": {"type": "number"}, "d": {"type": "number"},
                        "radius": {"type": "number"}, "count": {"type": "integer"},
                        "value": {"type": "number"}, "tag": {"type": "string"}, "kind": {"type": "string"},
                        "wall": {"type": "string", "enum": list(WALLS)}, "pos": {"type": "number"},
                        "rel": {"type": "string", "enum": list(RELS)},
                    },
                    "required": ["op"],
                },
            },
        },
        "required": ["say", "actions"],
    },
}


def compact_state(state):
    return {
        "balls": [dict({"id": b["id"], "color": b["color"], "x": round(b["x"], 2), "z": round(b["z"], 2)},
                       **({"kind": "basketball"} if b.get("kind") == "basketball" else {}))
                  for b in state.get("balls", [])],
        "hoops": [{"x": round(h["x"], 2), "z": round(h["z"], 2)} for h in state.get("hoops", [])],
        "scoreboards": [{"wall": s.get("wall"), "pos": round(s.get("pos", 0), 2)} for s in state.get("scoreboards", [])],
        "score": state.get("score", {}),
        **({"mole_machine": state["mole_machine"]} if state.get("mole_machine") else {}),
        "boxes": [dict({"x": round(b["x"], 2), "z": round(b["z"], 2), "tag": b.get("tag", "")},
                       **({"open": True, "w": round(b.get("w", 1.2), 2), "d": round(b.get("d", 1.2), 2)}
                          if b.get("open") else {}))
                  for b in state.get("boxes", [])],
        "gravity": state.get("gravity", 9.8),
        "theme": state.get("theme", "default"),
        **({"windows": state["windows"]} if state.get("windows") else {}),
        **({"door": state["door"]} if state.get("door") else {}),
        **player_view(state),
    }


def player_view(state):
    """Where the player is now, plus the player-relative floor points for balls (see SYSTEM_PROMPT)."""
    px, pz, (fx, fz), _ = player_frame(state)
    return {
        "player": {"x": round(px, 2), "z": round(pz, 2), "facing": round(math.degrees(math.atan2(fx, fz))) % 360},
        "spots": {k: list(rel_spot(state, a, r)) for k, (a, r) in REL_SPOTS.items()},
    }


class LlmBrain:
    name = "Anthropic"
    model = MODEL

    def __init__(self, key):
        self.key = key
        self.instructions = []          # what the user has asked for so far (standing goals)

    def call(self, user_text):
        body = json.dumps({
            "model": MODEL,
            "max_tokens": 1500,
            "system": SYSTEM_PROMPT,
            "tools": [TOOL],
            "tool_choice": {"type": "tool", "name": "apply_actions"},
            "messages": [{"role": "user", "content": user_text}],
        }).encode("utf-8")
        req = urllib.request.Request(API_URL, data=body, method="POST", headers={
            "content-type": "application/json",
            "x-api-key": self.key,
            "anthropic-version": "2023-06-01",
        })
        with urllib.request.urlopen(req, timeout=30) as resp:
            data = json.loads(resp.read().decode("utf-8"))
        for block in data.get("content", []):
            if block.get("type") == "tool_use" and block.get("name") == "apply_actions":
                inp = block.get("input", {})
                return inp.get("actions", []), str(inp.get("say", ""))
        raise ValueError("model returned no apply_actions call")

    def history(self):
        if not self.instructions:
            return "Earlier instructions: (none)"
        return "Earlier instructions, oldest first:\n" + "\n".join(f"- {t}" for t in self.instructions[-8:])

    def handle_prompt(self, text, state):
        msg = (f"{self.history()}\n\nCurrent state:\n{json.dumps(compact_state(state), ensure_ascii=False)}\n\n"
               f"New instruction from the user:\n{text}")
        result = self.call(msg)
        self.instructions.append(text)
        return result

    def handle_moved(self, ball_id, frm, to, state):
        if not self.instructions:
            return [], ""
        msg = (f"{self.history()}\n\nCurrent state:\n{json.dumps(compact_state(state), ensure_ascii=False)}\n\n"
               f"The user just moved ball '{ball_id}' by hand from x={frm[0]:.2f}, z={frm[1]:.2f} "
               f"to x={to[0]:.2f}, z={to[1]:.2f}. Re-arrange if the earlier instructions require it.")
        return self.call(msg)


JSON_FORMAT = """

You have no tools here. Reply with ONE JSON object and nothing else, in this shape:
{"say": "<one short Korean sentence>", "actions": [{"op": "move", "id": "red", "x": -2.5, "z": 4.0}, ...]}
Each action is an object with "op" plus the fields listed above for that op. "apply_actions" above means this JSON."""


def parse_plan(text):
    """Pull the {"say":..., "actions":[...]} object out of a model's text answer."""
    text = text.strip()
    start, end = text.find("{"), text.rfind("}")
    if start < 0 or end <= start:
        raise ValueError("answer had no JSON object: " + text[:80])
    out = json.loads(text[start:end + 1])
    if not isinstance(out, dict) or not isinstance(out.get("actions", []), list):
        raise ValueError("answer was not the expected JSON object")
    return out.get("actions", []), str(out.get("say", ""))


def find_claude_cli():
    """Path of the Claude Code CLI, or None. HANDVR_CLAUDE_CLI overrides the search."""
    override = os.environ.get("HANDVR_CLAUDE_CLI", "").strip()
    if override:
        return override if Path(override).is_file() else shutil.which(override)
    found = shutil.which("claude")
    if found:
        return found
    home = Path.home()
    for cand in (home / ".local" / "bin" / "claude.exe",                 # native installer (Windows)
                 home / "AppData" / "Roaming" / "npm" / "claude.cmd",    # npm install -g
                 home / ".local" / "bin" / "claude",
                 home / ".claude" / "local" / "claude"):
        if cand.is_file():
            return str(cand)
    return None


class ClaudeCodeBrain(LlmBrain):
    """Same prompts, answered by the Claude Code CLI in print mode ("claude -p").

    No API key: the CLI uses the account it is logged in with. Each call starts the CLI once,
    with tools off and one turn, in an empty folder so no project files or CLAUDE.md are loaded.
    """
    name = "Claude Code"
    model = CLAUDE_CODE_MODEL

    def __init__(self, cli):
        super().__init__(key="")
        self.cli = cli
        self.workdir = Path(tempfile.gettempdir()) / "handvr_claude"
        self.workdir.mkdir(exist_ok=True)
        self.prompt_file = self.workdir / "system_prompt.txt"            # a file: no quoting trouble on Windows
        self.prompt_file.write_text(SYSTEM_PROMPT + JSON_FORMAT, encoding="utf-8")
        self.lean = True                # False after the lean flags were rejected by an older CLI

    def run(self, args, stdin_text):
        env = dict(os.environ)
        env.pop("ANTHROPIC_API_KEY", None)                               # use the login, not a stray key
        flags = {"creationflags": subprocess.CREATE_NO_WINDOW} if os.name == "nt" else {}
        proc = subprocess.run([self.cli, "-p", "--output-format", "json", "--model", self.model] + args,
                              input=stdin_text.encode("utf-8"), capture_output=True,
                              timeout=CLAUDE_CODE_TIMEOUT, cwd=str(self.workdir), env=env, **flags)
        out = proc.stdout.decode("utf-8", "replace").strip()
        err = proc.stderr.decode("utf-8", "replace").strip()
        try:
            data = json.loads(out[out.find("{"):]) if "{" in out else None
        except ValueError:
            data = None
        if not isinstance(data, dict):
            raise RuntimeError(f"claude exit {proc.returncode}: {(err or out)[:200]}")
        if data.get("is_error"):
            raise RuntimeError("claude: " + str(data.get("result", err))[:200])
        return str(data.get("result", ""))

    def call(self, user_text):
        if self.lean:
            try:
                answer = self.run(["--system-prompt-file", str(self.prompt_file), "--tools", "",
                                   "--max-turns", "1", "--no-session-persistence"], user_text)
                return parse_plan(answer)
            except subprocess.TimeoutExpired:
                raise
            except RuntimeError as exc:
                if "unknown option" not in str(exc).lower():
                    raise
                print("[agent] this claude CLI does not know the fast flags; using plain -p", flush=True)
                self.lean = False
        answer = self.run([], SYSTEM_PROMPT + JSON_FORMAT + "\n\n---\n\n" + user_text)
        return parse_plan(answer)


class GeminiBrain(LlmBrain):
    """Same prompts, sent to the Gemini API in JSON mode (no SDK needed)."""
    name = "Gemini"
    model = GEMINI_MODEL

    def request(self, model, user_text):
        config = {"responseMimeType": "application/json", "temperature": 0.2}
        if model.startswith("gemini-2.5-flash"):
            config["thinkingConfig"] = {"thinkingBudget": 0}      # answer fast; this task is simple
        body = json.dumps({
            "systemInstruction": {"parts": [{"text": SYSTEM_PROMPT + JSON_FORMAT}]},
            "contents": [{"role": "user", "parts": [{"text": user_text}]}],
            "generationConfig": config,
        }).encode("utf-8")
        req = urllib.request.Request(GEMINI_URL.format(model=model), data=body, method="POST", headers={
            "content-type": "application/json",
            "x-goog-api-key": self.key,
        })
        with urllib.request.urlopen(req, timeout=30) as resp:
            return json.loads(resp.read().decode("utf-8"))

    def call(self, user_text):
        """Try the current model; move on when it is retired (404) or busy (429/500/503)."""
        models = [self.model] + [m for m in GEMINI_FALLBACKS if m != self.model]
        data, last = None, None
        for model in models:
            for attempt in range(2):                             # a busy model gets one quick retry
                try:
                    data = self.request(model, user_text)
                    break
                except urllib.error.HTTPError as exc:
                    last = exc
                    if exc.code in (429, 500, 503) and attempt == 0:
                        time.sleep(1.5)
                        continue
                    if exc.code in (404, 429, 500, 503):
                        print(f"[agent] {model} unavailable (HTTP {exc.code}), trying the next model", flush=True)
                        break
                    raise
            if data is not None:
                if model != self.model and last is not None and last.code == 404:
                    self.model = model                           # retired model: stop asking for it
                break
        if data is None:
            raise last
        candidates = data.get("candidates") or []
        if not candidates:
            raise ValueError("Gemini returned no answer: " + json.dumps(data.get("promptFeedback", {}))[:150])
        text = "".join(p.get("text", "") for p in candidates[0].get("content", {}).get("parts", []))
        return parse_plan(text)                                    # tolerates a fenced answer


# ----------------------------------------------------------------------------- server

def read_key(env_name, path):
    key = os.environ.get(env_name, "").strip()
    if not key and path.is_file():
        key = path.read_text(encoding="utf-8-sig").strip()
    return key


def make_llm():
    """Pick the brain. HANDVR_BRAIN (claude-code | anthropic | gemini | rules) forces one.

    Default order: Claude Code CLI if it is installed, then an Anthropic key (api_key.txt starting
    with "sk-ant-"), then a Gemini key (gemini_key.txt, or any other key in api_key.txt).
    """
    want = os.environ.get("HANDVR_BRAIN", "").strip().lower()
    if want == "rules":
        return None
    file_key = read_key("ANTHROPIC_API_KEY", KEY_FILE)
    anthropic_key = file_key if file_key.startswith("sk-ant-") else ""
    gemini_key = read_key("GEMINI_API_KEY", GEMINI_KEY_FILE) or (file_key if not anthropic_key else "")
    if want in ("", "claude-code", "claude"):
        cli = find_claude_cli()
        if cli:
            return ClaudeCodeBrain(cli)
        print("[agent] Claude Code CLI ('claude') was not found on PATH. Install it and run 'claude' once "
              "to log in, or set HANDVR_CLAUDE_CLI to its full path.", flush=True)
        if want:
            return None
    if anthropic_key and want in ("", "anthropic"):
        return LlmBrain(anthropic_key)
    if gemini_key and want in ("", "gemini"):
        return GeminiBrain(gemini_key)
    return None


class Agent:
    def __init__(self):
        self.rules = RuleBrain()
        self.llm = make_llm()
        self.state = {"balls": [], "boxes": []}
        self.sock = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
        self.sock.bind(LISTEN)
        self.lock = threading.Lock()

    @property
    def mode(self):
        return "llm" if self.llm else "rules"

    def send(self, obj):
        self.sock.sendto(json.dumps(obj, ensure_ascii=False).encode("utf-8"), SKETCH)

    def plan_prompt(self, text, state):
        if self.llm:
            try:
                self.send({"type": "status", "text": "생각 중..."})
                actions, say = self.llm.handle_prompt(text, state)
                actions = expand_high(actions)
                self.rules.learn([a for a in actions if a.get("op") in ("move", "surround", "remove", "reset")
                                  and (a.get("op") == "reset" or "id" in a)
                                  and (a.get("op") != "move" or ("x" in a and "z" in a))])
                return actions, say
            except Exception as exc:                      # network, key, model name, bad output...
                why = describe(exc)
                print(f"[agent] LLM call failed ({why}); nothing changed.", flush=True)
                # Do not guess with the keyword parser here: a free-form sentence it half-understands
                # would change the room in ways the user did not ask for.
                return [], f"AI가 지금 응답하지 못해서 아무것도 바꾸지 않았어요. 잠시 후 다시 보내주세요. ({why[:90]})"
        return self.rules.handle_prompt(text, state)

    def plan_moved(self, ball_id, frm, to, state):
        if self.llm:
            try:
                actions, say = self.llm.handle_moved(ball_id, frm, to, state)
                return expand_high(actions), say
            except Exception as exc:
                print(f"[agent] LLM call failed ({describe(exc)}); using the offline rules.", flush=True)
        return self.rules.handle_moved(ball_id, state)

    def on_prompt(self, text, state):
        with self.lock:
            print(f"[user] {text}", flush=True)
            actions, say = self.plan_prompt(text, state)
            actions = expand(actions, state)
            print(f"[agent] {say}  ({len(actions)} actions)", flush=True)
            self.send({"type": "actions", "say": say, "actions": actions})

    def on_moved(self, ball_id, frm, to, state):
        with self.lock:
            actions, say = self.plan_moved(ball_id, frm, to, state)
            actions = expand(actions, state)
            if actions or say:
                print(f"[agent] (손으로 옮김: {ball_id}) {say}  ({len(actions)} actions)", flush=True)
                self.send({"type": "actions", "say": say, "actions": actions})

    def serve(self):
        brain = f"{self.llm.name} {self.llm.model}" if self.llm else "offline rules"
        print(f"HandVR agent ready on UDP {LISTEN[1]}  (mode: {self.mode}, brain: {brain})", flush=True)
        if not self.llm:
            print("No LLM available -> offline keyword parser. For an LLM, install the Claude Code CLI and log in, "
                  f"or put an Anthropic key in {KEY_FILE.name} / a Gemini key in {GEMINI_KEY_FILE.name}, "
                  "then restart.", flush=True)
        print("You can also type a command here and press Enter.", flush=True)
        threading.Thread(target=self.console, daemon=True).start()
        while True:
            data, _ = self.sock.recvfrom(65535)
            try:
                msg = json.loads(data.decode("utf-8"))
            except (ValueError, UnicodeDecodeError):
                continue
            if isinstance(msg.get("state"), dict):
                self.state = msg["state"]
            kind = msg.get("type")
            if kind == "state":
                self.send({"type": "pong", "mode": self.mode})
            elif kind == "prompt" and str(msg.get("text", "")).strip():
                threading.Thread(target=self.on_prompt, args=(str(msg["text"]).strip(), self.state), daemon=True).start()
            elif kind == "moved":
                threading.Thread(target=self.on_moved, daemon=True,
                                 args=(msg.get("id"), msg.get("from", [0, 0]), msg.get("to", [0, 0]), self.state)).start()

    def console(self):
        while True:
            try:
                line = input().strip()
            except (EOFError, OSError):
                return
            if line:
                self.on_prompt(line, self.state)


def expand_high(actions):
    """LLM output sanity filter: keep dict actions with a known op."""
    return [a for a in actions if isinstance(a, dict) and isinstance(a.get("op"), str)]


def describe(exc):
    """Short reason for a failed API call. Also saved to agent_error.log (never contains the key)."""
    if isinstance(exc, subprocess.TimeoutExpired):
        text = f"claude CLI gave no answer within {CLAUDE_CODE_TIMEOUT}s"
    elif isinstance(exc, urllib.error.HTTPError):
        try:
            raw = exc.read().decode("utf-8", "replace")
        except Exception:
            raw = ""
        try:
            detail = json.loads(raw).get("error", {}).get("message", "")[:200] or raw[:200]
        except Exception:
            detail = raw[:200]
        text = f"HTTP {exc.code} {detail}".strip()
    else:
        text = f"{type(exc).__name__}: {exc}"
    try:
        (Path(__file__).parent / "agent_error.log").write_text(text + "\n", encoding="utf-8")
    except OSError:
        pass
    return text


if __name__ == "__main__":
    if hasattr(sys.stdout, "reconfigure"):
        sys.stdout.reconfigure(errors="replace")
    try:
        Agent().serve()
    except OSError as exc:
        print(f"Could not start (is another agent already running?): {exc}")
        sys.exit(1)
    except KeyboardInterrupt:
        pass
