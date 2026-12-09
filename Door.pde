// 문 + 옆방: "문 설치해줘" → 벽에 문이 생기고, 열면 그 너머에 옆방이 있어서 걸어 들어갈 수 있다
//
//  "문 설치해줘" / "내 왼쪽에 문 달아줘" / "오른쪽 벽에 문"   → op: add_door {rel | wall, pos}  (방향 없으면 내 앞)
//  "문 열어줘" / "문 닫아줘" / "문 치워줘"                    → op: open_door / close_door / remove_door
//  손으로: 창문처럼 손잡이를 엄지+검지로 집은 채 옆(경첩 쪽)으로 당기면 그만큼 열리고, 반대로 밀면 닫힘. 놓으면 그 각도에서 멈춤
//          (마우스 손: 왼쪽 클릭으로 집기). 테스트용 E 키 = 문 달기 → 다 열기/닫기
//  문은 하나만 (새로 달면 옮겨짐). 문짝은 옆방 쪽으로 열린다
//
//  보이는 방법: 벽은 원래 선만 있고 속이 비어 있어서, 옆방을 그냥 그리면 벽 너머로 다 비친다.
//    그래서 "다른 방 → 내가 있는 방의 벽을 배경색으로 칠하기(문 구멍만 빼고) → 내가 있는 방" 순서로 그린다.
//    → 문이 열려 있으면 문틀 사이로만 옆방이 보인다. 옆방에 들어가면 반대로 문틀 사이로만 원래 방이 보인다
//    (우주 테마는 유리 방이라 벽을 칠하지 않음 → 옆방도 유리 너머로 보임)
//  이동: 원래 방 안, 옆방 안, 그리고 문이 열려 있을 때의 문간(문틀 사이)만 걸어갈 수 있다

Door door = null;
boolean doorGrab = false;               // 손으로 손잡이를 잡고 있는 중

void placeDoor(String wall, float pos) {
  if (!wall.equals("left") && !wall.equals("right") && !wall.equals("near")) wall = "back";
  if (door != null && !playerInMain()) bringPlayerBack();
  door = new Door(wall, pos);
  println("[HandVR] door placed on " + wall + " wall at " + nf(door.pos, 0, 2));
}

void removeDoor() {
  if (door == null) return;
  if (!playerInMain()) bringPlayerBack();
  door = null;
}

void setDoorOpen(boolean open) {
  if (door == null) placeDoor("back", 0);
  door.target = open ? door.MAX_OPEN : 0;
}

// 옆방에 있는데 문이 없어지면 원래 방의 문 앞으로 데려옴
void bringPlayerBack() {
  PVector p = door.onWall(0, 0, 0.8);
  player.x = p.x; player.z = p.z;
}

// ---------------------------------------------------------------- 걸어갈 수 있는 곳
final float BODY = 0.3;                 // 플레이어 몸 반지름 (벽과의 거리)

boolean playerInMain() { return inMain(player.x, player.z, 0); }
boolean inMain(float x, float z, float m) { return x >= -ROOM_W + m && x <= ROOM_W - m && z >= m && z <= ROOM_D - m; }
boolean inNext(float x, float z, float m) {
  return door != null && x >= door.nx0 + m && x <= door.nx1 - m && z >= door.nz0 + m && z <= door.nz1 - m;
}

boolean canStand(float x, float z) {
  if (door != null && door.leafDist(x, z) < LEAF_GAP) return false;   // 문짝(닫혀 있거나 반쯤 열린)에 막힘
  if (inMain(x, z, BODY)) return true;
  if (door == null) return false;
  if (inNext(x, z, BODY)) return true;
  return door.inDoorway(x, z);
}
final float LEAF_GAP = 0.18;            // 문짝과 몸 사이 최소 거리

// Player.update 에서 부름: 갈 수 있으면 가고, 막히면 벽을 따라 미끄러짐
void movePlayer(float nx, float nz) {
  if (!canStand(player.x, player.z)) {                       // 문짝이 몸 쪽으로 왔으면: 갈 수 있는 곳이나 문짝에서 멀어지는 쪽으로만
    boolean away = door != null && door.leafDist(nx, nz) > door.leafDist(player.x, player.z);
    if (canStand(nx, nz) || away) { player.x = nx; player.z = nz; }
    return;
  }
  if (canStand(nx, nz)) { player.x = nx; player.z = nz; return; }
  // 막혔으면: 가려던 방향에서 옆으로 조금씩 비켜 가 보기 (문짝·문틀 모서리를 스치며 지나가게)
  float mx = nx - player.x, mz = nz - player.z, step = sqrt(mx * mx + mz * mz);
  if (step > 1e-5) {
    float px = -mz / step, pz = mx / step;
    for (int k = 1; k <= 4; k++) {
      for (int sg = -1; sg <= 1; sg += 2) {
        float ox = nx + px * sg * step * k * 0.6, oz = nz + pz * sg * step * k * 0.6;
        if (canStand(ox, oz)) { player.x = ox; player.z = oz; return; }
      }
    }
  }
  if (canStand(nx, player.z)) player.x = nx;
  else if (canStand(player.x, nz)) player.z = nz;
}

// ---------------------------------------------------------------- 손으로 열고 닫기 (창문처럼 끌어서)
boolean doorHandInteract() {
  if (doorGrab) {
    if (door == null || !hand.visible || !hand.pinch) { if (door != null) door.grabbed = false; doorGrab = false; return false; }
    door.dragTo(hand.pos);
    hand.wasPinch = hand.pinch;
    return true;
  }
  if (door == null || !hand.visible || !hand.pinch || hand.wasPinch || hand.holding != null) return false;
  PVector hc = player.toCamera(hand.pos.x, hand.pos.y, hand.pos.z);
  PVector hs = project(hc);
  if (hs == null) return false;
  PVector hp = door.handlePos(door.facingSide());              // 내 쪽 면의 손잡이
  PVector cc = player.toCamera(hp.x, hp.y, hp.z);
  PVector s = project(cc);
  if (s == null) return false;
  if (dist(hs.x, hs.y, s.x, s.y) > 0.14 * s.z + 30 || abs(hc.z - cc.z) > 1.0) return false;
  door.grab(hand.pos);
  doorGrab = true;
  hand.wasPinch = hand.pinch;
  println("[HandVR] door handle grabbed");
  return true;
}

// ---------------------------------------------------------------- 문
class Door {
  final float W = 1.0, H = 2.1;                 // 문 구멍 너비·높이 (m)
  final float JAMB = 0.08, THICK = 0.05;        // 문틀 굵기, 문짝 두께
  final float MAX_OPEN = radians(95);
  final float NEXT_W = 6, NEXT_D = 5;           // 옆방: 벽을 따라 6 m, 벽 너머로 5 m
  String wall;
  float pos;                                    // 벽을 따라 문 가운데 (뒷벽·등 뒤 벽 = x, 옆벽 = z)
  float ang = 0, target = 0;                    // 문짝이 열린 각도 (0 = 닫힘)
  boolean grabbed = false;                      // 손으로 잡고 있음 (그동안은 손이 각도를 정함)
  float grabOffset = 0;
  PVector c, R, IN, OUT, UP = new PVector(0, 1, 0);
  float nx0, nx1, nz0, nz1;                     // 옆방 바닥 사각형

  Door(String wall, float pos) {
    this.wall = wall;
    boolean alongX = wall.equals("back") || wall.equals("near");
    float lim = (alongX ? ROOM_W : ROOM_D / 2) - W / 2 - 0.25;
    float mid = alongX ? 0 : ROOM_D / 2;
    this.pos = Float.isNaN(pos) ? mid : constrain(pos, mid - lim, mid + lim);
    c = wallPoint(wall, this.pos, 0);
    c = alongX ? new PVector(c.x, 0, wall.equals("back") ? ROOM_D : 0) : new PVector(wall.equals("left") ? -ROOM_W : ROOM_W, 0, c.z);
    R = wallRight(wall);
    IN = wallInward(wall);
    OUT = PVector.mult(IN, -1);
    // 옆방: 문 가운데에서 벽을 따라 ±3 m, 벽 너머로 5 m
    PVector a = onWall(-NEXT_W / 2, 0, 0), b = onWall(NEXT_W / 2, 0, -NEXT_D);
    nx0 = min(a.x, b.x); nx1 = max(a.x, b.x); nz0 = min(a.z, b.z); nz1 = max(a.z, b.z);
  }

  // 문 자리 기준 점: u = 오른쪽(원래 방에서 볼 때), y = 높이, in = 원래 방 쪽으로 (음수 = 옆방 쪽)
  PVector onWall(float u, float y, float in) {
    return new PVector(c.x + R.x * u + IN.x * in, y, c.z + R.z * u + IN.z * in);
  }

  void update() { if (!grabbed) ang += (target - ang) * 0.07; }

  // 손 위치 → 문짝 각도 (창문과 같은 방식): 손이 경첩 쪽으로 갈수록(옆으로 당길수록) 많이 열림
  float angleFromHand(PVector hp) {
    float along = (hp.x - hinge().x) * R.x + (hp.z - hinge().z) * R.z;
    return acos(constrain(along / (W - 0.12), cos(MAX_OPEN), 1));
  }
  void grab(PVector hp) { grabbed = true; grabOffset = ang - angleFromHand(hp); }
  void dragTo(PVector hp) {
    float a = constrain(angleFromHand(hp) + grabOffset, 0, MAX_OPEN);
    ang += (a - ang) * 0.5;
    target = ang;
  }

  boolean inDoorway(float x, float z) {
    float dx = x - c.x, dz = z - c.z;
    float u = dx * R.x + dz * R.z, d = dx * IN.x + dz * IN.z;
    return abs(u) < W / 2 - 0.12 && abs(d) < BODY + 0.15;
  }

  // 바닥에서 본 문짝(경첩 → 문짝 끝 선분)까지 거리
  float leafDist(float x, float z) {
    PVector h = hinge(), d = leafDir();
    float t = constrain((x - h.x) * d.x + (z - h.z) * d.z, 0, W);
    return dist(x, z, h.x + d.x * t, h.z + d.z * t);
  }

  // 플레이어가 보고 있는 문짝 면: 1 = 옆방 쪽 면, -1 = 원래 방 쪽 면
  int facingSide() {
    PVector m = leafPt(W / 2, 1, 0), n = leafNormal();
    return (player.x - m.x) * n.x + (player.z - m.z) * n.z >= 0 ? 1 : -1;
  }

  PVector hinge() { return onWall(-W / 2, 0, 0); }           // 경첩: 원래 방에서 볼 때 왼쪽
  PVector leafDir() { return PVector.add(PVector.mult(R, cos(ang)), PVector.mult(OUT, sin(ang))); }
  PVector leafNormal() { return PVector.add(PVector.mult(R, -sin(ang)), PVector.mult(OUT, cos(ang))); }  // 문짝 면의 옆방 쪽
  // 손잡이: side = 1 이면 옆방 쪽 면, -1 이면 원래 방 쪽 면
  final float HANDLE_A = W - 0.1, HANDLE_Y = 1.0;   // 손잡이 자리 (경첩에서 거리, 높이)
  PVector handlePos(int side) { return leafPt(HANDLE_A - 0.05, HANDLE_Y, side * (THICK / 2 + 0.055)); }

  // 문짝 (옆방 쪽 단계에서 그림). 가까이 가도 사라지지 않게 면마다 잘라서 칠함 (solidBox)
  void drawLeaf() {
    boolean game = theme.equals("game"), space = theme.equals("space");
    color wood = game ? color(62, 30, 96) : space ? color(168, 176, 194) : color(146, 98, 60);
    PVector ld = leafDir(), ln = leafNormal();
    PVector mid = leafPt(W / 2, H / 2, 0);
    solidBox(mid, ld, UP, ln, W / 2 - 0.006, H / 2 - 0.004, THICK / 2, wood, true);
    int s = facingSide();                               // 보이는 면에만 무늬·손잡이 (반대쪽 면은 문짝에 가려짐)
    float off = s * (THICK / 2 + 0.001);
    // 나뭇결 (기본 테마)
    if (!game && !space) {
      strokeWeight(1);
      for (int i = 0; i < 14; i++) {
        float a0 = 0.04 + i * (W - 0.08) / 13;
        stroke(92, 58, 34, 55 + (i % 3) * 15);
        PVector prev = null;
        for (int k = 0; k <= 12; k++) {
          float y = H * k / 12.0;
          PVector p = leafPt(a0 + 0.012 * sin(k * 1.7 + i * 2.3), y, off);
          if (prev != null) line3D(prev.x, prev.y, prev.z, p.x, p.y, p.z);
          prev = p;
        }
      }
    }
    // 판 두 칸: 움푹한 테두리 → 볼록한 가운데 판 → 위·왼쪽은 밝게, 아래·오른쪽은 어둡게 (빛이 위에서)
    float[][] panels = { {0.15, 1.12, 1.95}, {0.15, 0.17, 0.98} };
    color dark = lerpColor(wood, color(0), 0.32), light = lerpColor(wood, color(255), game ? 0.1 : 0.18);
    for (float[] pn : panels) {
      float a0 = pn[0], a1 = W - pn[0], y0 = pn[1], y1 = pn[2], ins = 0.045;
      noStroke(); fill(dark);
      fillRect3D(leafPt(a0, y0, off), leafPt(a1, y0, off), leafPt(a1, y1, off), leafPt(a0, y1, off));
      fill(lerpColor(wood, color(255), 0.06));
      float o2 = off + s * 0.002;
      fillRect3D(leafPt(a0 + ins, y0 + ins, o2), leafPt(a1 - ins, y0 + ins, o2), leafPt(a1 - ins, y1 - ins, o2), leafPt(a0 + ins, y1 - ins, o2));
      strokeWeight(2);
      float o3 = off + s * 0.003;
      color hiC = game ? NEON_CYAN : light, loC = game ? NEON_PINK : lerpColor(wood, color(0), 0.5);
      stroke(hiC); leafLine(a0 + ins, y1 - ins, a1 - ins, y1 - ins, o3); leafLine(a0 + ins, y0 + ins, a0 + ins, y1 - ins, o3);
      stroke(loC); leafLine(a0 + ins, y0 + ins, a1 - ins, y0 + ins, o3); leafLine(a1 - ins, y0 + ins, a1 - ins, y1 - ins, o3);
    }
    // 손잡이: 둥근 받침 + 경첩 쪽으로 뻗은 레버 + 열쇠 구멍. 잡으면 노랗게, 손이 가까우면 밝게
    PVector hp = handlePos(s);
    boolean near = hand.visible && PVector.dist(hand.pos, hp) < 0.3;
    color metal = grabbed ? color(255, 215, 60) : near ? color(235, 210, 140) : (space ? color(215, 220, 230) : color(196, 166, 92));
    noStroke(); fill(lerpColor(metal, color(0), 0.25));
    fillPoly3D(leafCircle(HANDLE_A, HANDLE_Y, 0.038, off + s * 0.004));
    fill(metal);
    fillPoly3D(leafCircle(HANDLE_A, HANDLE_Y, 0.03, off + s * 0.008));
    solidBox(leafPt(HANDLE_A, HANDLE_Y, off + s * 0.03), ld, UP, ln, 0.012, 0.012, 0.024, metal, false);      // 목
    solidBox(leafPt(HANDLE_A - 0.06, HANDLE_Y, off + s * 0.055), ld, UP, ln, 0.075, 0.013, 0.012, metal, false); // 레버
    fill(30, 24, 20);
    fillPoly3D(leafCircle(HANDLE_A, HANDLE_Y - 0.1, 0.009, off + s * 0.002));                                 // 열쇠 구멍
  }
  void leafLine(float a0, float y0, float a1, float y1, float off) {
    PVector p = leafPt(a0, y0, off), q = leafPt(a1, y1, off);
    line3D(p.x, p.y, p.z, q.x, q.y, q.z);
  }
  PVector[] leafCircle(float a, float y, float r, float off) {
    PVector[] ps = new PVector[16];
    for (int i = 0; i < 16; i++) ps[i] = leafPt(a + cos(TWO_PI * i / 16) * r, y + sin(TWO_PI * i / 16) * r, off);
    return ps;
  }
  // 문짝 위의 점: a = 경첩에서 거리, y = 높이, off = 면에서 떨어진 거리
  PVector leafPt(float a, float y, float off) {
    PVector p = PVector.add(hinge(), PVector.mult(leafDir(), a));
    p.add(PVector.mult(leafNormal(), off));
    p.y = y;
    return p;
  }

  // 문틀: 벽을 꿰뚫는 두 기둥 + 위 가로대, 양쪽 면의 넓은 테두리(몰딩), 바닥 문지방
  void drawFrame() {
    boolean game = theme.equals("game"), space = theme.equals("space");
    color jc = game ? color(40, 20, 62) : space ? color(118, 128, 152) : color(214, 208, 192);
    color cc = game ? color(48, 24, 74) : space ? color(140, 150, 175) : color(236, 232, 220);
    float depth = 0.09;
    for (int sd = -1; sd <= 1; sd += 2)
      solidBox(onWall(sd * (W / 2 + JAMB / 2), H / 2, 0), R, UP, IN, JAMB / 2, H / 2, depth, jc, true);
    solidBox(onWall(0, H + JAMB / 2, 0), R, UP, IN, W / 2 + JAMB, JAMB / 2, depth, jc, true);
    // 몰딩: 양쪽 면 (벽에서 살짝 튀어나옴)
    float CW = 0.09, CT = 0.018;
    for (int f = -1; f <= 1; f += 2) {
      float d = f * (depth + CT / 2);
      for (int sd = -1; sd <= 1; sd += 2)
        solidBox(onWall(sd * (W / 2 + JAMB + CW / 2 - 0.02), (H + JAMB) / 2, d), R, UP, IN, CW / 2, (H + JAMB) / 2, CT / 2, cc, true);
      solidBox(onWall(0, H + JAMB + CW / 2 - 0.02, d), R, UP, IN, W / 2 + JAMB + CW - 0.02, CW / 2, CT / 2, cc, true);
    }
    solidBox(onWall(0, 0.008, 0), R, UP, IN, W / 2, 0.008, depth, lerpColor(jc, color(0), 0.35), true);   // 문지방
    if (game) {                                          // 게임방: 문틀 둘레 네온
      for (int f = -1; f <= 1; f += 2) {
        float d = f * (depth + CT + 0.002), u = W / 2 + JAMB + CW - 0.02, top = H + JAMB + CW - 0.02;
        PVector a = onWall(-u, 0, d), b = onWall(-u, top, d), c2 = onWall(u, top, d), e = onWall(u, 0, d);
        neonLine(a.x, a.y, a.z, b.x, b.y, b.z, NEON_CYAN, 2, 0.9);
        neonLine(b.x, b.y, b.z, c2.x, c2.y, c2.z, NEON_CYAN, 2, 0.9);
        neonLine(c2.x, c2.y, c2.z, e.x, e.y, e.z, NEON_CYAN, 2, 0.9);
      }
    }
  }
}

// ---------------------------------------------------------------- 그리기
// 3D 다각형 채우기. 카메라 뒤로 넘어간 부분은 NEAR 평면에서 잘라냄 (벽처럼 큰 면도 그릴 수 있게)
void fillPoly3D(PVector[] pts) {
  ArrayList<PVector> cam = new ArrayList<PVector>();
  for (PVector p : pts) cam.add(player.toCamera(p.x, p.y, p.z));
  ArrayList<PVector> clipped = new ArrayList<PVector>();
  for (int i = 0; i < cam.size(); i++) {
    PVector a = cam.get(i), b = cam.get((i + 1) % cam.size());
    if (a.z >= NEAR) clipped.add(a);
    if ((a.z >= NEAR) != (b.z >= NEAR)) {
      PVector m = PVector.lerp(a, b, (NEAR - a.z) / (b.z - a.z));
      m.z = NEAR;                                            // 반올림 오차로 NEAR 보다 살짝 작아지지 않게
      clipped.add(m);
    }
  }
  if (clipped.size() < 3) return;
  beginShape();
  for (PVector q : clipped) { PVector s = project(q); if (s != null) vertex(s.x, s.y); }
  endShape(CLOSE);
}

void fillRect3D(PVector a, PVector b, PVector c, PVector d) { fillPoly3D(new PVector[] { a, b, c, d }); }

color backdropColor() { return theme.equals("game") ? color(16, 8, 30) : color(24, 26, 32); }

// 사각형 방(x0..x1, z0..z1)의 네 벽을 배경색으로 칠함. 문이 있는 벽은 문 구멍만 비움
void fillRoomWalls(float x0, float x1, float z0, float z1) {
  if (theme.equals("space")) return;                        // 우주: 유리 벽
  noStroke(); fill(backdropColor());
  float[][] cs = { {x0, z0}, {x1, z0}, {x1, z1}, {x0, z1} };
  for (int i = 0; i < 4; i++) {
    float[] a = cs[i], b = cs[(i + 1) % 4];
    PVector a0 = new PVector(a[0], 0, a[1]), b0 = new PVector(b[0], 0, b[1]);
    PVector a1 = new PVector(a[0], ROOM_H, a[1]), b1 = new PVector(b[0], ROOM_H, b[1]);
    if (door == null || !onSegment(door.c, a0, b0)) { fillRect3D(a0, b0, b1, a1); continue; }
    // 문 구멍을 뺀 세 조각: 문 왼쪽, 문 오른쪽, 문 위
    PVector dl = door.onWall(-door.W / 2, 0, 0), dr = door.onWall(door.W / 2, 0, 0);
    if (PVector.dist(a0, dl) > PVector.dist(a0, dr)) { PVector t = dl; dl = dr; dr = t; }   // dl = a 쪽 문 모서리
    fillRect3D(a0, dl, new PVector(dl.x, ROOM_H, dl.z), a1);
    fillRect3D(dr, b0, b1, new PVector(dr.x, ROOM_H, dr.z));
    fillRect3D(new PVector(dl.x, door.H, dl.z), new PVector(dr.x, door.H, dr.z),
               new PVector(dr.x, ROOM_H, dr.z), new PVector(dl.x, ROOM_H, dl.z));
  }
}

boolean onSegment(PVector p, PVector a, PVector b) {
  float len = PVector.dist(a, b);
  return abs(PVector.dist(a, p) + PVector.dist(p, b) - len) < 0.01;
}

// 옆방: 바닥(살짝 밝은 색) + 격자 + 모서리 선 + 천장 등
void drawNextRoom() {
  Door d = door;
  boolean space = theme.equals("space"), game = theme.equals("game");
  if (!space) {                                             // 바닥: 원래 방과 구별되게 따뜻한 색
    noStroke(); fill(game ? color(30, 14, 46) : color(46, 40, 36));
    fillRect3D(new PVector(d.nx0, 0, d.nz0), new PVector(d.nx1, 0, d.nz0), new PVector(d.nx1, 0, d.nz1), new PVector(d.nx0, 0, d.nz1));
  }
  strokeWeight(1);
  color grid = game ? color(255, 230, 70, 150) : space ? color(50, 70, 130, 170) : color(92, 80, 66);
  stroke(grid);
  for (float x = ceil(d.nx0); x <= d.nx1; x += 1) line3D(x, 0, d.nz0, x, 0, d.nz1);
  for (float z = ceil(d.nz0); z <= d.nz1; z += 1) line3D(d.nx0, 0, z, d.nx1, 0, z);
  stroke(game ? NEON_YELLOW : space ? color(130, 170, 255, 150) : color(150, 130, 110)); strokeWeight(2);
  float[][] cs = { {d.nx0, d.nz0}, {d.nx1, d.nz0}, {d.nx1, d.nz1}, {d.nx0, d.nz1} };
  for (int i = 0; i < 4; i++) {
    float[] a = cs[i], b = cs[(i + 1) % 4];
    line3D(a[0], 0, a[1], a[0], ROOM_H, a[1]);
    line3D(a[0], ROOM_H, a[1], b[0], ROOM_H, b[1]);
    line3D(a[0], 0, a[1], b[0], 0, b[1]);
  }
  // 천장 가운데 둥근 등 (빛 번짐 + 등)
  float cx = (d.nx0 + d.nx1) / 2, cz = (d.nz0 + d.nz1) / 2;
  noStroke();
  for (int k = 3; k >= 0; k--) {
    fill(game ? color(255, 120, 220, 30) : color(255, 225, 160, 30));
    if (k == 0) fill(game ? color(255, 170, 240) : color(255, 240, 200));
    PVector[] ring = new PVector[20];
    float r = k == 0 ? 0.35 : 0.35 + k * 0.35;
    for (int i = 0; i < 20; i++) ring[i] = new PVector(cx + cos(TWO_PI * i / 20) * r, ROOM_H - 0.01, cz + sin(TWO_PI * i / 20) * r);
    fillPoly3D(ring);
  }
}

// draw() 에서 방·물체를 그리기 전에 부름: 다른 방(옆방 또는 원래 방)을 먼저 그리고, 내가 있는 방의 벽을 칠함.
// 원래 방에 있으면 true 를 돌려주고 평소대로 원래 방을 그리면 된다. 옆방에 있으면 false (옆방 그리기는 drawDoorAfter)
boolean drawDoorBefore() {
  if (door == null) return true;
  boolean inMainRoom = playerInMain() || (door.inDoorway(player.x, player.z) && sideOfDoor() > 0);
  if (inMainRoom) {
    if (door.ang > 0.01) drawNextRoom();                    // 문이 조금이라도 열려 있으면 옆방이 보임
    door.drawLeaf();                                        // 열린 문짝은 옆방 쪽에 있으니 벽을 칠하기 전에
    if (door.ang > 0.01) fillRoomWalls(-ROOM_W, ROOM_W, 0, ROOM_D);
    door.drawFrame();
  }
  return inMainRoom;
}

// 옆방에 있을 때: 원래 방을 다 그린 뒤 부름 → 옆방 벽을 칠하고 옆방·문짝·문틀
void drawDoorAfter() {
  fillRoomWalls(door.nx0, door.nx1, door.nz0, door.nz1);
  drawNextRoom();
  door.drawFrame();
  door.drawLeaf();
}

// 플레이어가 문 기준 어느 쪽인가 (+ = 원래 방 쪽)
float sideOfDoor() { return (player.x - door.c.x) * door.IN.x + (player.z - door.c.z) * door.IN.z; }

// 가까이 가도 사라지지 않는 직육면체: 카메라 쪽을 향한 면만 칠함 (볼록해서 순서 정렬이 필요 없음).
// 면 밝기는 위쪽 앞에서 오는 빛 기준. outline = 모서리 선
void solidBox(PVector c, PVector ax, PVector ay, PVector az, float ha, float hb, float hc, color base, boolean outline) {
  PVector[] axes = { ax, ay, az };
  float[] half = { ha, hb, hc };
  PVector eye = player.toWorld(0, 0, 0);
  PVector light = new PVector(0.3, 1, -0.5); light.normalize();
  for (int k = 0; k < 3; k++) {
    for (int sg = -1; sg <= 1; sg += 2) {
      PVector n = PVector.mult(axes[k], sg);
      PVector fc = PVector.add(c, PVector.mult(n, half[k]));
      if (PVector.sub(eye, fc).dot(n) <= 0) continue;          // 뒤쪽 면
      PVector u = axes[(k + 1) % 3], v = axes[(k + 2) % 3];
      float hu = half[(k + 1) % 3], hv = half[(k + 2) % 3];
      PVector[] q = new PVector[4];
      float[][] sgn = { {-1, -1}, {1, -1}, {1, 1}, {-1, 1} };
      for (int i = 0; i < 4; i++) q[i] = PVector.add(fc, PVector.add(PVector.mult(u, sgn[i][0] * hu), PVector.mult(v, sgn[i][1] * hv)));
      float lit = 0.62 + 0.38 * max(n.dot(light), 0);
      fill(red(base) * lit, green(base) * lit, blue(base) * lit);
      if (outline) { stroke(red(base) * 0.45, green(base) * 0.45, blue(base) * 0.45, 160); strokeWeight(1); }
      else noStroke();
      fillPoly3D(q);
    }
  }
}
