// 창문: 벽의 네모칸(정면 벽 포스터 자리)에 다는 양쪽 여닫이 창문
//
//  "창문 설치해줘" / "그 네모칸에 창문 달아줘"  → 정면 벽 네모칸 자리에 창문 (에이전트 op: add_window {wall, pos})
//  "왼쪽 벽에 창문"                              → 옆벽에도 달 수 있음 (벽마다 하나)
//  "창문 열어줘" / "왼쪽 창문만 열어줘" / "창문 닫아줘" / "창문 치워줘"
//                                                → op: open_window / close_window {side: left|right|both}, remove_window
//  손으로 열기: 창문 손잡이(가운데)에 손을 대고 엄지+검지로 집은 채 옆으로 당기면 그 짝이 방 안쪽으로 열림.
//              (마우스 손이면 왼쪽 클릭으로 집기)  놓으면 그 각도에서 멈춤
//  창밖 풍경은 테마에 따라 다름: 기본 = 낮 하늘·구름·언덕, 우주 = 진짜 우주가 보임, 게임방 = 밤 도시 네온
//
// 창문 좌표: 가운데 c (벽 위), R = 방 안에서 벽을 볼 때 오른쪽, IN = 방 안쪽. 왼쪽 짝은 왼쪽 끝 경첩, 오른쪽 짝은 오른쪽 끝 경첩

ArrayList<RoomWindow> windows = new ArrayList<RoomWindow>();
RoomWindow grabbedWindow = null;   // 손으로 잡고 있는 창문

RoomWindow findWindow(String wall) {
  for (RoomWindow w : windows) if (w.wall.equals(wall)) return w;
  return null;
}

float defaultWindowPos(String wall) { return (wall.equals("back") || wall.equals("near")) ? 0 : ROOM_D / 2; }

void placeWindow(String wall, float pos) {
  if (!wall.equals("left") && !wall.equals("right") && !wall.equals("near")) wall = "back";
  RoomWindow old = findWindow(wall);                    // 같은 벽에 있으면 새 자리로
  if (old != null) windows.remove(old);
  windows.add(new RoomWindow(wall, Float.isNaN(pos) ? defaultWindowPos(wall) : pos));
}

// side: "left" / "right" / "both" (빈 값 = both).  wall 이 빈 값이면 모든 창문
void setWindowOpen(String wall, String side, boolean open) {
  for (RoomWindow w : windows) {
    if (wall.length() > 0 && !w.wall.equals(wall)) continue;
    if (!side.equals("right")) w.targetL = open ? w.MAX_OPEN : 0;
    if (!side.equals("left"))  w.targetR = open ? w.MAX_OPEN : 0;
  }
}

// 손으로 창문 열기. 손을 창문이 차지했으면 true (그 프레임엔 공을 집지 않음)
boolean windowHandInteract() {
  if (grabbedWindow != null) {
    if (!hand.visible || !hand.pinch || !windows.contains(grabbedWindow)) { grabbedWindow.grabSide = 0; grabbedWindow = null; return false; }
    grabbedWindow.dragTo(hand.pos);
    hand.wasPinch = hand.pinch;
    return true;
  }
  if (!hand.visible || !hand.pinch || hand.wasPinch || hand.holding != null) return false;
  PVector hc = player.toCamera(hand.pos.x, hand.pos.y, hand.pos.z);
  PVector hs = project(hc);
  if (hs == null) return false;
  float best = 1e9; RoomWindow bw = null; int bside = 0;
  for (RoomWindow w : windows) {
    for (int side = -1; side <= 1; side += 2) {
      PVector hp = w.handlePos(side);
      PVector cc = player.toCamera(hp.x, hp.y, hp.z);
      PVector s = project(cc);
      if (s == null) continue;
      float d = dist(hs.x, hs.y, s.x, s.y), gap = abs(hc.z - cc.z);
      if (d < 0.14 * s.z + 30 && gap < 1.0 && d + gap * 60 < best) { best = d + gap * 60; bw = w; bside = side; }
    }
  }
  if (bw == null) return false;
  grabbedWindow = bw;
  bw.grab(bside, hand.pos);
  hand.wasPinch = hand.pinch;
  return true;
}

class RoomWindow {
  final float W = 2.0, H = 1.2, CY = 1.8;           // 창 크기(m), 가운데 높이 → 포스터 네모칸(가로 2, 높이 1.2~2.4)과 같은 자리
  final float FR = 0.07;                            // 창틀 두께
  final float MAX_OPEN = radians(100);
  String wall;
  float pos;                                        // 벽을 따라 가운데 위치 (뒷벽 = x, 옆벽 = z)
  float angL = 0, angR = 0, targetL = 0, targetR = 0;   // 각 짝이 열린 각도 (0 = 닫힘)
  int grabSide = 0;                                 // -1 왼쪽 짝, 1 오른쪽 짝을 손으로 잡는 중
  float grabOffset = 0;
  PVector c, R, IN, UP = new PVector(0, 1, 0);

  RoomWindow(String wall, float pos) {
    this.wall = wall;
    this.pos = pos;
    c = wallPoint(wall, pos, CY);
    R = wallRight(wall);
    IN = wallInward(wall);
  }

  void update() {                                   // 프롬프트로 열고 닫을 때 부드럽게 (11.2 이징)
    if (grabSide != -1) angL += (targetL - angL) * 0.08;
    if (grabSide != 1)  angR += (targetR - angR) * 0.08;
  }

  PVector hinge(int side) { return PVector.add(c, PVector.mult(R, side * W / 2)); }
  // 짝이 뻗는 방향 (경첩 → 가운데 쪽). 열리면 방 안쪽으로 돈다
  PVector paneDir(int side) {
    float a = side < 0 ? angL : angR;
    return PVector.add(PVector.mult(R, -side * cos(a)), PVector.mult(IN, sin(a)));
  }
  PVector handlePos(int side) {
    return PVector.add(hinge(side), PVector.mult(paneDir(side), W / 2 - 0.1));
  }

  // 손 위치 → 그 짝의 각도: 손이 경첩 쪽으로 갈수록(옆으로 당길수록) 많이 열림
  float angleFromHand(int side, PVector hp) {
    PVector d = PVector.sub(hp, hinge(side));
    float along = d.dot(R) * -side;                 // 경첩에서 가운데 쪽으로 얼마나 떨어졌나
    return acos(constrain(along / (W / 2 - 0.1), cos(MAX_OPEN), 1));
  }
  void grab(int side, PVector hp) {
    grabSide = side;
    grabOffset = (side < 0 ? angL : angR) - angleFromHand(side, hp);
  }
  void dragTo(PVector hp) {
    float a = constrain(angleFromHand(grabSide, hp) + grabOffset, 0, MAX_OPEN);
    if (grabSide < 0) { angL += (a - angL) * 0.5; targetL = angL; }
    else              { angR += (a - angR) * 0.5; targetR = angR; }
  }

  // 창 평면 위의 점: u = 오른쪽(가운데 0), v = 위(가운데 0), out = 벽 바깥쪽으로 들어간 거리
  PVector at(float u, float v, float out) {
    return new PVector(c.x + R.x * u - IN.x * out, c.y + v, c.z + R.z * u - IN.z * out);
  }

  void draw() {
    drawOutside();
    // 바깥 창틀 (위·아래·양옆) + 창턱
    color frameC = theme.equals("game") ? color(60, 30, 90) : theme.equals("space") ? color(150, 160, 185) : color(235, 232, 222);
    color edgeC = theme.equals("game") ? NEON_CYAN : color(90, 90, 100);
    float hw = W / 2 + FR, hh = H / 2 + FR;
    drawOrientedBox(at(0, hh - FR / 2, 0), R, UP, IN, hw, FR / 2, 0.06, frameC, edgeC);
    drawOrientedBox(at(0, -hh + FR / 2, 0), R, UP, IN, hw, FR / 2, 0.06, frameC, edgeC);
    drawOrientedBox(at(-hw + FR / 2, 0, 0), R, UP, IN, FR / 2, hh, 0.06, frameC, edgeC);
    drawOrientedBox(at(hw - FR / 2, 0, 0), R, UP, IN, FR / 2, hh, 0.06, frameC, edgeC);
    drawOrientedBox(PVector.add(at(0, -hh - 0.02, 0), PVector.mult(IN, 0.1)), R, UP, IN, hw + 0.05, 0.025, 0.14, frameC, edgeC);  // 창턱
    // 두 짝: 카메라에서 먼 것부터
    PVector hl = handlePos(-1), hr = handlePos(1);
    float dl = player.toCamera(hl.x, hl.y, hl.z).z, dr = player.toCamera(hr.x, hr.y, hr.z).z;
    if (dl > dr) { drawPane(-1); drawPane(1); } else { drawPane(1); drawPane(-1); }
  }

  // 짝 하나: 얇은 틀 4개 + 반투명 유리 + 손잡이
  void drawPane(int side) {
    PVector h = hinge(side), d = paneDir(side);
    PVector n = new PVector(-d.z, 0, d.x);          // 짝의 두께 방향
    float pw = W / 2, b = 0.045;
    color pc = theme.equals("game") ? color(40, 20, 70) : color(245, 245, 240);
    color ec = theme.equals("game") ? NEON_PINK : color(110, 110, 120);
    PVector mid = PVector.add(h, PVector.mult(d, pw / 2));
    // 유리
    PVector g0 = PVector.add(h, PVector.mult(d, b)), g1 = PVector.add(h, PVector.mult(d, pw - b));
    PVector[] q = { new PVector(g0.x, CY - H / 2 + b, g0.z), new PVector(g1.x, CY - H / 2 + b, g1.z),
                    new PVector(g1.x, CY + H / 2 - b, g1.z), new PVector(g0.x, CY + H / 2 - b, g0.z) };
    PVector[] s = new PVector[4];
    for (int i = 0; i < 4; i++) { s[i] = projW(q[i]); if (s[i] == null) return; }
    noStroke();
    fill(theme.equals("game") ? color(255, 120, 220, 35) : color(170, 215, 255, 45));
    quad(s[0].x, s[0].y, s[1].x, s[1].y, s[2].x, s[2].y, s[3].x, s[3].y);
    // 유리 반사: 비스듬한 흰 줄 두 개
    stroke(255, 255, 255, 90); strokeWeight(3);
    for (float k : new float[] {0.25, 0.42}) {
      PVector a = PVector.lerp(s[0], s[3], k + 0.3), e = PVector.lerp(s[0], s[1], k + 0.15);
      line(a.x, a.y, e.x, e.y);
    }
    noStroke();
    // 틀
    drawOrientedBox(new PVector(mid.x, CY + H / 2 - b / 2, mid.z), d, UP, n, pw / 2, b / 2, 0.025, pc, ec);
    drawOrientedBox(new PVector(mid.x, CY - H / 2 + b / 2, mid.z), d, UP, n, pw / 2, b / 2, 0.025, pc, ec);
    PVector e0 = PVector.add(h, PVector.mult(d, b / 2)), e1 = PVector.add(h, PVector.mult(d, pw - b / 2));
    drawOrientedBox(new PVector(e0.x, CY, e0.z), d, UP, n, b / 2, H / 2, 0.025, pc, ec);
    drawOrientedBox(new PVector(e1.x, CY, e1.z), d, UP, n, b / 2, H / 2, 0.025, pc, ec);
    // 손잡이 (잡고 있으면 노랗게)
    PVector hp = handlePos(side);
    PVector hpIn = PVector.add(hp, PVector.mult(n, n.dot(IN) >= 0 ? 0.04 : -0.04));   // 손잡이는 방 쪽 면에
    boolean held = grabSide == side;
    drawOrientedBox(hpIn, UP, d, n, 0.09, 0.02, 0.02, held ? color(255, 210, 60) : color(160, 160, 170), color(60));
  }

  // 창밖 풍경: 창 구멍 크기의 그림을 벽 바로 뒤에 그림 (우주 테마는 진짜 하늘이 그대로 보이게 안 그림)
  void drawOutside() {
    if (theme.equals("space")) return;
    boolean game = theme.equals("game");
    float out = 0.03, hw = W / 2, hh = H / 2;
    // 하늘: 위에서 아래로 색이 바뀌는 띠 10개
    for (int i = 0; i < 10; i++) {
      float v0 = hh - H * i / 10.0, v1 = hh - H * (i + 1) / 10.0, t = i / 9.0;
      color sky = game ? lerpColor(color(10, 8, 40), color(70, 30, 110), t) : lerpColor(color(90, 160, 240), color(200, 230, 255), t);
      fill(sky); stroke(sky); strokeWeight(1);         // 테두리도 같은 색 → 띠 사이 틈이 안 보임
      if (!quadAt(at(-hw, v0, out), at(hw, v0, out), at(hw, v1, out), at(-hw, v1, out))) return;
    }
    noStroke();
    if (game) {
      // 밤 도시: 달 + 건물 실루엣 + 창문 불빛
      ellipseAt(at(0.55, 0.32, out), 0.14, color(255, 245, 210));
      float[][] bld = { {-1.0, -0.62, 0.1}, {-0.62, -0.42, -0.1}, {-0.42, -0.1, 0.22}, {-0.1, 0.18, -0.05}, {0.18, 0.5, 0.1}, {0.5, 0.75, -0.2}, {0.75, 1.0, 0.05} };
      for (int k = 0; k < bld.length; k++) {
        float[] bb = bld[k];
        fill(18, 12, 34);
        quadAt(at(bb[0], bb[2], out * 0.7), at(bb[1], bb[2], out * 0.7), at(bb[1], -hh, out * 0.7), at(bb[0], -hh, out * 0.7));
        for (float wy = bb[2] - 0.08; wy > -hh + 0.05; wy -= 0.1)
          for (float wx = bb[0] + 0.05; wx < bb[1] - 0.05; wx += 0.09) {
            if (noise(wx * 7, wy * 7) < 0.5) continue;
            fill(noise(wx * 3 + 5, wy * 3) < 0.5 ? color(255, 220, 120) : color(255, 90, 200));
            quadAt(at(wx, wy, out * 0.6), at(wx + 0.035, wy, out * 0.6), at(wx + 0.035, wy - 0.05, out * 0.6), at(wx, wy - 0.05, out * 0.6));
          }
      }
    } else {
      // 낮: 해 + 구름 (천천히 흘러감) + 언덕
      ellipseAt(at(-0.6, 0.3, out), 0.12, color(255, 240, 170));
      float drift = (millis() * 0.00004) % 2.6;
      for (float[] cl : new float[][] { {-0.3, 0.25, 0.16}, {0.5, 0.15, 0.12}, {-1.1, 0.05, 0.1} }) {
        float u = cl[0] + drift;
        if (u > 1.3) u -= 2.6;
        for (int k = -1; k <= 1; k++)
          if (abs(u + k * cl[2]) < hw - cl[2] * 0.8) ellipseAt(at(u + k * cl[2], cl[1] + (k == 0 ? cl[2] * 0.3 : 0), out * 0.8), cl[2] * 0.75, color(255, 255, 255, 230));
      }
      hillsAt(out * 0.6, -0.15, 0.1, color(120, 190, 110));
      hillsAt(out * 0.5, -0.32, 0.08, color(80, 150, 80));
    }
  }

  void hillsAt(float out, float base, float amp, color col) {
    float hw = W / 2, hh = H / 2;
    fill(col); noStroke();
    beginShape();
    for (int i = 0; i <= 20; i++) {
      float u = -hw + W * i / 20.0;
      PVector p = projW(at(u, base + amp * sin(u * 3.1 + base * 10), out));
      if (p == null) { endShape(); return; }
      vertex(p.x, p.y);
    }
    PVector a = projW(at(hw, -hh, out)), b = projW(at(-hw, -hh, out));
    if (a != null && b != null) { vertex(a.x, a.y); vertex(b.x, b.y); }
    endShape(CLOSE);
  }
}

// 3D 사각형 하나 채우기 (점 하나라도 카메라 뒤면 그리지 않음)
boolean quadAt(PVector a, PVector b, PVector c, PVector d) {
  PVector pa = projW(a), pb = projW(b), pc = projW(c), pd = projW(d);
  if (pa == null || pb == null || pc == null || pd == null) return false;
  quad(pa.x, pa.y, pb.x, pb.y, pc.x, pc.y, pd.x, pd.y);
  return true;
}

void ellipseAt(PVector c, float r, color col) {
  PVector p = projW(c);
  if (p == null) return;
  noStroke(); fill(col);
  ellipse(p.x, p.y, r * 2 * p.z, r * 2 * p.z);
}
