#!/bin/zsh
# 맥용: AI 에이전트 켜기 (더블클릭). 윈도우의 START_AGENT.cmd 와 같은 역할
# 두뇌: 기본은 오프라인 규칙(rules). 이 맥의 Claude Code 계정은 조직에서 막혀 있어서 claude-code 가 실패함
#       Claude Code 를 쓸 수 있게 되면 아래 BRAIN 을 claude-code 로 바꾸면 됨
BRAIN=rules
cd "$(dirname "$0")"
PY="$(command -v python3)"
[ -z "$PY" ] && PY=/usr/bin/python3
echo "에이전트 시작 (brain: $BRAIN)  — 이 창에 한글 명령을 직접 입력해도 됨"
PYTHONUTF8=1 HANDVR_BRAIN=$BRAIN "$PY" agent_server.py
echo "에이전트가 꺼졌습니다. Enter = 닫기"
read
