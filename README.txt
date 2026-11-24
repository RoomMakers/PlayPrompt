HandVR — 헤드셋 없는 1인칭 VR + 장면을 바꿔주는 AI 에이전트
==============================================================

실행 순서
---------
1. ai\START_ALL.cmd 더블클릭  → 창 두 개가 뜸
     - 손 트래커 (웹캠 미리보기, Q 로 종료)
     - 에이전트 (검은 창. "HandVR agent ready" 가 보이면 OK)
   따로 켜려면 ai\START_HAND.cmd, ai\START_AGENT.cmd
2. Processing 에서 HandVR.pde 열고 ▶
   - 화면 아래 입력창 오른쪽에 "AI 연결됨" 이 보이면 에이전트와 연결된 것

조작
----
W A S D      걷기 (한/영 상태 상관없음)
← →  ↑ ↓     좌우 / 위아래 보기
진짜 손      화면 안 손이 따라옴. 엄지+검지 = 집기, 놓으면서 휘두르면 던지기
Enter        입력창 켜기 → 명령 입력 → Enter 로 전송 (Esc 취소, Ctrl+V 붙여넣기)
TAB          자동 재배치 켜기/끄기 (처음엔 꺼져 있음)
B            농구공 하나 (테스트용)   F  가장 가까운 농구공 슛 (농구대가 있을 때)
M            마우스 손 (테스트용)      R  리셋
망치         바닥의 망치에 손을 대고 엄지+검지 = 집기 (손을 펴도 계속 들고 있음), 다시 엄지+검지 = 내려놓기
             손을 빠르게 내리치면 망치가 앞으로 넘어가며 공을 때림 (Hammer.pde)
G            두더지잡기 기계 놓기 → 한 번 더 누르면 15초 게임 시작 (테스트용, 아래 명령과 같음)

에이전트에게 할 수 있는 말 (예)
-------------------------------
빨간 구체를 왼쪽에 배치하고, 파란 구체를 가운데로 옮긴 다음 초록 구체 주변에 장애물을 만들어줘
노란 공을 뒤로 보내줘 / 모든 공을 오른쪽 앞으로
초록 구체 옆에 노란 구체를 놓아줘
보라색 공 하나 만들어줘 / 빨간 공 삭제
장애물 다 없애줘 / 중력 약하게 해줘 / 다시 정리해줘 / 리셋
상자 하나 만들어줘 / 빨간 공이랑 파란 공을 상자에 넣어줘 / 상자 치워줘
  (상자 = 위가 뚫린 통. 손으로 공을 집어서 직접 넣거나 던져 넣을 수도 있음)
농구대 가운데 뒤쪽에 만들어줘 / 농구공 만들어줘 / 농구공 슛해줘 / 농구대 치워줘
점수판 왼쪽 벽에 만들어줘 / 오른쪽 벽에 점수판 / 점수 초기화 / 점수판 치워줘
  (농구대·점수판은 프롬프트로만 생김. 농구대가 없으면 슛은 안 함)
  (농구공을 손으로 집어 농구대 쪽 위로 던지면 림 쪽으로 살짝 보정됨: Hoop.pde 의 SHOT_ASSIST)
두더지잡기 / 두더지잡기 시작해줘 / 두더지잡기 치워줘
  (두더지잡기 = 기계가 나타남, 시작 = 15초 동안 두더지가 올라옴. 망치로 위에서 내리치면 +1점, 간판에 점수·남은 시간)

손으로 공을 옮기면 (TAB 으로 자동 재배치를 켰을 때만, 농구공은 제외)
  - 자리를 지정했던 공 → 에이전트가 제자리로 되돌림
  - 장애물로 둘러쌌던 공 → 새 위치 주변에 장애물을 다시 만듦

에이전트의 두뇌 (에이전트 창 첫 줄의 "brain:" 에 지금 쓰는 것이 표시됨)
-----------------------
Claude Code   : 기본값. 이 PC 에 설치된 Claude Code CLI (claude -p) 를 호출. API 키 없이 구독 로그인으로 동작.
                준비: Claude Code 설치 → 터미널에서 claude 한 번 실행해 로그인 → 에이전트 다시 켜기.
                명령 한 번에 몇 초 걸림 (CLI 가 매번 새로 뜸). 모델은 agent_server.py 의 CLAUDE_CODE_MODEL
                (기본 haiku = 가장 빠름).
오프라인 규칙 : 아무것도 없어도 바로 동작. 위 예시 같은 정해진 표현을 키워드로 해석.
API 키 방식   : Claude Code 가 없을 때만 사용. ai\api_key.txt 에 Anthropic 키(sk-ant-...) 또는
                ai\gemini_key.txt 에 Gemini 키.
강제 선택     : 환경변수 HANDVR_BRAIN = claude-code / anthropic / gemini / rules
명령 해석이 실패하면 아무것도 바꾸지 않고 이유를 화면과 ai\agent_error.log 에 남김.

구조
----
HandVR.pde   메인 루프, 키 입력            Player.pde  1인칭 카메라, 좌표 변환
Ball.pde     공 물리, 에이전트 이동          Box.pde     장애물 상자 / 공을 담는 통, 충돌
Hoop.pde    농구대 (림·백보드·그물 충돌, 골 판정, 슛 궤도)
Scoreboard.pde 벽 점수판 (골·슛·성공률·연속 골)
Hand.pde     손 추적 수신, 집기/던지기       Render.pde  원근 투영 렌더러, 손/공/상자 그리기
Hammer.pde   바닥의 큰 망치: 집기/내려놓기, 휘두르기, 공 때리기 (두더지 잡기 준비)
MoleMachine.pde 두더지잡기 기계 (구멍 9개, 15초 게임, 망치로 잡기, 점수 간판)
Agent.pde    입력창, 에이전트와 통신, 행동 적용
ai/hand_server.py    MediaPipe 손 추적 → UDP 8770
ai/agent_server.py   명령 해석 → 행동 목록  (스케치→에이전트 UDP 8771, 에이전트→스케치 UDP 8772)

에이전트가 쓸 수 있는 행동 (도구)
  move, create_ball, remove, surround(공 주변 장애물), add_box(속이 찬 장애물),
  add_container(공을 담는 통), put_in(공을 통에 넣기),
  add_hoop(농구대), remove_hoop, shoot(농구대로 슛),
  add_scoreboard(벽 점수판), remove_scoreboard, reset_score, add_mole_machine(두더지잡기 기계), start_mole_game, remove_mole_machine, clear_boxes, set_color, set_gravity, reset
