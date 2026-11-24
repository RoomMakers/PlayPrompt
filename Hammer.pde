// 망치: 바닥에 놓여 있다가 손으로 집어서 휘두르는 큰 망치 (두더지 잡기 준비 단계)
//
//  바닥의 망치에 손을 대고 주먹을 쥠          → 망치를 집음 (주먹 판단은 Hand.pde 의 updateFist)
//  주먹을 쥔 채로 휘두르기, 손을 펴면           → 그 자리 바닥에 내려놓음
//  손을 빠르게 내리치면 망치가 앞으로 넘어가며 내려찍고, 머리가 공에 닿으면 머리 속도만큼 튕겨냄
//  손이 카메라에서 1.5초 넘게 사라지면 망치를 떨어뜨림
//
// 휘두르기 구조 (FinalProject/HandVR 의 Hammer.pde 를 2배 크기로 옮김)
//  - 손잡이 방향 dir = 위쪽(up)에서 앞쪽(fwd)으로 swing 각도만큼 기울인 방향
//  - swing 각도는 손의 "위아래 속도"로 정한다: 빨리 내리면 105도까지 넘어감, 들어 올리면 다시 세워짐
//  - 망치 머리 = 손잡이 끝의 직육면체, 때리는 면은 손잡이와 직각(swing 평면 안)

class Hammer {
  // 크기 (이전 망치의 2배)
  final float HANDLE_LEN = 0.68;     // 손 → 머리 중심 (m)
  final float HANDLE_TAIL = 0.14;    // 주먹 아래로 튀어나온 손잡이 끝
  final float HANDLE_W = 0.064;      // 손잡이 굵기
  final float HEAD_LONG = 0.24;      // 머리 반 길이 (때리는 방향)
  final float HEAD_SIDE = 0.11;      // 머리 반 굵기
  final float HIT_R = 0.22;          // 맞았다고 보는 머리 반경
  final float REST = radians(25);    // 가만히 들고 있을 때 앞으로 살짝 기울어진 각도
  final float SWING_MAX = radians(105);
  final float GRAB_PX = 70;          // 화면에서 손이 손잡이에 이만큼(px) 가까우면 집을 수 있음
  final float GRAB_DEPTH = 1.2;      // 앞뒤 거리 허용 (웹캠 하나라 깊이가 부정확해서 넉넉하게)

  boolean held = false;
  int heldAt = 0;                    // 집은 시각 (집자마자 pinch 가 떨려서 바로 놓치지 않게)
  int lostAt = -1;                   // 손이 사라진 시각

  // 바닥에 놓였을 때
  PVector grip = new PVector();      // 손잡이 쥐는 곳 (y = 떨어지는 중 높이, 바닥이면 0)
  PVector lieDir = new PVector(1, 0, 0);   // 바닥에 누운 방향 (손잡이 → 머리), 수평
  float fallV = 0;

  // 들고 있을 때
  float swing = REST;                // 지금 기울기
  PVector head = new PVector();      // 머리 중심 (월드)
  PVector prevHead = new PVector();
  PVector headVel = new PVector();
  PVector dir = new PVector(), face = new PVector(), side = new PVector();
  boolean ready = false;
  int[] cool = new int[0];           // 공마다 연속으로 여러 번 맞지 않게 (프레임 수)
  ArrayList<HitSpark> sparks = new ArrayList<HitSpark>();
  int hits = 0;

  // 처음 자리: 시작 시점에서 화면 아래쪽 바닥에 가로로 누워 있음
  void reset() {
    held = false;
    ready = false;
    grip.set(-0.15, 0, 3.15);
    lieDir.set(1, 0, 0);
    fallV = 0;
    sparks.clear();
    hits = 0;
  }

  // ---------------------------------------------------------------- 바닥에 있을 때

  // 바닥에 누운 망치의 손잡이 위 점들 (꼬리, 쥐는 곳, 가운데, 머리 쪽)
  PVector[] handlePoints() {
    PVector[] p = new PVector[4];
    float[] t = { -HANDLE_TAIL, 0, HANDLE_LEN * 0.5, HANDLE_LEN };
    for (int i = 0; i < 4; i++) {
      p[i] = PVector.add(grip, PVector.mult(lieDir, t[i]));
      p[i].y = grip.y + HEAD_SIDE * 0.6;
    }
    return p;
  }

  // 손이 바닥의 망치 손잡이와 화면상 겹치고, 앞뒤 거리도 비슷하면 집을 수 있음
  boolean canGrab() {
    if (held || !hand.visible || grip.y > groundAt(grip.x, grip.z) + 0.01) return false;
    PVector hc = player.toCamera(hand.pos.x, hand.pos.y, hand.pos.z);
    PVector hs = project(hc);
    if (hs == null) return false;
    for (PVector p : handlePoints()) {
      PVector pc = player.toCamera(p.x, p.y, p.z);
      PVector ps = project(pc);
      if (ps == null) continue;
      if (dist(hs.x, hs.y, ps.x, ps.y) < GRAB_PX + hand.HAND_R * hs.z && abs(hc.z - pc.z) < GRAB_DEPTH) return true;
    }
    return false;
  }

  void pickUp() {
    held = true;
    heldAt = millis();
    lostAt = -1;
    ready = false;
    swing = REST;
    println("[HandVR] hammer picked up");
  }

  // 지금 손 아래 바닥으로 떨어뜨림. 내 시선과 직각 방향으로 눕는다
  void drop() {
    held = false;
    ready = false;
    PVector at = hand.visible ? hand.pos : head;
    grip.set(at.x, max(at.y - HEAD_SIDE, 0), at.z);
    lieDir.set(cos(player.yaw), 0, -sin(player.yaw));     // 플레이어의 오른쪽 방향
    float margin = HANDLE_LEN + HEAD_LONG;
    grip.x = constrain(grip.x, -ROOM_W + margin, ROOM_W - margin);
    grip.z = constrain(grip.z, margin, ROOM_D - margin);
    fallV = 0;
    println("[HandVR] hammer dropped at x=" + nf(grip.x, 0, 2) + " z=" + nf(grip.z, 0, 2) + "  (hits " + hits + ")");
  }

  // 손을 펴면 내려놓기 (집은 직후 0.4초는 무시. 손이 안 보일 땐 update() 의 1.5초 규칙을 따름)
  boolean wantsDrop() {
    return held && hand.visible && !hand.fist && millis() - heldAt > 400;
  }

  // 떨어지는 중이면 중력으로 바닥까지 (두더지 기계 위면 기계 윗면까지)
  void updateFloor(float dt) {
    float g = groundAt(grip.x, grip.z);
    if (held || grip.y <= g) return;
    fallV += gravity * dt;
    grip.y = max(grip.y - fallV * dt, g);
    if (grip.y == g) fallV = 0;
  }

  // ---------------------------------------------------------------- 들고 있을 때

  void update(float dt) {
    if (!held) return;
    if (!hand.visible) {                       // 손이 잠깐 안 보이면 기다리고, 오래 안 보이면 떨어뜨림
      if (lostAt < 0) lostAt = millis();
      if (millis() - lostAt > 1500) drop();
      ready = false;
      return;
    }
    lostAt = -1;
    PVector o = player.toWorld(0, 0, 0);
    PVector up = player.toWorld(0, 1, 0); up.sub(o); up.normalize();
    PVector fwd = player.toWorld(0, 0, 1); fwd.sub(o); fwd.normalize();
    side = player.toWorld(1, 0, 0); side.sub(o); side.normalize();

    // 손의 위아래 속도 → 목표 기울기 (내리칠수록 앞으로 넘어감)
    float vUp = hand.vel.dot(up);
    float target = REST;
    if (vUp < -0.6) target = map(constrain(-vUp, 0.6, 3.0), 0.6, 3.0, radians(60), SWING_MAX);
    if (vUp > 0.8)  target = radians(5);              // 들어 올리는 중 = 망치를 세움
    float ease = target > swing ? 0.45 : 0.18;         // 내려칠 땐 빠르게, 돌아올 땐 천천히
    swing += (target - swing) * ease;

    dir = PVector.add(PVector.mult(up, cos(swing)), PVector.mult(fwd, sin(swing)));
    face = PVector.sub(PVector.mult(fwd, cos(swing)), PVector.mult(up, sin(swing)));   // 손잡이와 직각
    prevHead.set(head);
    head = PVector.add(hand.pos, PVector.mult(dir, HANDLE_LEN));
    head.y = max(head.y, groundAt(head.x, head.z) + HEAD_SIDE);   // 머리가 바닥·두더지 기계를 뚫고 들어가지 않게
    if (!ready) { prevHead.set(head); ready = true; }
    headVel = PVector.sub(head, prevHead).div(max(dt, 1e-3));
  }

  // 머리가 공에 닿으면 튕겨내기
  void hit(ArrayList<Ball> list) {
    if (cool.length != list.size()) cool = new int[list.size()];
    for (int i = 0; i < cool.length; i++) if (cool[i] > 0) cool[i]--;
    if (!held || !ready) return;
    float speed = headVel.mag();
    for (int i = 0; i < list.size(); i++) {
      Ball b = list.get(i);
      if (b.held || cool[i] > 0) continue;
      PVector d = PVector.sub(b.pos, head);
      float dist = d.mag(), minD = b.r + HIT_R;
      if (dist >= minD || dist < 1e-4) continue;
      d.div(dist);
      b.pos.add(PVector.mult(d, minD - dist));          // 겹친 만큼 밀어내기
      if (speed < 0.7) continue;                        // 살살 닿으면 밀기만 하고 "때림"은 아님
      b.target = null;                                  // 에이전트가 옮기던 중이어도 맞으면 날아감
      if (!b.userMoved) { b.grabPos = b.pos.copy(); b.userMoved = true; }
      PVector v = PVector.mult(headVel, 0.9);
      v.add(PVector.mult(d, max(headVel.dot(d), 0) * 0.6));
      if (v.y < 0) v.y = -v.y * 0.7;                    // 위에서 내리찍으면 바닥에 맞고 튀어 오름
      b.vel.set(v);
      cool[i] = 12;
      hits++;
      println("[HandVR] hammer hit " + b.id + "  speed " + nf(speed, 0, 2) + "  (hits " + hits + ")");
      sparks.add(new HitSpark(PVector.add(head, PVector.mult(face, HEAD_LONG)), speed));
    }
  }

  // ---------------------------------------------------------------- 그리기

  // 깊이 정렬에 쓸 대표 위치 (머리)
  PVector center() {
    if (held && ready) return head;
    return PVector.add(grip, PVector.mult(lieDir, HANDLE_LEN));
  }

  void draw() {
    if (held) { if (ready && hand.visible) drawHeld(); }
    else drawLying();
  }

  void drawHeld() {
    PVector tail = PVector.sub(hand.pos, PVector.mult(dir, HANDLE_TAIL));
    drawHandle(tail, head);
    drawOrientedBox(head, face, dir, side, HEAD_LONG, HEAD_SIDE, HEAD_SIDE,
                    color(150, 156, 170), color(60, 64, 76));
  }

  void drawLying() {
    PVector h = PVector.add(grip, PVector.mult(lieDir, HANDLE_LEN));
    h.y = grip.y + HEAD_SIDE;
    PVector tail = PVector.add(grip, PVector.mult(lieDir, -HANDLE_TAIL));
    tail.y = grip.y + HANDLE_W / 2;
    drawHandle(tail, h);
    PVector across = new PVector(-lieDir.z, 0, lieDir.x);   // 바닥 위에서 손잡이와 직각
    PVector upAxis = new PVector(0, 1, 0);
    boolean hot = canGrab();                                  // 손이 닿으면 밝게 = 집을 수 있음
    drawOrientedBox(h, across, lieDir, upAxis, HEAD_LONG, HEAD_SIDE, HEAD_SIDE,
                    hot ? color(215, 220, 235) : color(150, 156, 170),
                    hot ? color(255, 230, 120) : color(60, 64, 76));
  }

  // 나무 손잡이: 두 점을 잇는 굵은 선 (멀수록 가늘게)
  void drawHandle(PVector from, PVector to) {
    PVector a = project(player.toCamera(from.x, from.y, from.z));
    PVector b = project(player.toCamera(to.x, to.y, to.z));
    if (a == null || b == null) return;
    float w = HANDLE_W * (a.z + b.z) / 2;
    strokeCap(ROUND);
    stroke(70, 40, 20); strokeWeight(w + 4);
    line(a.x, a.y, b.x, b.y);
    stroke(170, 110, 60); strokeWeight(w);
    line(a.x, a.y, b.x, b.y);
    stroke(215, 160, 100, 160); strokeWeight(w * 0.3);
    line(a.x - w * 0.15, a.y - w * 0.15, b.x - w * 0.15, b.y - w * 0.15);
  }

  void drawShadow() {
    noStroke();
    PVector c = center();
    float r = held ? HEAD_LONG : HANDLE_LEN * 0.6;
    PVector s = project(player.toCamera(c.x, 0.001, c.z));
    if (s == null) return;
    float fade = constrain(1 - c.y / 2.5, 0.15, 1);
    fill(0, 0, 0, 90 * fade);
    ellipse(s.x, s.y, 2 * r * s.z, 2 * r * s.z * 0.35);
  }

  void drawSparks() {
    for (int i = sparks.size() - 1; i >= 0; i--) {
      HitSpark s = sparks.get(i);
      s.life--;
      if (s.life <= 0) { sparks.remove(i); continue; }
      PVector p = project(player.toCamera(s.pos.x, s.pos.y, s.pos.z));
      if (p == null) continue;
      float t = 1 - s.life / 18.0;                       // 0 → 1
      float r = (0.16 + t * 0.7) * p.z * min(s.power / 3, 1.5);
      noFill();
      stroke(255, 240, 150, 255 * (1 - t)); strokeWeight(4 * (1 - t) + 1);
      ellipse(p.x, p.y, r, r * 0.6);
      for (int k = 0; k < 8; k++) {                       // 사방으로 튀는 선
        float ang = TWO_PI * k / 8 + s.spin;
        float r1 = r * 0.35, r2 = r * 0.6;
        line(p.x + cos(ang) * r1, p.y + sin(ang) * r1 * 0.6, p.x + cos(ang) * r2, p.y + sin(ang) * r2 * 0.6);
      }
    }
  }
}

class HitSpark {
  PVector pos; float power, spin; int life = 18;
  HitSpark(PVector p, float power) { pos = p.copy(); this.power = power; spin = random(TWO_PI); }
}

// 방향이 있는 직육면체: 가운데 c, 세 축 (ax, ay, az) 과 반 길이 (ha, hb, hc)
// 꼭짓점 8개를 투영해서 먼 면부터 칠한다. 면이 향하는 방향에 따라 밝기를 다르게.
void drawOrientedBox(PVector c, PVector ax, PVector ay, PVector az, float ha, float hb, float hc, color base, color edge) {
  PVector[] w = new PVector[8], cam = new PVector[8], s = new PVector[8];
  for (int i = 0; i < 8; i++) {
    float sa = (i & 1) == 0 ? -ha : ha, sb = (i & 2) == 0 ? -hb : hb, sc = (i & 4) == 0 ? -hc : hc;
    w[i] = PVector.add(c, PVector.mult(ax, sa));
    w[i].add(PVector.mult(ay, sb));
    w[i].add(PVector.mult(az, sc));
    cam[i] = player.toCamera(w[i].x, w[i].y, w[i].z);
    s[i] = project(cam[i]);
    if (s[i] == null) return;
  }
  int[][] faces = { {0, 2, 6, 4}, {1, 3, 7, 5}, {0, 1, 5, 4}, {2, 3, 7, 6}, {0, 1, 3, 2}, {4, 5, 7, 6} };
  float[] depth = new float[6];
  int[] order = { 0, 1, 2, 3, 4, 5 };
  for (int f = 0; f < 6; f++) for (int k = 0; k < 4; k++) depth[f] += cam[faces[f][k]].z;
  for (int i = 1; i < 6; i++) {
    for (int j = i; j > 0 && depth[order[j]] > depth[order[j - 1]]; j--) {
      int t = order[j]; order[j] = order[j - 1]; order[j - 1] = t;
    }
  }
  // 빛은 위쪽 앞에서 온다고 보고, 면의 바깥 방향(월드)으로 밝기 결정
  PVector light = new PVector(0.3, 1, -0.5); light.normalize();
  stroke(edge); strokeWeight(1.5);
  for (int i = 0; i < 6; i++) {
    int f = order[i];
    PVector center = new PVector();
    for (int k = 0; k < 4; k++) center.add(w[faces[f][k]]);
    center.div(4);
    PVector n = PVector.sub(center, c); n.normalize();
    float lit = 0.45 + 0.55 * max(n.dot(light), 0);
    fill(red(base) * lit, green(base) * lit, blue(base) * lit);
    quad(s[faces[f][0]].x, s[faces[f][0]].y, s[faces[f][1]].x, s[faces[f][1]].y,
         s[faces[f][2]].x, s[faces[f][2]].y, s[faces[f][3]].x, s[faces[f][3]].y);
  }
}
