// HandVR — 헤드셋 없는 1인칭 VR + 장면을 바꿔주는 AI 에이전트
//
//  WASD        : 걷기            ←/→ : 시선 회전   ↑/↓ : 위/아래 보기 (바닥 공 집을 때)
//  진짜 손     : 웹캠 (ai/START_HAND.cmd) → 화면 안 가상 손
//  엄지+검지   : 집기 (pinch)    손 휘두르기 : 밀기    놓으면서 휘두르기 : 던지기
//  Enter       : 아래 프롬프트 창에 명령 입력 → Enter 로 전송 (ai/START_AGENT.cmd 가 켜져 있어야 함)
//                예) 빨간 구체를 왼쪽에 배치하고, 파란 구체를 가운데로 옮긴 다음 초록 구체 주변에 장애물을 만들어줘
//  TAB         : 자동 재배치 켜기/끄기 (손으로 공을 옮기면 에이전트가 다시 정리)
//  T : 방 테마 기본 → 우주 → 게임방 → 농구장 (테스트용. 보통은 "농구장 배경 만들어줘" 같은 프롬프트)
//  농구공      : 편 손바닥을 공에 대면 받치기 → 십자선을 농구대에 맞추고 실제 슛 동작
//                (셋: 팔꿈치 굽혀 공을 이마 앞 → 팔을 쭉 펴며 슛 → 손목 스냅. 팔이 안 보이면 손을 위로 미는 방식)
//                자동 조준 없음: 방향 = 십자선, 세기 = 팔 펴는 속도
//  B : 농구공 하나          F : 가장 가까운 농구공 슛
//  M : 마우스 손 켜기/끄기 (테스트용)      R : 리셋
//  O : 창문 (테스트용): 없으면 정면 벽 네모칸에 달고, 있으면 양쪽 열기/닫기. 손잡이를 엄지+검지로 집어 옆으로 당겨도 열림
//  T : 방 테마 바꾸기 기본 → 우주 → 게임방 (테스트용, 프롬프트 "우주 분위기로 바꿔줘" / "게임방 배경으로 바꿔줘" 와 같음)
//  G : 두더지잡기 기계 놓기 → 한 번 더 = 30초 게임 시작 (벽의 START 버튼을 망치로 쳐도 시작) (프롬프트 "두더지잡기" / "두더지잡기 시작해줘" 와 같음)
//  망치        : 바닥의 망치에 손을 대고 주먹 쥐기 = 집기, 주먹을 쥔 채 휘두르기, 손 펴기 = 내려놓기 (마우스 손: 오른쪽 클릭)
//                손을 빠르게 내리치면 망치가 내려찍으며 공을 때림 (Hammer.pde)
//
// 3D는 P3D 대신 직접 원근 투영(Render.pde)으로 그림 → Intel OpenGL 드라이버 크래시 없음.
// 교재: 8장 좌표변환 / 10장 텍스트 / 11장 키보드·이벤트·이징·dist / 14장 응용(중력 파티클) / 6장 screenX 개념

Player player;
ArrayList<Ball> balls = new ArrayList<Ball>();
ArrayList<Box> boxes = new ArrayList<Box>();
ArrayList<Hoop> hoops = new ArrayList<Hoop>();
ArrayList<Scoreboard> scoreboards = new ArrayList<Scoreboard>();
Hand hand;
Hammer hammer = new Hammer();   // 바닥에 놓인 망치 (집어서 휘두름)
Arm arm = new Arm();
AgentLink agent;
boolean moveF, moveB, moveL, moveR;
boolean turnLeft, turnRight, lookUp, lookDown;
boolean mouseHand = false;   // M 키: 마우스를 손으로 쓰기 (테스트용)
float gravity = 9.8;

final float ROOM_W = 4;   // x: -4 .. 4  (m)   왼쪽이 -x
final float ROOM_D = 8;   // z:  0 .. 8        멀수록 +z
final float ROOM_H = 4;   // 체육관처럼 높게 (농구공이 천장에 안 닿게)

void setup() {
  size(1280, 720);
  frameRate(60);
  smooth();
  textFont(createFont("Malgun Gothic", 14));   // 한글이 나오는 글꼴 (맑은 고딕)
  player = new Player();
  hand = new Hand();
  hand.start();
  agent = new AgentLink();
  agent.start();
  resetScene();
}

// 처음 상태: 색깔별 공 하나씩 (에이전트에게 "빨간 구체" 처럼 색으로 부를 수 있게)
void resetScene() {
  balls.clear();
  boxes.clear();
  hoops.clear();
  scoreboards.clear();
  resetScore();
  moleMachine = null;
  windows.clear();
  grabbedWindow = null;
  door = null;
  hammer.reset();
  gravity = 9.8;
  theme = "default";
  balls.add(new Ball("red",     "red",     1.4, 1.2, 3.2, 0.22));
  balls.add(new Ball("blue",   "blue",   -1.5, 1.5, 3.6, 0.22));
  balls.add(new Ball("green",  "green",   0.6, 1.0, 5.2, 0.22));
  balls.add(new Ball("yellow", "yellow", -0.6, 1.8, 2.6, 0.22));
}

void draw() {
  float dt = min(1.0 / frameRate, 1.0 / 20);
  agent.update();
  player.update(dt);
  arm.update();
  hand.update(dt);
  // 망치: 바닥의 망치에 손을 대고 주먹을 쥐면 집기, 주먹을 쥐고 있는 동안 휘두르기, 손을 펴면 내려놓기.
  //       망치와 상관없을 땐 원래대로 엄지+검지로 공 집기
  boolean fistStart = hand.visible && hand.fist && !hand.wasFist;
  if (hammer.held) {
    if (hammer.wantsDrop()) hammer.drop();
    else { hammer.update(dt); hammer.hit(balls); }
    hand.wasPinch = hand.pinch;
  } else if (fistStart && hand.holding == null && hammer.canGrab()) {
    hammer.pickUp();
    hand.wasPinch = hand.pinch;
  } else if (doorHandInteract()) {            // 문 손잡이를 집으면 열기/닫기 (Door.pde)
  } else if (windowHandInteract()) {          // 창문 손잡이를 집어서 옆으로 당기면 열림 (Window.pde)
  } else {
    hand.interact(balls, dt);
  }
  hand.wasFist = hand.fist;
  hammer.updateFloor(dt);
  for (Box x : boxes) x.update();
  for (Hoop h : hoops) h.update();
  for (RoomWindow w : windows) w.update();
  if (door != null) door.update();
  for (int i = balls.size() - 1; i >= 0; i--) balls.get(i).update(dt);
  resolveBallCollisions();
  if (moleMachine != null) {                   // 두더지잡기: 두더지 오르내리기, 망치로 잡기, 공이 기계를 뚫지 않게
    moleMachine.update(dt);
    moleMachine.whack(hammer);
    moleMachine.checkButton(hammer);           // 벽의 START 버튼
    moleMachine.collideBalls(balls);
  }
  for (Ball b : balls) {                       // 골 판정 + 공 회전
    for (Hoop h : hoops) h.checkScore(b, b.lastY);
    b.lastY = b.pos.y;
    b.spin(dt);
  }

  drawBackdrop();                              // 배경 (테마: 기본 / 우주 / 게임방, Render.pde)
  boolean inMainRoom = drawDoorBefore();       // 문이 있으면: 옆방 → 이 방 벽 칠하기 → 문 (Door.pde)
  drawRoom();
  for (RoomWindow w : windows) w.draw();      // 벽의 창문 (Window.pde)
  for (Scoreboard s : scoreboards) s.draw();   // 벽에 붙어 있으니 다른 물체보다 먼저
  if (inMainRoom) drawObjects(true, true);
  else {                                       // 옆방에 있으면: 원래 방 물체 → 옆방(벽 칠하기) → 내 손·든 것
    drawObjects(true, false);
    drawDoorAfter();
    drawObjects(false, true);
  }
  drawGestureHints();
  drawArmWidget();
  drawHUD();
  agent.draw();
  drawGoalPopup();
}

// B: 플레이어 앞에 농구공 하나 (농구대·점수판은 프롬프트로 만든다)
void spawnBasketball() {
  int n = 1;
  while (findBall(n == 1 ? "basketball" : "basketball" + n) != null) n++;
  PVector p = player.toWorld(0, 0, 2.2);           // 시작 시점(아래로 22도)에서 바닥에 떨어진 공이 보이는 거리
  Ball b = new Ball(n == 1 ? "basketball" : "basketball" + n, "orange",
                    constrain(p.x, -ROOM_W + 0.3, ROOM_W - 0.3), 1.0, constrain(p.z, 0.3, ROOM_D - 0.3), 0.18);
  b.kind = "basketball";
  balls.add(b);
}

// F: 플레이어와 가장 가까운 농구공을 슛
void shootNearest() {
  Ball best = null; float bd = 1e9;
  for (Ball b : balls) {
    if (!b.kind.equals("basketball") || b.held) continue;
    float d = dist(b.pos.x, b.pos.z, player.x, player.z);
    if (d < bd) { bd = d; best = b; }
  }
  if (best == null) return;
  if (hoops.size() == 0) { agent.say("AI", "농구대가 없어요. '농구대 만들어줘' 라고 입력해 보세요."); return; }
  best.pendingShot = true; best.shootAt = millis();
  player.lookAtHoop(hoops.get(0));                 // 슛을 볼 수 있게 고개를 든다
}

// 한/영 상태와 상관없이 같은 키로 인식: 키 위치(keyCode) 또는 영문/한글 글자
boolean isKey(int code, char en, char ko) {
  return keyCode == code || key == en || key == Character.toUpperCase(en) || key == ko;
}

void setMove(boolean down) {
  if (isKey(87, 'w', 'ㅈ')) moveF = down;
  if (isKey(83, 's', 'ㄴ')) moveB = down;
  if (isKey(65, 'a', 'ㅁ')) moveL = down;
  if (isKey(68, 'd', 'ㅇ')) moveR = down;
}

void keyPressed() {
  if (agent.focused) { agent.keyDown(); return; }       // 입력창이 켜져 있으면 글자는 전부 입력창으로
  if (key == ESC) return;
  if (key == ENTER || key == RETURN) { agent.focus(); return; }
  if (key == TAB) { agent.auto = !agent.auto; return; }
  if (key == CODED) {
    if (keyCode == LEFT)  turnLeft = true;
    if (keyCode == RIGHT) turnRight = true;
    if (keyCode == UP)    lookUp = true;
    if (keyCode == DOWN)  lookDown = true;
    return;
  }
  setMove(true);
  if (isKey(82, 'r', 'ㄱ')) { resetScene(); player.reset(); }
  if (isKey(77, 'm', 'ㅡ')) mouseHand = !mouseHand;
  if (isKey(66, 'b', 'ㅠ')) spawnBasketball();
  if (isKey(70, 'f', 'ㄹ')) shootNearest();
  if (isKey(71, 'g', 'ㅎ')) {                   // 두더지잡기 (테스트용): 기계가 없으면 놓고, 있으면 시작
    if (moleMachine == null) placeMoleMachine("back", Float.NaN);
    else moleMachine.start();
  }
  if (isKey(79, 'o', 'ㅐ')) {                   // 창문 (테스트용): 없으면 정면 벽 네모칸에 달고, 있으면 열기/닫기
    RoomWindow w = findWindow("back");
    if (w == null) placeWindow("back", Float.NaN);
    else setWindowOpen("back", "both", w.targetL < 0.1 && w.targetR < 0.1);
  }
  if (isKey(69, 'e', 'ㄷ')) {                   // 문 (테스트용): 없으면 내 앞 벽에 달고, 있으면 열기/닫기
    if (door == null) { WallSpot s = relativeSpot("front", 0.75, "door"); placeDoor(s.wall, s.pos); }
    else door.target = door.target > 0.01 ? 0 : door.MAX_OPEN;
  }
  if (isKey(84, 't', 'ㅅ')) {                   // 방 테마 (테스트용): 기본 → 우주 → 게임방 → 농구장 → 기본
    setTheme(theme.equals("default") ? "space" : theme.equals("space") ? "game" : theme.equals("game") ? "court" : "default");
  }
}

void keyReleased() {
  if (key == CODED) {
    if (keyCode == LEFT)  turnLeft = false;
    if (keyCode == RIGHT) turnRight = false;
    if (keyCode == UP)    lookUp = false;
    if (keyCode == DOWN)  lookDown = false;
    return;
  }
  setMove(false);
}

void keyTyped() {
  if (agent.focused) agent.typed(key);
}

void mousePressed() {
  if (mouseY > height - agent.BAR_H) agent.focus();
  else agent.focused = false;
}

void mouseWheel(MouseEvent e) { hand.mouseDepth(e.getCount()); }
