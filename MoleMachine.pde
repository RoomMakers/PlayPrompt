// 두더지잡기 기계: 벽에 붙은 오락기. 윗면 구멍 9개(3×3)에서 두더지가 올라오고, 망치로 내리쳐서 잡는다
//
//  "두더지잡기"            → 기계가 벽 쪽에 나타남 (에이전트 op: add_mole_machine {wall, pos})
//                            wall = back(정면 먼 벽, 기본) / left / right / near(처음 등 뒤 벽),  pos = 벽을 따라 놓을 위치
//  "내 앞에 / 왼쪽에 두더지잡기" → op 에 rel 이 붙어 옴 → 나 기준 그 방향 벽에 (Placement.pde)
//  "두더지잡기 시작해줘"   → 30초 게임 시작, 두더지가 무작위로 올라옴 (op: start_mole_game)
//  벽의 START 버튼         → 망치(또는 손)로 치면 게임 시작
//  "두더지잡기 치워줘"     → 기계 없애기 (op: remove_mole_machine)
//  G 키 (테스트용)         → 기계가 없으면 놓고, 있으면 게임 시작
//
// 망치(Hammer.pde)를 들고, 올라온 두더지 머리를 위에서 내리치면 +1점.
// 시간이 지날수록 두더지가 더 자주 나오고 더 빨리 들어간다. 기계 뒤 간판에 점수·남은 시간·시간 막대가 나온다.
//
// 기계 좌표: 가운데 (x, z) 에서 u = 기계의 오른쪽(R), v = 벽 쪽(B). 앞면(플레이어 쪽)은 v = -D/2

MoleMachine moleMachine = null;     // 방에 하나만
final int MOLE_GAME_MS = 30000;      // 게임 시간 30초

// 기계를 벽 쪽에 놓는다 (이미 있으면 새 자리로). pos 가 NaN 이면 기본 자리.
// 바닥의 망치가 기계 자리와 겹치면 기계 앞 바닥으로 옮겨 둔다
void placeMoleMachine(String wall, float pos) {
  MoleMachine m = new MoleMachine(wall, pos);
  moleMachine = m;
  if (!hammer.held) {
    PVector head = PVector.add(hammer.grip, PVector.mult(hammer.lieDir, hammer.HANDLE_LEN));
    if (m.inside(hammer.grip.x, hammer.grip.z, 0.4) || m.inside(head.x, head.z, 0.4)) {
      PVector p = m.L(-m.W / 2 + 0.15, 0, -m.D / 2 - 0.45);
      hammer.grip.set(p.x, 0, p.z);
      hammer.lieDir.set(m.R.x, 0, m.R.z);
    }
  }
  println("[HandVR] mole machine placed on " + m.wall + " wall at x=" + nf(m.x, 0, 2) + " z=" + nf(m.z, 0, 2));
}

// 그 자리의 바닥 높이: 기계 위면 기계 윗면, 아니면 0 (망치가 기계를 뚫고 들어가지 않게)
float groundAt(float px, float pz) {
  if (moleMachine != null && moleMachine.inside(px, pz, 0.05)) return moleMachine.TOP_H;
  return 0;
}

// 두더지·버튼 명암에 쓰는 빛 방향 (망치 머리 drawOrientedBox 와 같은 방향: 위쪽 앞에서)
final PVector MOLE_LIGHT = new PVector(0.3, 1, -0.5).normalize();

// 명암이 있는 공: 어두운 바깥 → 빛 쪽으로 밝아지는 동심원 + 반짝임
void shadedSphere(PVector c, float r, color base) {
  PVector p = projW(c);
  if (p == null) return;
  PVector hl = projW(PVector.add(c, PVector.mult(MOLE_LIGHT, r)));
  float dx = hl == null ? 0 : hl.x - p.x, dy = hl == null ? 0 : hl.y - p.y;
  float R = r * p.z;
  noStroke();
  for (int k = 0; k < 12; k++) {
    float t = k / 11.0, lit = lerp(0.5, 1.12, t), rr = R * (1 - 0.78 * t);
    fill(min(255, red(base) * lit), min(255, green(base) * lit), min(255, blue(base) * lit));
    ellipse(p.x + dx * 0.5 * t, p.y + dy * 0.5 * t, rr * 2, rr * 2);
  }
  fill(255, 255, 255, 90);
  ellipse(p.x + dx * 0.55, p.y + dy * 0.55, R * 0.36, R * 0.26);
}

// 월드 좌표 → 화면 좌표 (카메라 뒤면 null)
PVector projW(float wx, float wy, float wz) { return project(player.toCamera(wx, wy, wz)); }
PVector projW(PVector p) { return projW(p.x, p.y, p.z); }

class MoleMachine {
  final float W = 1.5, D = 1.1, TOP_H = 0.75;     // 가로, 깊이, 윗면 높이 (m)
  final float HOLE_R = 0.13, RIM = 0.03, MOLE_R = 0.1, RISE = 0.27;
  final float GAP_X = 0.45, GAP_Z = 0.33;         // 구멍 사이 간격
  final float WALL_GAP = 0.12;                    // 벽과 기계 뒤 사이
  final float SIGN_Y0 = 0.26, SIGN_Y1 = 0.7;      // 간판 아래·위 (윗면 기준 높이). 망치를 휘두르는 거리에서도 다 보이게 낮게
  String wall;
  float x, z;
  PVector R, B;                                    // 기계의 오른쪽, 벽 쪽 (수평 단위 벡터)
  float[] h = new float[9];             // 두더지 높이: 0 = 숨음, 1 = 다 올라옴
  int[] upUntil = new int[9];           // 이 시각(ms)까지 올라와 있음. 0 = 비어 있는 구멍
  boolean[] whacked = new boolean[9];   // 맞아서 들어가는 중
  int[] whackedAt = new int[9];
  boolean playing = false, finished = false;
  int startAt = 0, nextSpawn = 0, score = 0, finishedAt = 0;
  ArrayList<ScorePop> pops = new ArrayList<ScorePop>();
  // 벽의 START 버튼 (기계 옆 벽면, 높이 1 m)
  final float BTN_R = 0.1, BTN_Y = 1.0;
  float btnU;                                   // 기계 좌표에서 버튼 위치 (기계 왼쪽 옆, 방 밖이면 오른쪽)
  int pressedAt = -10000;

  MoleMachine(String wall, float pos) {
    if (wall.equals("left")) {
      B = new PVector(-1, 0, 0);
      x = -ROOM_W + D / 2 + WALL_GAP;
      z = Float.isNaN(pos) ? 5.0 : constrain(pos, W / 2 + 0.2, ROOM_D - W / 2 - 0.2);
    } else if (wall.equals("right")) {
      B = new PVector(1, 0, 0);
      x = ROOM_W - D / 2 - WALL_GAP;
      z = Float.isNaN(pos) ? 5.0 : constrain(pos, W / 2 + 0.2, ROOM_D - W / 2 - 0.2);
    } else if (wall.equals("near")) {                  // 처음 서 있던 곳 등 뒤 벽 (z = 0)
      B = new PVector(0, 0, -1);
      z = D / 2 + WALL_GAP;
      x = Float.isNaN(pos) ? 0 : constrain(pos, -ROOM_W + W / 2 + 0.2, ROOM_W - W / 2 - 0.2);
    } else {
      wall = "back";
      B = new PVector(0, 0, 1);
      z = ROOM_D - D / 2 - WALL_GAP;
      x = Float.isNaN(pos) ? -2.0 : constrain(pos, -ROOM_W + W / 2 + 0.2, ROOM_W - W / 2 - 0.2);
    }
    this.wall = wall;
    R = new PVector(B.z, 0, -B.x);
    btnU = -(W / 2 + 0.45);
    PVector t = L(btnU, BTN_Y, 0);                // 벽을 따라서만 검사 (벽 자체는 방 끝이라 빼고)
    if (abs(t.x) > ROOM_W - 0.3 || t.z < 0.3 || t.z > ROOM_D - 0.3) btnU = -btnU;
  }

  // 버튼 돔의 가운데 (벽에서 5 cm 튀어나옴, 눌리면 2 cm)
  PVector buttonPos(boolean pressed) { return L(btnU, BTN_Y, D / 2 + WALL_GAP - (pressed ? 0.02 : 0.05)); }

  // 망치 머리(또는 손)가 버튼을 치면 게임 시작. 게임 중엔 눌러도 무시
  void checkButton(Hammer hm) {
    if (playing || millis() - pressedAt < 800) return;
    PVector b = buttonPos(false);
    boolean byHammer = hm.held && hm.ready && hm.headVel.mag() > 0.6 && PVector.dist(hm.head, b) < hm.HIT_R + BTN_R + 0.03;
    boolean byHand = hand.visible && hand.vel.mag() > 0.3 && PVector.dist(hand.pos, b) < hand.HAND_R + BTN_R + 0.04;
    if (!byHammer && !byHand) return;
    pressedAt = millis();
    if (byHammer) hm.sparks.add(new HitSpark(b, max(hm.headVel.mag(), 2)));
    println("[HandVR] start button hit (" + (byHammer ? "hammer" : "hand") + ")");
    start();
    agent.say("AI", "두더지잡기 시작! " + MOLE_GAME_MS / 1000 + "초 동안 망치로 두더지를 잡아보세요");
  }

  // 기계 좌표 (u 오른쪽, y 높이, v 벽 쪽) → 월드 좌표
  PVector L(float u, float y, float v) { return new PVector(x + R.x * u + B.x * v, y, z + R.z * u + B.z * v); }
  float localU(float px, float pz) { return (px - x) * R.x + (pz - z) * R.z; }
  float localV(float px, float pz) { return (px - x) * B.x + (pz - z) * B.z; }

  PVector holePos(int i) { return L((i % 3 - 1) * GAP_X, TOP_H, (i / 3 - 1) * GAP_Z); }   // i/3 = 0 이 앞줄
  PVector moleHead(int i) { PVector p = holePos(i); p.y += h[i] * RISE; return p; }

  boolean inside(float px, float pz, float margin) {
    return abs(localU(px, pz)) < W / 2 + margin && abs(localV(px, pz)) < D / 2 + margin;
  }

  void start() {
    playing = true;
    finished = false;
    score = 0;
    startAt = millis();
    nextSpawn = startAt + 600;
    for (int i = 0; i < 9; i++) { h[i] = 0; upUntil[i] = 0; whacked[i] = false; }
    println("[HandVR] mole game start (" + MOLE_GAME_MS / 1000 + "s)");
  }

  float timeLeft() { return playing ? max(0, (MOLE_GAME_MS - (millis() - startAt)) / 1000.0) : 0; }

  void update(float dt) {
    int now = millis();
    if (playing) {
      float p = constrain((now - startAt) / (float) MOLE_GAME_MS, 0, 1);   // 0 → 1 로 갈수록 어려워짐
      if (now >= nextSpawn) {
        int free = 0;
        for (int i = 0; i < 9; i++) if (upUntil[i] == 0 && h[i] == 0) free++;
        if (free > 0) {
          int pick = int(random(free));
          for (int i = 0; i < 9; i++) {
            if (upUntil[i] != 0 || h[i] != 0) continue;
            if (pick-- == 0) { upUntil[i] = now + int(lerp(1100, 600, p)); whacked[i] = false; break; }
          }
        }
        nextSpawn = now + int(lerp(850, 450, p));
      }
      if (now - startAt >= MOLE_GAME_MS) {
        playing = false;
        finished = true;
        finishedAt = now;
        for (int i = 0; i < 9; i++) upUntil[i] = 0;
        agent.say("AI", "끝! " + MOLE_GAME_MS / 1000 + "초 동안 두더지 " + score + "마리를 잡았어요");
        println("[HandVR] mole game over, score " + score);
      }
    }
    // 두더지 오르내리기 (올라올 땐 0.12초, 내려갈 땐 0.18초). 맞은 두더지는 0.25초 어지러워하다 들어감
    for (int i = 0; i < 9; i++) {
      boolean up = upUntil[i] > now && !whacked[i];
      boolean dizzy = whacked[i] && now - whackedAt[i] < 250;
      if (up) h[i] = min(1, h[i] + dt / 0.12);
      else if (!dizzy) h[i] = max(0, h[i] - dt / (whacked[i] ? 0.1 : 0.18));
      if (h[i] == 0 && (upUntil[i] <= now || whacked[i])) { upUntil[i] = 0; whacked[i] = false; }
    }
    for (int i = pops.size() - 1; i >= 0; i--) if (--pops.get(i).life <= 0) pops.remove(i);
  }

  // 망치 머리가 위에서 내려오다 올라온 두더지 머리에 닿으면 잡힘
  void whack(Hammer hm) {
    if (!playing || !hm.held || !hm.ready || hm.headVel.y > -0.4) return;
    for (int i = 0; i < 9; i++) {
      if (whacked[i] || upUntil[i] == 0 || h[i] < 0.4) continue;
      PVector mh = moleHead(i);
      if (PVector.dist(mh, hm.head) < hm.HIT_R + MOLE_R) {
        whacked[i] = true;
        whackedAt[i] = millis();
        score++;
        hm.sparks.add(new HitSpark(mh, max(hm.headVel.mag(), 2)));
        pops.add(new ScorePop(mh));
        println("[HandVR] mole whacked (hole " + i + ")  score " + score);
      }
    }
  }

  // 공이 기계를 뚫고 지나가지 않게: 위에 떨어지면 윗면에 올라타고, 옆에서 오면 밀어냄 (기계 좌표로 계산)
  void collideBalls(ArrayList<Ball> list) {
    for (Ball b : list) {
      if (b.held || !inside(b.pos.x, b.pos.z, b.r)) continue;
      if (b.pos.y - b.r >= TOP_H - 0.08) {
        if (b.pos.y - b.r < TOP_H) { b.pos.y = TOP_H + b.r; if (b.vel.y < 0) b.vel.y = -b.vel.y * 0.4; }
        continue;
      }
      float u = localU(b.pos.x, b.pos.z), v = localV(b.pos.x, b.pos.z);
      float dl = u + b.r + W / 2, dr = W / 2 - (u - b.r), df = v + b.r + D / 2, db = D / 2 - (v - b.r);
      float m = min(min(dl, dr), min(df, db));
      PVector axis = (m == dl || m == dr) ? R : B;
      float sgn = (m == dl || m == df) ? -1 : 1;
      b.pos.add(PVector.mult(axis, sgn * m));
      float vn = b.vel.dot(axis);
      if (vn * sgn < 0) b.vel.sub(PVector.mult(axis, vn * 1.5));       // 벽에 맞은 방향 성분을 반사 (0.5배)
    }
  }

  // ---------------------------------------------------------------- 그리기

  void draw() {
    drawFloorShadow();
    drawButton();
    drawSign();
    drawCabinet();
    // 구멍과 두더지: 카메라에서 먼 것부터
    Integer[] order = { 0, 1, 2, 3, 4, 5, 6, 7, 8 };
    final float[] depth = new float[9];
    for (int i = 0; i < 9; i++) { PVector p = holePos(i); depth[i] = player.toCamera(p.x, p.y, p.z).z; }
    java.util.Arrays.sort(order, (a, b) -> Float.compare(depth[b], depth[a]));
    for (int i : order) drawHole(i);
    drawPops();
  }

  void drawFloorShadow() {
    PVector a = projW(L(-W / 2 - 0.12, 0.002, -D / 2 - 0.14)), b = projW(L(W / 2 + 0.12, 0.002, -D / 2 - 0.14));
    PVector c = projW(L(W / 2 + 0.12, 0.002, D / 2)), d = projW(L(-W / 2 - 0.12, 0.002, D / 2));
    if (a == null || b == null || c == null || d == null) return;
    noStroke(); fill(0, 0, 0, 80);
    quad(a.x, a.y, b.x, b.y, c.x, c.y, d.x, d.y);
  }

  void drawCabinet() {
    PVector UP = new PVector(0, 1, 0);
    // 받침 (어두운 굽) → 몸통 (빨강) → 윗면 테두리 (노랑)
    drawOrientedBox(L(0, 0.05, 0), R, UP, B, W / 2 + 0.03, 0.05, D / 2 + 0.03, color(52, 40, 48), color(20, 14, 18));
    float bodyTop = TOP_H - 0.07;
    drawOrientedBox(L(0, (0.1 + bodyTop) / 2, 0), R, UP, B, W / 2, (bodyTop - 0.1) / 2, D / 2,
                    color(212, 58, 52), color(110, 24, 22));
    drawFront(bodyTop);
    drawOrientedBox(L(0, TOP_H - 0.035, 0), R, UP, B, W / 2 + 0.045, 0.035, D / 2 + 0.045,
                    color(250, 188, 45), color(150, 95, 10));
    // 윗면 안쪽 판 (초록) + 테두리 반짝임
    flatQuad(-W / 2 + 0.05, W / 2 - 0.05, -D / 2 + 0.05, D / 2 - 0.05, TOP_H + 0.001, color(58, 142, 86), color(30, 80, 45), 2);
    stroke(255, 240, 180, 120); strokeWeight(1.5);
    PVector a = projW(L(-W / 2 - 0.04, TOP_H + 0.002, -D / 2 - 0.045)), b = projW(L(W / 2 + 0.04, TOP_H + 0.002, -D / 2 - 0.045));
    if (a != null && b != null) line(a.x, a.y, b.x, b.y);
  }

  // 앞면 장식: 노란 줄무늬 2개, 가운데 두더지 얼굴 배지, 동전 넣는 곳 2개 (앞면이 보일 때만)
  void drawFront(float bodyTop) {
    PVector fc = L(0, bodyTop / 2, -D / 2);
    if ((player.x - fc.x) * -B.x + (player.z - fc.z) * -B.z <= 0) return;   // 뒤에서 보면 안 그림
    float v = -D / 2 - 0.002;
    frontQuad(-W / 2, W / 2, bodyTop - 0.08, bodyTop - 0.04, v, color(250, 205, 70));
    frontQuad(-W / 2, W / 2, 0.15, 0.18, v, color(250, 205, 70));
    // 배지
    PVector bc = projW(L(0, 0.4, v)), br = projW(L(0.15, 0.4, v)), bt = projW(L(0, 0.55, v));
    if (bc == null || br == null || bt == null) return;
    float rw = dist(bc.x, bc.y, br.x, br.y), rh = dist(bc.x, bc.y, bt.x, bt.y);
    noStroke();
    fill(120, 30, 28); ellipse(bc.x, bc.y + rh * 0.06, rw * 2.15, rh * 2.15);
    fill(255, 236, 190); stroke(250, 188, 45); strokeWeight(max(2, rw * 0.08));
    ellipse(bc.x, bc.y, rw * 2, rh * 2);
    drawMoleFace(bc.x, bc.y + rh * 0.1, min(rw, rh) * 1.3, false, 1);
    // 동전 넣는 곳
    for (int s = -1; s <= 1; s += 2) {
      PVector cc = projW(L(s * 0.5, 0.36, v)), ce = projW(L(s * 0.5 + 0.07, 0.36, v)), ct = projW(L(s * 0.5, 0.46, v));
      if (cc == null || ce == null || ct == null) continue;
      float w = dist(cc.x, cc.y, ce.x, ce.y), hh = dist(cc.x, cc.y, ct.x, ct.y);
      rectMode(CENTER);
      fill(190, 195, 205); stroke(90, 95, 110); strokeWeight(1.5);
      rect(cc.x, cc.y, w * 2, hh * 2, w * 0.3);
      noStroke(); fill(25);
      rect(cc.x, cc.y, w * 0.35, hh * 1.3, w * 0.1);
      rectMode(CORNER);
    }
  }

  // 간판: 기둥 두 개 + 상자 + 앞판(전구 테두리, 제목, 점수/남은 시간, 시간 막대)
  void drawSign() {
    PVector UP = new PVector(0, 1, 0);
    float sv = D / 2 - 0.08;
    float y0 = TOP_H + SIGN_Y0, y1 = TOP_H + SIGN_Y1;
    for (int s = -1; s <= 1; s += 2)
      drawOrientedBox(L(s * (W / 2 - 0.08), TOP_H + SIGN_Y0 / 2, sv), R, UP, B, 0.025, SIGN_Y0 / 2, 0.025,
                      color(170, 175, 190), color(70, 72, 85));
    drawOrientedBox(L(0, (y0 + y1) / 2, sv), R, UP, B, W / 2 + 0.02, (y1 - y0) / 2, 0.045,
                    color(250, 188, 45), color(150, 95, 10));
    float fv = sv - 0.047;                                   // 간판 앞판
    float in = 0.05;
    frontQuad(-W / 2 + in, W / 2 - in, y0 + in, y1 - in, fv, color(48, 30, 82));
    // 전구: 게임 중엔 줄지어 돌고, 끝나면 다 같이 깜빡이고, 평소엔 천천히 숨쉬듯
    int nx = 11, ny = 3, k = 0;
    int now = millis();
    for (int side = 0; side < 4; side++) {
      int n = side % 2 == 0 ? nx : ny;
      for (int j = 0; j < n; j++, k++) {
        float t = (j + 0.5) / n;
        float bu, by;
        if (side == 0)      { bu = lerp(-W / 2 + 0.03, W / 2 - 0.03, t); by = y1 - 0.025; }
        else if (side == 1) { bu = W / 2 - 0.025; by = lerp(y1 - 0.06, y0 + 0.06, t); }
        else if (side == 2) { bu = lerp(W / 2 - 0.03, -W / 2 + 0.03, t); by = y0 + 0.025; }
        else                { bu = -W / 2 + 0.025; by = lerp(y0 + 0.06, y1 - 0.06, t); }
        boolean lit;
        if (playing) lit = (k + now / 90) % 3 == 0;
        else if (finished && now - finishedAt < 3000) lit = (now / 200) % 2 == 0;
        else lit = (k + now / 500) % 2 == 0;
        PVector p = projW(L(bu, by, fv - 0.005));
        if (p == null) continue;
        float d = 0.034 * p.z;
        noStroke();
        if (lit) { fill(255, 230, 120, 70); ellipse(p.x, p.y, d * 2.2, d * 2.2); fill(255, 245, 170); }
        else fill(150, 110, 40);
        ellipse(p.x, p.y, d, d);
      }
    }
    // 글자
    PVector t1 = projW(L(0, y1 - 0.135, fv)), t2 = projW(L(0, y0 + 0.165, fv));
    if (t1 == null || t2 == null) return;
    textAlign(CENTER, CENTER);
    textSize(max(10, 0.12 * t1.z));
    fill(120, 40, 20); text("두더지잡기", t1.x + 0.006 * t1.z, t1.y + 0.006 * t1.z);
    fill(255, 215, 80); text("두더지잡기", t1.x, t1.y);
    String line;
    if (playing) line = "점수 " + score + "    남은 시간 " + ceil(timeLeft()) + "초";
    else if (finished) line = "끝!  점수 " + score;
    else line = "벽의 START 버튼을 치세요";
    textSize(max(9, 0.075 * t2.z));
    fill(255); text(line, t2.x, t2.y);
    // 시간 막대 (게임 중에만): 초록 → 노랑 → 빨강
    if (playing) {
      float f = timeLeft() * 1000 / MOLE_GAME_MS;
      float bl = -W / 2 + 0.16, br = W / 2 - 0.16, by0 = y0 + 0.065, by1 = y0 + 0.09;
      frontQuad(bl, br, by0, by1, fv - 0.002, color(25, 18, 40));
      color c = f > 0.5 ? lerpColor(color(250, 210, 60), color(80, 210, 100), (f - 0.5) * 2)
                        : lerpColor(color(235, 70, 60), color(250, 210, 60), f * 2);
      frontQuad(bl, lerp(bl, br, f), by0, by1, fv - 0.004, c);
    }
  }

  // 벽의 START 버튼: 검정·노랑 판 + 은색 받침 + 빨간 돔 (게임 전엔 깜빡이며 빛남, 게임 중엔 회색)
  void drawButton() {
    float vw = D / 2 + WALL_GAP - 0.004;
    frontQuad(btnU - 0.21, btnU + 0.21, BTN_Y - 0.21, BTN_Y + 0.29, vw, color(28, 28, 32));
    frontQuad(btnU - 0.18, btnU + 0.18, BTN_Y - 0.18, BTN_Y + 0.18, vw - 0.002, color(250, 200, 40));
    frontQuad(btnU - 0.15, btnU + 0.15, BTN_Y - 0.15, BTN_Y + 0.15, vw - 0.003, color(38, 38, 44));
    noStroke();
    boolean pressed = millis() - pressedAt < 250;
    if (!playing && (millis() / 400) % 2 == 0) { fill(255, 70, 50, 70); wallCircle(btnU, BTN_Y, vw - 0.006, BTN_R + 0.07); }
    fill(175, 180, 195); wallCircle(btnU, BTN_Y, vw - 0.008, BTN_R + 0.03);
    fill(90, 92, 105);   wallCircle(btnU, BTN_Y, vw - 0.01, BTN_R + 0.005);
    shadedSphere(buttonPos(pressed), BTN_R, playing ? color(130, 130, 138) : color(228, 38, 38));
    PVector lp = projW(L(btnU, BTN_Y + 0.235, vw - 0.004));
    if (lp != null) {
      textAlign(CENTER, CENTER); textSize(max(9, 0.075 * lp.z));
      fill(255, 215, 80); text("START", lp.x, lp.y);
    }
  }

  // 벽(앞쪽을 향한 세로면) 위의 원
  void wallCircle(float u, float y, float v, float r) {
    beginShape();
    for (int k = 0; k < 24; k++) {
      float a = TWO_PI * k / 24;
      PVector p = projW(L(u + cos(a) * r, y + sin(a) * r, v));
      if (p == null) { endShape(); return; }
      vertex(p.x, p.y);
    }
    endShape(CLOSE);
  }

  void drawHole(int i) {
    PVector c = holePos(i);
    // 구멍 테두리(링) → 검은 구멍 → 안쪽 벽(먼 쪽이 살짝 보임)
    noStroke();
    fill(70, 58, 50); flatCircle(c.x, c.y + 0.002, c.z, HOLE_R + RIM);
    fill(48, 34, 28); flatCircle(c.x, c.y + 0.003, c.z, HOLE_R);
    PVector toCam = new PVector(player.x - c.x, 0, player.z - c.z); toCam.normalize();
    fill(10, 8, 8); flatCircle(c.x + toCam.x * 0.025, c.y + 0.004, c.z + toCam.z * 0.025, HOLE_R - 0.01);
    if (h[i] > 0.04) drawMole(i);
    // 앞쪽 테두리를 두더지 위에 한 번 더: 두더지가 구멍 "안에서" 올라오는 것처럼 보이게
    fill(70, 58, 50); ringFront(c, HOLE_R - 0.005, HOLE_R + RIM);
    stroke(150, 130, 110, 140); strokeWeight(1);
    noFill(); flatCircleOutline(c.x, c.y + 0.006, c.z, HOLE_R + RIM);
  }

  // 입체 두더지: 원기둥 몸통(세로 띠마다 빛 계산) + 공 모양 머리·귀·주둥이·코 (명암 그라데이션)
  // 얼굴은 머리 구 표면 위의 3D 점으로 잡아서, 보는 각도에 따라 자연스럽게 돌아간다
  void drawMole(int i) {
    PVector hole = holePos(i), c = moleHead(i);
    if (projW(c) == null) return;
    PVector UP = new PVector(0, 1, 0);
    PVector F = new PVector(player.x - c.x, 0, player.z - c.z); F.normalize();   // 플레이어 쪽
    PVector side = new PVector(F.z, 0, -F.x);
    PVector F3 = PVector.add(F, PVector.mult(UP, 0.3)); F3.normalize();         // 살짝 올려다보는 얼굴
    float r = MOLE_R, br = r * 0.86;
    // 몸통: 플레이어 쪽 반원을 세로 띠 14개로 (아래는 구멍 안에서 시작)
    float y0 = TOP_H - 0.03, y1 = c.y;
    float ac = atan2(F.z, F.x);
    noStroke();
    for (int k = 0; k < 14; k++) {
      float a0 = ac - HALF_PI + PI * k / 14, a1 = ac - HALF_PI + PI * (k + 1) / 14, am = (a0 + a1) / 2;
      PVector n = new PVector(cos(am), 0, sin(am));
      float lit = 0.42 + 0.58 * max(n.dot(MOLE_LIGHT) / 0.6, 0);
      boolean belly = abs(am - ac) < 0.55;
      PVector p0 = projW(hole.x + cos(a0) * br, y0, hole.z + sin(a0) * br), p1 = projW(hole.x + cos(a1) * br, y0, hole.z + sin(a1) * br);
      PVector q0 = projW(hole.x + cos(a0) * br, y1, hole.z + sin(a0) * br), q1 = projW(hole.x + cos(a1) * br, y1, hole.z + sin(a1) * br);
      if (p0 == null || p1 == null || q0 == null || q1 == null) continue;
      fill(122 * lit, 80 * lit, 50 * lit); stroke(122 * lit, 80 * lit, 50 * lit); strokeWeight(1);   // 같은 색 테두리 = 띠 사이 틈 없앰
      quad(p0.x, p0.y, p1.x, p1.y, q1.x, q1.y, q0.x, q0.y);
      if (belly && y1 - y0 > 0.12) {                          // 배: 앞쪽 띠의 아래 절반만 밝은 색
        float by1 = lerp(y0, y1 - r * 0.6, 0.85);
        PVector e0 = projW(hole.x + cos(a0) * (br + 0.002), by1, hole.z + sin(a0) * (br + 0.002));
        PVector e1 = projW(hole.x + cos(a1) * (br + 0.002), by1, hole.z + sin(a1) * (br + 0.002));
        if (e0 != null && e1 != null) {
          fill(215 * lit, 172 * lit, 125 * lit); stroke(215 * lit, 172 * lit, 125 * lit);
          quad(p0.x, p0.y, p1.x, p1.y, e1.x, e1.y, e0.x, e0.y);
        }
      }
    }
    noStroke();
    // 귀 (머리 뒤로 살짝): 머리보다 먼저
    for (int s = -1; s <= 1; s += 2) {
      PVector ed = PVector.add(PVector.mult(UP, 0.72), PVector.mult(side, s * 0.62)); ed.sub(PVector.mult(F3, 0.12)); ed.normalize();
      PVector ec = PVector.add(c, PVector.mult(ed, r * 0.92));
      shadedSphere(ec, r * 0.3, color(118, 76, 47));
      shadedSphere(PVector.add(ec, PVector.mult(F3, r * 0.14)), r * 0.15, color(225, 145, 150));
    }
    shadedSphere(c, r, color(140, 92, 58));                    // 머리
    // 주둥이 + 코
    PVector sd = PVector.sub(F3, PVector.mult(UP, 0.3)); sd.normalize();
    PVector sc = PVector.add(c, PVector.mult(sd, r * 0.7));
    shadedSphere(sc, r * 0.44, color(228, 192, 150));
    PVector nc = PVector.add(sc, PVector.add(PVector.mult(sd, r * 0.4), PVector.mult(UP, r * 0.1)));
    shadedSphere(nc, r * 0.14, color(235, 100, 125));
    // 앞니
    PVector tp = projW(PVector.add(sc, PVector.add(PVector.mult(sd, r * 0.3), PVector.mult(UP, -r * 0.36))));
    if (tp != null) {
      float tw = r * 0.11 * tp.z, th = r * 0.2 * tp.z;
      fill(255); stroke(180); strokeWeight(0.8);
      rect(tp.x - tw, tp.y - th * 0.2, tw * 0.95, th);
      rect(tp.x + tw * 0.05, tp.y - th * 0.2, tw * 0.95, th);
      noStroke();
    }
    // 수염: 주둥이 옆에서 바깥으로
    stroke(60, 40, 28, 190); strokeWeight(max(1, r * 0.03 * projW(c).z));
    for (int s = -1; s <= 1; s += 2) {
      for (int w = 0; w < 2; w++) {
        PVector a = projW(PVector.add(sc, PVector.add(PVector.mult(side, s * r * 0.3), PVector.mult(UP, w == 0 ? r * 0.02 : -r * 0.1))));
        PVector b = projW(PVector.add(sc, PVector.add(PVector.mult(side, s * r * 0.85), PVector.mult(UP, w == 0 ? r * 0.12 : -r * 0.18))));
        if (a != null && b != null) line(a.x, a.y, b.x, b.y);
      }
    }
    noStroke();
    // 눈: 구 표면 위 두 점
    for (int s = -1; s <= 1; s += 2) {
      PVector ed = PVector.add(PVector.mult(F3, 0.8), PVector.add(PVector.mult(side, s * 0.4), PVector.mult(UP, 0.32))); ed.normalize();
      PVector ep = projW(PVector.add(c, PVector.mult(ed, r * 0.96)));
      if (ep == null) continue;
      float e = r * ep.z;
      if (whacked[i]) {
        stroke(30); strokeWeight(max(1.5, e * 0.1));
        line(ep.x - e * 0.13, ep.y - e * 0.13, ep.x + e * 0.13, ep.y + e * 0.13);
        line(ep.x - e * 0.13, ep.y + e * 0.13, ep.x + e * 0.13, ep.y - e * 0.13);
        noStroke();
      } else {
        fill(255); ellipse(ep.x, ep.y, e * 0.36, e * 0.4);
        fill(25); ellipse(ep.x + e * 0.02, ep.y + e * 0.03, e * 0.22, e * 0.26);
        fill(255); ellipse(ep.x - e * 0.04, ep.y - e * 0.05, e * 0.08, e * 0.08);
      }
    }
    if (whacked[i]) {                                        // 머리 위로 도는 별
      PVector hp = projW(c);
      float d = 2 * r * hp.z;
      for (int s = 0; s < 3; s++) {
        float a = millis() * 0.01 + s * TWO_PI / 3;
        star(hp.x + cos(a) * d * 0.55, hp.y - d * 0.62 + sin(a) * d * 0.14, d * 0.11);
      }
    }
  }

  void drawPops() {
    for (ScorePop p : pops) {
      PVector s = projW(p.pos.x, p.pos.y + 0.15 + (40 - p.life) * 0.006, p.pos.z);
      if (s == null) continue;
      float a = map(p.life, 0, 40, 0, 255);
      textAlign(CENTER, CENTER); textSize(max(14, 0.14 * s.z));
      fill(120, 60, 0, a); text("+1", s.x + 2, s.y + 2);
      fill(255, 235, 110, a); text("+1", s.x, s.y);
    }
  }

  // ---- 그리기 도우미 (기계 좌표)

  // 윗면(수평) 사각형
  void flatQuad(float u0, float u1, float v0, float v1, float y, color fillC, color edge, float sw) {
    PVector a = projW(L(u0, y, v0)), b = projW(L(u1, y, v0)), c = projW(L(u1, y, v1)), d = projW(L(u0, y, v1));
    if (a == null || b == null || c == null || d == null) return;
    fill(fillC); stroke(edge); strokeWeight(sw);
    quad(a.x, a.y, b.x, b.y, c.x, c.y, d.x, d.y);
  }

  // 앞쪽(플레이어 쪽)을 향한 세로 사각형 (v 고정)
  void frontQuad(float u0, float u1, float y0, float y1, float v, color fillC) {
    PVector a = projW(L(u0, y0, v)), b = projW(L(u1, y0, v)), c = projW(L(u1, y1, v)), d = projW(L(u0, y1, v));
    if (a == null || b == null || c == null || d == null) return;
    noStroke(); fill(fillC);
    quad(a.x, a.y, b.x, b.y, c.x, c.y, d.x, d.y);
  }

  // 수평 원 (원근이 들어간 타원 모양)
  void flatCircle(float cx, float cy, float cz, float r) {
    beginShape();
    for (int k = 0; k < 20; k++) {
      float a = TWO_PI * k / 20;
      PVector p = projW(cx + cos(a) * r, cy, cz + sin(a) * r);
      if (p == null) { endShape(); return; }
      vertex(p.x, p.y);
    }
    endShape(CLOSE);
  }

  void flatCircleOutline(float cx, float cy, float cz, float r) { flatCircle(cx, cy, cz, r); }

  // 링(테두리)에서 카메라 쪽 절반만
  void ringFront(PVector c, float r0, float r1) {
    float cz0 = player.toCamera(c.x, c.y, c.z).z;
    noStroke();
    for (int k = 0; k < 20; k++) {
      float a0 = TWO_PI * k / 20, a1 = TWO_PI * (k + 1) / 20, am = (a0 + a1) / 2;
      if (player.toCamera(c.x + cos(am) * r1, c.y, c.z + sin(am) * r1).z >= cz0) continue;
      PVector p0 = projW(c.x + cos(a0) * r0, c.y + 0.005, c.z + sin(a0) * r0), p1 = projW(c.x + cos(a1) * r0, c.y + 0.005, c.z + sin(a1) * r0);
      PVector q0 = projW(c.x + cos(a0) * r1, c.y + 0.005, c.z + sin(a0) * r1), q1 = projW(c.x + cos(a1) * r1, c.y + 0.005, c.z + sin(a1) * r1);
      if (p0 == null || p1 == null || q0 == null || q1 == null) continue;
      quad(p0.x, p0.y, p1.x, p1.y, q1.x, q1.y, q0.x, q0.y);
    }
  }
}

// 두더지 얼굴 (화면 좌표, 지름 d). dizzy = 맞아서 눈이 X, squash = 세로로 눌린 정도
void drawMoleFace(float cx, float cy, float d, boolean dizzy, float squash) {
  noStroke();
  fill(110, 70, 44);                                         // 귀
  ellipse(cx - d * 0.38, cy - d * 0.34 * squash, d * 0.3, d * 0.3);
  ellipse(cx + d * 0.38, cy - d * 0.34 * squash, d * 0.3, d * 0.3);
  fill(230, 150, 150);
  ellipse(cx - d * 0.38, cy - d * 0.34 * squash, d * 0.15, d * 0.15);
  ellipse(cx + d * 0.38, cy - d * 0.34 * squash, d * 0.15, d * 0.15);
  fill(104, 66, 40);                                         // 머리 (그늘 → 밝은 면)
  ellipse(cx, cy, d, d * 0.96 * squash);
  fill(150, 100, 63);
  ellipse(cx - d * 0.05, cy - d * 0.05 * squash, d * 0.86, d * 0.82 * squash);
  fill(255, 255, 255, 60);
  ellipse(cx - d * 0.2, cy - d * 0.26 * squash, d * 0.26, d * 0.14);
  fill(226, 190, 148);                                       // 주둥이
  ellipse(cx, cy + d * 0.17 * squash, d * 0.5, d * 0.34 * squash);
  if (dizzy) {                                               // X 눈
    stroke(30); strokeWeight(max(1.5, d * 0.05));
    for (int s = -1; s <= 1; s += 2) {
      float ex = cx + s * d * 0.19, ey = cy - d * 0.08 * squash, k = d * 0.07;
      line(ex - k, ey - k, ex + k, ey + k);
      line(ex - k, ey + k, ex + k, ey - k);
    }
    noStroke();
  } else {                                                   // 눈: 흰자 + 눈동자 + 반짝임
    for (int s = -1; s <= 1; s += 2) {
      float ex = cx + s * d * 0.19, ey = cy - d * 0.08;
      fill(255); ellipse(ex, ey, d * 0.2, d * 0.22);
      fill(25); ellipse(ex + d * 0.01, ey + d * 0.02, d * 0.12, d * 0.14);
      fill(255); ellipse(ex - d * 0.02, ey - d * 0.02, d * 0.045, d * 0.045);
    }
  }
  fill(235, 105, 125);                                       // 코
  ellipse(cx, cy + d * 0.07 * squash, d * 0.18, d * 0.13);
  fill(255, 200, 210);
  ellipse(cx - d * 0.03, cy + d * 0.05 * squash, d * 0.05, d * 0.035);
  fill(255);                                                 // 앞니
  rect(cx - d * 0.06, cy + d * 0.25 * squash, d * 0.055, d * 0.09);
  rect(cx + d * 0.005, cy + d * 0.25 * squash, d * 0.055, d * 0.09);
  stroke(70, 45, 30, 170); strokeWeight(max(1, d * 0.015));  // 수염
  for (int s = -1; s <= 1; s += 2) {
    line(cx + s * d * 0.16, cy + d * 0.15 * squash, cx + s * d * 0.44, cy + d * 0.09 * squash);
    line(cx + s * d * 0.16, cy + d * 0.19 * squash, cx + s * d * 0.44, cy + d * 0.22 * squash);
  }
  noStroke();
}

// 작은 노란 별 (화면 좌표)
void star(float cx, float cy, float r) {
  fill(255, 225, 70); stroke(170, 110, 0); strokeWeight(1);
  beginShape();
  for (int k = 0; k < 10; k++) {
    float a = -HALF_PI + PI * k / 5, rr = k % 2 == 0 ? r : r * 0.45;
    vertex(cx + cos(a) * rr, cy + sin(a) * rr);
  }
  endShape(CLOSE);
  noStroke();
}

class ScorePop {
  PVector pos; int life = 40;
  ScorePop(PVector p) { pos = p.copy(); }
}
