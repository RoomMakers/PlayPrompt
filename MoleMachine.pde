// 두더지잡기 기계: 허리 높이 상자 위 구멍 9개(3×3)에서 두더지가 올라오고, 망치로 내리쳐서 잡는다
//
//  "두더지잡기"            → 기계가 나타남 (에이전트 op: add_mole_machine)
//  "두더지잡기 시작해줘"   → 15초 게임 시작, 두더지가 무작위로 올라옴 (op: start_mole_game)
//  "두더지잡기 치워줘"     → 기계 없애기 (op: remove_mole_machine)
//  G 키 (테스트용)         → 기계가 없으면 놓고, 있으면 게임 시작
//
// 망치(Hammer.pde)를 들고, 올라온 두더지 머리를 위에서 내리치면 +1점.
// 시간이 지날수록 두더지가 더 자주 나오고 더 빨리 들어간다. 기계 뒤 간판에 점수와 남은 시간이 나온다.

MoleMachine moleMachine = null;     // 방에 하나만
final int MOLE_GAME_MS = 15000;      // 게임 시간 15초

// 기계를 놓는다 (이미 있으면 새 자리로). 바닥의 망치가 기계 자리와 겹치면 기계 왼쪽 옆에 앞뒤로 눕혀 둔다
void placeMoleMachine(float x, float z) {
  moleMachine = new MoleMachine(x, z);
  if (!hammer.held) {
    PVector head = PVector.add(hammer.grip, PVector.mult(hammer.lieDir, hammer.HANDLE_LEN));
    if (moleMachine.inside(hammer.grip.x, hammer.grip.z, 0.4) || moleMachine.inside(head.x, head.z, 0.4)) {
      hammer.grip.set(moleMachine.x - moleMachine.W / 2 - 0.35, 0, moleMachine.z - moleMachine.D / 2 - 0.05);
      hammer.lieDir.set(0, 0, 1);              // 손잡이가 내 쪽, 머리가 안쪽
    }
  }
  println("[HandVR] mole machine placed at x=" + nf(x, 0, 2) + " z=" + nf(z, 0, 2));
}

// 그 자리의 바닥 높이: 기계 위면 기계 윗면, 아니면 0 (망치가 기계를 뚫고 들어가지 않게)
float groundAt(float px, float pz) {
  if (moleMachine != null && moleMachine.inside(px, pz, 0.05)) return moleMachine.TOP_H;
  return 0;
}

// 월드 좌표 → 화면 좌표 (카메라 뒤면 null)
PVector projW(float wx, float wy, float wz) {
  return project(player.toCamera(wx, wy, wz));
}

class MoleMachine {
  final float W = 1.5, D = 1.1, TOP_H = 0.7;     // 가로, 깊이, 윗면 높이 (m)
  final float HOLE_R = 0.13, MOLE_R = 0.1, RISE = 0.26;
  final float GAP_X = 0.45, GAP_Z = 0.33;         // 구멍 사이 간격
  float x, z;
  float[] h = new float[9];             // 두더지 높이: 0 = 숨음, 1 = 다 올라옴
  int[] upUntil = new int[9];           // 이 시각(ms)까지 올라와 있음. 0 = 비어 있는 구멍
  boolean[] whacked = new boolean[9];   // 맞아서 들어가는 중
  boolean playing = false, finished = false;
  int startAt = 0, nextSpawn = 0, score = 0;
  ArrayList<ScorePop> pops = new ArrayList<ScorePop>();

  MoleMachine(float x, float z) { this.x = x; this.z = z; }

  float holeX(int i) { return x + (i % 3 - 1) * GAP_X; }
  float holeZ(int i) { return z + (i / 3 - 1) * GAP_Z; }
  PVector moleHead(int i) { return new PVector(holeX(i), TOP_H + h[i] * RISE, holeZ(i)); }

  boolean inside(float px, float pz, float margin) {
    return abs(px - x) < W / 2 + margin && abs(pz - z) < D / 2 + margin;
  }

  void start() {
    playing = true;
    finished = false;
    score = 0;
    startAt = millis();
    nextSpawn = startAt + 600;
    for (int i = 0; i < 9; i++) { h[i] = 0; upUntil[i] = 0; whacked[i] = false; }
    println("[HandVR] mole game start (15s)");
  }

  float timeLeft() {
    return playing ? max(0, (MOLE_GAME_MS - (millis() - startAt)) / 1000.0) : 0;
  }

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
        for (int i = 0; i < 9; i++) upUntil[i] = 0;
        agent.say("AI", "끝! 15초 동안 두더지 " + score + "마리를 잡았어요");
        println("[HandVR] mole game over, score " + score);
      }
    }
    // 두더지 오르내리기 (올라올 땐 0.12초, 내려갈 땐 0.18초, 맞으면 0.08초)
    for (int i = 0; i < 9; i++) {
      boolean up = upUntil[i] > now && !whacked[i];
      if (up) h[i] = min(1, h[i] + dt / 0.12);
      else    h[i] = max(0, h[i] - dt / (whacked[i] ? 0.08 : 0.18));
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
        score++;
        hm.sparks.add(new HitSpark(mh, max(hm.headVel.mag(), 2)));
        pops.add(new ScorePop(mh));
        println("[HandVR] mole whacked (hole " + i + ")  score " + score);
      }
    }
  }

  // 공이 기계를 뚫고 지나가지 않게: 위에 떨어지면 윗면에 올라타고, 옆에서 오면 밀어냄
  void collideBalls(ArrayList<Ball> list) {
    for (Ball b : list) {
      if (b.held || !inside(b.pos.x, b.pos.z, b.r)) continue;
      if (b.pos.y - b.r >= TOP_H - 0.08) {
        if (b.pos.y - b.r < TOP_H) { b.pos.y = TOP_H + b.r; if (b.vel.y < 0) b.vel.y = -b.vel.y * 0.4; }
        continue;
      }
      float dl = b.pos.x + b.r - (x - W / 2), dr = (x + W / 2) - (b.pos.x - b.r);
      float dn = b.pos.z + b.r - (z - D / 2), df = (z + D / 2) - (b.pos.z - b.r);
      float m = min(min(dl, dr), min(dn, df));
      if (m == dl)      { b.pos.x -= dl; b.vel.x = -abs(b.vel.x) * 0.5; }
      else if (m == dr) { b.pos.x += dr; b.vel.x =  abs(b.vel.x) * 0.5; }
      else if (m == dn) { b.pos.z -= dn; b.vel.z = -abs(b.vel.z) * 0.5; }
      else              { b.pos.z += df; b.vel.z =  abs(b.vel.z) * 0.5; }
    }
  }

  // ---------------------------------------------------------------- 그리기

  void draw() {
    drawSign();
    // 몸통 (빨간 오락기 상자) + 노란 윗면
    drawOrientedBox(new PVector(x, TOP_H / 2, z), new PVector(1, 0, 0), new PVector(0, 1, 0), new PVector(0, 0, 1),
                    W / 2, TOP_H / 2, D / 2, color(200, 70, 60), color(90, 30, 25));
    PVector a = projW(x - W / 2, TOP_H, z - D / 2), b = projW(x + W / 2, TOP_H, z - D / 2);
    PVector c = projW(x + W / 2, TOP_H, z + D / 2), d = projW(x - W / 2, TOP_H, z + D / 2);
    if (a != null && b != null && c != null && d != null) {
      fill(235, 185, 70); stroke(120, 80, 20); strokeWeight(2);
      quad(a.x, a.y, b.x, b.y, c.x, c.y, d.x, d.y);
    }
    for (int row = 2; row >= 0; row--) {          // 먼 줄부터
      for (int col = 0; col < 3; col++) drawHole(row * 3 + col);
    }
    for (ScorePop p : pops) {
      PVector s = projW(p.pos.x, p.pos.y + 0.15 + (40 - p.life) * 0.006, p.pos.z);
      if (s == null) continue;
      fill(255, 240, 120, map(p.life, 0, 40, 0, 255)); noStroke();
      textAlign(CENTER, CENTER); textSize(max(12, 0.12 * s.z));
      text("+1", s.x, s.y);
    }
  }

  void drawHole(int i) {
    float hx = holeX(i), hz = holeZ(i);
    PVector c = projW(hx, TOP_H, hz);
    PVector l = projW(hx - HOLE_R, TOP_H, hz), r = projW(hx + HOLE_R, TOP_H, hz);
    PVector n = projW(hx, TOP_H, hz - HOLE_R), f = projW(hx, TOP_H, hz + HOLE_R);
    if (c == null || l == null || r == null || n == null || f == null) return;
    noStroke();
    fill(30, 22, 18);
    ellipse(c.x, c.y, abs(r.x - l.x), abs(n.y - f.y));
    if (h[i] < 0.05) return;
    PVector head = projW(hx, TOP_H + h[i] * RISE, hz);
    if (head == null) return;
    float d = 2 * MOLE_R * head.z;
    rectMode(CORNER);
    fill(105, 68, 42);                                   // 몸통
    rect(head.x - d * 0.42, head.y, d * 0.84, max(c.y - head.y, 0));
    fill(150, 100, 64);                                  // 머리
    ellipse(head.x, head.y, d, d * 0.95);
    fill(20);
    if (whacked[i]) {                                    // 맞으면 눈이 X
      stroke(20); strokeWeight(max(1, d * 0.05));
      for (int s = -1; s <= 1; s += 2) {
        float ex = head.x + s * d * 0.18, ey = head.y - d * 0.08, k = d * 0.07;
        line(ex - k, ey - k, ex + k, ey + k);
        line(ex - k, ey + k, ex + k, ey - k);
      }
      noStroke();
    } else {
      ellipse(head.x - d * 0.18, head.y - d * 0.08, d * 0.12, d * 0.12);
      ellipse(head.x + d * 0.18, head.y - d * 0.08, d * 0.12, d * 0.12);
    }
    fill(240, 140, 150);                                 // 코
    ellipse(head.x, head.y + d * 0.1, d * 0.2, d * 0.14);
    fill(255);                                           // 앞니
    rect(head.x - d * 0.06, head.y + d * 0.17, d * 0.12, d * 0.1);
  }

  // 기계 뒤에 세운 간판: 제목 + 점수 / 남은 시간
  void drawSign() {
    float sz = z + D / 2 - 0.02, y0 = TOP_H, y1 = TOP_H + 0.6, hw = W / 2 * 0.95;
    PVector a = projW(x - hw, y0, sz), b = projW(x + hw, y0, sz), c = projW(x + hw, y1, sz), d = projW(x - hw, y1, sz);
    PVector t1 = projW(x, TOP_H + 0.43, sz), t2 = projW(x, TOP_H + 0.2, sz);
    if (a == null || b == null || c == null || d == null || t1 == null || t2 == null) return;
    fill(45, 32, 70); stroke(255, 200, 80); strokeWeight(3);
    quad(a.x, a.y, b.x, b.y, c.x, c.y, d.x, d.y);
    String line;
    if (playing) line = "점수 " + score + "   남은 시간 " + ceil(timeLeft()) + "초";
    else if (finished) line = "끝!  점수 " + score;
    else line = "'두더지잡기 시작해줘'";
    noStroke(); textAlign(CENTER, CENTER);
    fill(255, 215, 90); textSize(max(10, 0.13 * t1.z));
    text("두더지잡기", t1.x, t1.y);
    fill(255); textSize(max(9, 0.08 * t2.z));
    text(line, t2.x, t2.y);
  }
}

class ScorePop {
  PVector pos; int life = 40;
  ScorePop(PVector p) { pos = p.copy(); }
}
