#!/bin/zsh
# 맥용: 손 트래커 + 에이전트 + 스케치를 한 번에 켜기 (더블클릭). 터미널 창이 3개 뜬다
cd "$(dirname "$0")"
open -a Terminal START_HAND.command
open -a Terminal START_AGENT.command
sleep 2
open -a Terminal START_SKETCH.command
