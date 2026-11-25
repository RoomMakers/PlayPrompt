#!/bin/zsh
# 맥용: 손 트래커 켜기 (더블클릭). 윈도우의 START_HAND.cmd 와 같은 역할
# 기말고사/hand_space 에 만들어 둔 파이썬 가상환경(mediapipe + opencv)을 재사용한다
cd "$(dirname "$0")"
PY=""
for cand in "$HOME/Desktop/인터렉티브미디어/기말고사/hand_space/.venv/bin/python" \
            "../../기말고사/hand_space/.venv/bin/python"; do
  if [ -x "$cand" ]; then PY="$cand"; break; fi
done
if [ -z "$PY" ]; then
  echo "파이썬 가상환경(기말고사/hand_space/.venv)을 찾지 못했습니다. Enter = 닫기"
  read
  exit 1
fi
echo "손 트래커 시작 (미리보기 창에서 Q = 종료)"
"$PY" hand_server.py
echo "손 트래커가 꺼졌습니다. Enter = 닫기"
read
