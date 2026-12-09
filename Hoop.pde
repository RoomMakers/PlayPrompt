// 농구대: 에이전트가 만든다 (add_hoop). 받침대·기둥·투명 백보드·주황 림·그물.
// 공은 림/백보드/기둥/받침대에 부딪히고, 림을 위에서 아래로 통과하면 골로 센다.
// 좌표: (x, z) = 기둥이 서 있는 자리. 백보드와 림은 기둥에서 (fx, fz) 쪽(방 안쪽)으로 나와 있다.
//  기본은 (0, -1) = 처음 서 있는 플레이어 쪽. 벽에 붙여 세우면 그 벽을 등지고 방 안쪽을 본다 (네 방향만: 상자 충돌이 축에 맞도록)
//  농구대 자기 좌표: u = 백보드를 따라 옆으로, w = 기둥에서 방 안쪽으로 (m)

int goalAt = -100000;
String goalText = "";
String shotFeedback = "";        // 빗나간 슛이 어디로 갔는지 (짧다 / 길다 / 왼쪽 / 오른쪽)
int shotFeedbackAt = -100000;

class Hoop {
  float x, z;
  // 농구공(반지름 0.18)이 잘 보이도록 실제보다 1.5배 크게. 공:림 비율은 진짜 농구와 같다
  final float RIM_Y = 2.3, RIM_R = 0.34, TUBE = 0.016;          // 림 높이·반지름·굵기
  final float BOARD_W = 1.5, BOARD_H = 0.95, BOARD_BOTTOM = 2.1, BOARD_T = 0.03;
  final float POLE_TOP = 2.7, POLE_R = 0.05, BASE_H = 0.22;
  final float NET_DEPTH = 0.55, NET_BOTTOM_R = 0.2;
  final int NET_N = 12, NET_LEVELS = 4;
  int score = 0;
  float swing = 0;                                               // 그물 출렁임 (0..1)

  float fx = 0, fz = -1;                                        // 림이 나온 쪽 (방 안쪽) 방향
  final float BOARD_W_AT = 0.22;                                 // 기둥에서 백보드 앞면까지

  Hoop(float x, float z) { this.x = x; this.z = z; }
  Hoop(float x, float z, float fx, float fz) { this.x = x; this.z = z; this.fx = fx; this.fz = fz; }

  // 자기 좌표 (u, w) → 월드 x, z. 오른쪽 = (-fz, fx)
  float wX(float u, float w) { return x - u * fz + w * fx; }
  float wZ(float u, float w) { return z + u * fx + w * fz; }
  float rimW()  { return BOARD_W_AT + 0.06 + RIM_R; }
  float rimX()  { return wX(0, rimW()); }               // 림 중심
  float rimZ()  { return wZ(0, rimW()); }
  PVector boardCenter() { return new PVector(wX(0, BOARD_W_AT), BOARD_BOTTOM + BOARD_H / 2, wZ(0, BOARD_W_AT)); }
  // 등지고 있는 벽 (기둥이 그 벽에서 1.5 m 안이면). 아니면 ""
  String wall() {
    if (fz < -0.5 && z > ROOM_D - 1.5) return "back";
    if (fz >  0.5 && z < 1.5) return "near";
    if (fx >  0.5 && x < -ROOM_W + 1.5) return "left";
    if (fx < -0.5 && x >  ROOM_W - 1.5) return "right";
    return "";
  }

  void update() { swing *= 0.94; }

  void collide(Ball b) {
    // 1) 림: 가는 고리 위에서 공 중심에 가장 가까운 점과 충돌
    float dx = b.pos.x - rimX(), dz = b.pos.z - rimZ();
    float hd = sqrt(dx * dx + dz * dz);
    float ux = hd > 1e-4 ? dx / hd : 1, uz = hd > 1e-4 ? dz / hd : 0;
    float rimBounce = b.omega.mag() > 15 ? 0.3 : 0.6;               // 스냅으로 백스핀이 걸린 공은 림에서 부드럽게 튐
    if (bounceOff(b, rimX() + ux * RIM_R, RIM_Y, rimZ() + uz * RIM_R, TUBE, rimBounce)) swing = max(swing, 0.5);
    // 2) 백보드  3) 기둥  4) 받침대
    bounceLocalBox(b, -BOARD_W / 2, BOARD_W / 2, BOARD_BOTTOM, BOARD_BOTTOM + BOARD_H, BOARD_W_AT - BOARD_T, BOARD_W_AT, 0.7);
    bounceOff(b, x, constrain(b.pos.y, 0, POLE_TOP), z, POLE_R, 0.5);
    bounceLocalBox(b, -0.3, 0.3, 0, BASE_H, -0.6, 0.15, 0.4);
    // 5) 그물: 림 아래 원뿔 안에서는 공이 느려지고 가운데로 모인다
    float depth = RIM_Y - b.pos.y;
    if (depth > 0 && depth < NET_DEPTH + b.r) {
      float netR = lerp(RIM_R, NET_BOTTOM_R, constrain(depth / NET_DEPTH, 0, 1));
      if (hd < netR) {
        b.vel.x *= 0.9; b.vel.z *= 0.9;
        if (b.vel.y < 0) b.vel.y *= 0.96;
        float over = hd + b.r * 0.6 - netR;
        if (over > 0 && hd > 1e-4) { b.pos.x -= ux * over * 0.3; b.pos.z -= uz * over * 0.3; }
        swing = max(swing, min(1, b.vel.mag() * 0.25));
      }
    }
  }

  // 점(굵기 rad)과 공의 충돌. 부딪혔으면 true
  boolean bounceOff(Ball b, float px, float py, float pz, float rad, float restitution) {
    float ddx = b.pos.x - px, ddy = b.pos.y - py, ddz = b.pos.z - pz;
    float d = sqrt(ddx * ddx + ddy * ddy + ddz * ddz);
    float minD = b.r + rad;
    if (d >= minD || d < 1e-5) return false;
    float nx = ddx / d, ny = ddy / d, nz = ddz / d;
    b.pos.x += nx * (minD - d); b.pos.y += ny * (minD - d); b.pos.z += nz * (minD - d);
    float vn = b.vel.x * nx + b.vel.y * ny + b.vel.z * nz;
    if (vn < 0) {
      float k = 1 + restitution;
      b.vel.x -= k * vn * nx; b.vel.y -= k * vn * ny; b.vel.z -= k * vn * nz;
    }
    return true;
  }

  // 자기 좌표로 준 상자 → 월드 상자 (네 방향만 쓰므로 축에 맞는 상자 그대로)
  void bounceLocalBox(Ball b, float u0, float u1, float y0, float y1, float w0, float w1, float restitution) {
    float ax = wX(u0, w0), bx = wX(u1, w1), az = wZ(u0, w0), bz = wZ(u1, w1);
    bounceBox(b, min(ax, bx), max(ax, bx), y0, y1, min(az, bz), max(az, bz), restitution);
  }

  // 직육면체와 공의 충돌
  void bounceBox(Ball b, float x0, float x1, float y0, float y1, float z0, float z1, float restitution) {
    float cx = constrain(b.pos.x, x0, x1), cy = constrain(b.pos.y, y0, y1), cz = constrain(b.pos.z, z0, z1);
    if (cx != b.pos.x || cy != b.pos.y || cz != b.pos.z) { bounceOff(b, cx, cy, cz, 0, restitution); return; }
    // 공 중심이 안으로 들어옴 → 가장 가까운 면 밖으로 밀어냄
    float[] gap = { b.pos.x - x0, x1 - b.pos.x, b.pos.y - y0, y1 - b.pos.y, b.pos.z - z0, z1 - b.pos.z };
    int m = 0;
    for (int i = 1; i < 6; i++) if (gap[i] < gap[m]) m = i;
    if (m == 0) { b.pos.x = x0 - b.r; b.vel.x = -abs(b.vel.x) * restitution; }
    if (m == 1) { b.pos.x = x1 + b.r; b.vel.x =  abs(b.vel.x) * restitution; }
    if (m == 2) { b.pos.y = y0 - b.r; b.vel.y = -abs(b.vel.y) * restitution; }
    if (m == 3) { b.pos.y = y1 + b.r; b.vel.y =  abs(b.vel.y) * restitution; }
    if (m == 4) { b.pos.z = z0 - b.r; b.vel.z = -abs(b.vel.z) * restitution; }
    if (m == 5) { b.pos.z = z1 + b.r; b.vel.z =  abs(b.vel.z) * restitution; }
  }

  // 공이 지난 프레임엔 림 위, 지금은 림 아래이고 림 안쪽을 지났으면 골
  void checkScore(Ball b, float prevY) {
    if (prevY < RIM_Y || b.pos.y >= RIM_Y) return;
    if (dist(b.pos.x, b.pos.z, rimX(), rimZ()) > RIM_R - b.r * 0.3) return;
    score++;
    goals++;
    if (b.shotActive) { streak++; bestStreak = max(bestStreak, streak); }
    b.feedbackDone = true;
    b.shotActive = false;
    swing = 1;
    goalAt = millis();
    goalText = "골인!  " + goals + "골";
    agent.say("AI", "골인! 지금까지 " + goals + "골" + (streak > 1 ? "  (" + streak + "연속)" : ""));
  }

  // from 에서 던져서 림 한가운데로 떨어지는 속도 (error = 무작위 오차 비율)
  PVector shotVelocity(PVector from, float error) {
    float dx = rimX() - from.x, dy = RIM_Y + 0.03 - from.y, dz = rimZ() - from.z;
    float dh = sqrt(dx * dx + dz * dz);
    float g = max(gravity, 0.5);
    float T = max(0.55 + 0.11 * dh, sqrt(2 * max(dy, 0.05) / g) * 1.3);   // 림에 내려오면서 들어가도록 충분히 높게
    float vy = (dy + 0.5 * g * T * T) / T;
    float vyMax = sqrt(2 * g * max(ROOM_H - 0.25 - from.y, 0.1));        // 천장에 닿지 않는 최대 세기
    if (vy > vyMax && vyMax * vyMax > 2 * g * dy) {
      vy = vyMax;
      T = (vy + sqrt(vy * vy - 2 * g * dy)) / g;                          // 같은 높이로 던져 내려오면서 림에 닿는 시간
    }
    PVector v = new PVector(dx / T, vy, dz / T);
    v.y += 0.5 * gravity * min(1.0 / frameRate, 1.0 / 20);                // 프레임 단위 적분 오차 보정
    if (error > 0) { v.x *= 1 + random(-error, error); v.y *= 1 + random(-error, error); v.z *= 1 + random(-error, error); }
    return v;
  }
}

// 슛하는 순간, 아무것에도 안 부딪힌다면 공이 림 높이를 지날 자리를 계산해서 "빗나가면 뭐라고 할지" 정해 둔다.
// (림·백보드에 맞고 튄 뒤의 위치로 판단하면 길게 쏜 공이 튕겨 나와 "짧아요" 가 되는 문제가 있어서)
String predictMiss(Ball b, Hoop h) {
  float g = max(gravity, 0.01), dy = h.RIM_Y - b.pos.y, vy = b.vel.y;
  float disc = vy * vy - 2 * g * dy;
  if (disc < 0) return "짧아요 - 림 높이까지 못 갔어요. 더 세게";
  float t = (vy + sqrt(disc)) / g;                                 // 내려오면서 림 높이를 지나는 시간
  float px = b.pos.x + b.vel.x * t, pz = b.pos.z + b.vel.z * t;
  float dx = h.rimX() - player.x, dz = h.rimZ() - player.z, len = max(sqrt(dx * dx + dz * dz), 0.01);
  dx /= len; dz /= len;                                            // 플레이어 → 림 방향
  float ox = px - h.rimX(), oz = pz - h.rimZ();
  float along = ox * dx + oz * dz, side = ox * dz - oz * dx;       // 앞뒤로 / 옆으로 얼마나 벗어나나
  boolean sideMiss = abs(side) > h.RIM_R * 0.7;                    // 옆으로 이만큼 벗어나면 세기와 상관없이 안 들어감 → 방향부터
  if (!sideMiss || abs(along) > abs(side) * 2.5) return along < 0 ? "짧아요 - 조금 더 세게" : "길어요 - 조금 더 약하게";
  return side > 0 ? "오른쪽으로 빗나갔어요 - 십자선을 조금 왼쪽으로" : "왼쪽으로 빗나갔어요 - 십자선을 조금 오른쪽으로";
}

Hoop nearestHoop(PVector p) {
  Hoop best = null; float bd = 1e9;
  for (Hoop h : hoops) { float d = dist(p.x, p.z, h.rimX(), h.rimZ()); if (d < bd) { bd = d; best = h; } }
  return best;
}

// ------------------------------------------------------------------ 그리기
float pxPerM(float wx, float wy, float wz) { return F() / max(player.toCamera(wx, wy, wz).z, 0.3); }

boolean behindAxis(float wx, float wy, float wz, float cx, float cz) {
  return player.toCamera(wx, wy, wz).z > player.toCamera(cx, wy, cz).z;
}

// 받침대 + 기둥 + 팔 + 백보드
void drawHoopStructure(Hoop h) {
  PVector bc = h.boardCenter();
  boolean front = (player.x - bc.x) * h.fx + (player.z - bc.z) * h.fz > 0;    // 백보드 앞(림 쪽)에 서 있음
  float bx0 = h.wX(-0.3, -0.6), bx1 = h.wX(0.3, 0.15), bz0 = h.wZ(-0.3, -0.6), bz1 = h.wZ(0.3, 0.15);
  drawCuboid(min(bx0, bx1), max(bx0, bx1), h.BASE_H, min(bz0, bz1), max(bz0, bz1), 48, 50, 56);
  if (!front) drawBoard(h);
  strokeCap(SQUARE);
  stroke(30, 31, 35);
  strokeWeight(max(1, 0.025 * pxPerM(h.x, 0.5, h.z)));                     // 비스듬한 지지대
  line3D(h.x, 0.75, h.z, h.wX(-0.22, -0.5), h.BASE_H, h.wZ(-0.22, -0.5));
  line3D(h.x, 0.75, h.z, h.wX(0.22, -0.5), h.BASE_H, h.wZ(0.22, -0.5));
  strokeWeight(max(2, 2 * h.POLE_R * pxPerM(h.x, 1.2, h.z)));              // 기둥
  line3D(h.x, h.BASE_H, h.z, h.x, h.POLE_TOP, h.z);
  stroke(70, 72, 78); strokeWeight(max(1, 0.012 * pxPerM(h.x, 1.2, h.z)));  // 기둥 이음새
  for (float y = 0.9; y < h.POLE_TOP; y += 0.55)
    line3D(h.wX(-h.POLE_R, 0), y, h.wZ(-h.POLE_R, 0), h.wX(h.POLE_R, 0), y, h.wZ(h.POLE_R, 0));
  stroke(30, 31, 35); strokeWeight(max(1.5, 0.04 * pxPerM(h.x, 2.4, h.z))); // 백보드를 잡는 팔
  float aw = h.BOARD_W_AT - h.BOARD_T;
  line3D(h.x, h.POLE_TOP - 0.05, h.z, h.wX(0, aw), h.POLE_TOP - 0.05, h.wZ(0, aw));
  line3D(h.x, h.BOARD_BOTTOM + 0.15, h.z, h.wX(0, aw), h.BOARD_BOTTOM + 0.15, h.wZ(0, aw));
  strokeCap(ROUND);
  if (front) drawBoard(h);
}

// 투명 백보드: 반투명 판 + 검은 테두리 + 흰 안쪽 사각형 + 조명 반사
void drawBoard(Hoop h) {
  float u0 = -h.BOARD_W / 2, u1 = h.BOARD_W / 2, y0 = h.BOARD_BOTTOM, y1 = y0 + h.BOARD_H, w = h.BOARD_W_AT;
  PVector bc = h.boardCenter();
  float px = pxPerM(bc.x, bc.y, bc.z);
  PVector a = project(player.toCamera(h.wX(u0, w), y0, h.wZ(u0, w))), b = project(player.toCamera(h.wX(u1, w), y0, h.wZ(u1, w)));
  PVector c = project(player.toCamera(h.wX(u1, w), y1, h.wZ(u1, w))), d = project(player.toCamera(h.wX(u0, w), y1, h.wZ(u0, w)));
  if (a != null && b != null && c != null && d != null) {
    noStroke(); fill(215, 232, 245, 85);
    quad(a.x, a.y, b.x, b.y, c.x, c.y, d.x, d.y);
  }
  stroke(255, 255, 255, 60); strokeWeight(max(1, 0.06 * px));                // 조명 반사
  boardLine(h, u0 + 0.2, y1 - 0.08, u0 + 0.42, y0 + 0.2, w + 0.001);
  boardLine(h, u1 - 0.32, y1 - 0.1, u1 - 0.18, y1 - 0.38, w + 0.001);
  stroke(238, 242, 246, 230); strokeWeight(max(1, 0.022 * px));             // 슈팅 사각형
  float s0 = -0.36, s1 = 0.36, sy0 = h.RIM_Y + 0.02, sy1 = h.RIM_Y + 0.52, sw = w + 0.002;   // 농구대 1.5배 (친구 arm-shot)
  boardLine(h, s0, sy0, s1, sy0, sw); boardLine(h, s1, sy0, s1, sy1, sw);
  boardLine(h, s1, sy1, s0, sy1, sw); boardLine(h, s0, sy1, s0, sy0, sw);
  stroke(22, 22, 26); strokeWeight(max(2, 0.055 * px));                     // 테두리
  boardLine(h, u0, y0, u1, y0, w); boardLine(h, u1, y0, u1, y1, w);
  boardLine(h, u1, y1, u0, y1, w); boardLine(h, u0, y1, u0, y0, w);
}

// 백보드 면(기둥에서 w 만큼 안쪽) 위의 선 (u, y) → (u, y)
void boardLine(Hoop h, float ua, float ya, float ub, float yb, float w) {
  line3D(h.wX(ua, w), ya, h.wZ(ua, w), h.wX(ub, w), yb, h.wZ(ub, w));
}

// 림 + 그물. back = true 면 카메라에서 먼 쪽 절반(공보다 먼저), false 면 가까운 쪽 절반(공 다음)
void drawHoopRim(Hoop h, boolean back) {
  float cx = h.rimX(), cz = h.rimZ(), ry = h.RIM_Y, t = millis() / 1000.0;
  int N = h.NET_N, L = h.NET_LEVELS;
  PVector[][] node = new PVector[N][L + 1];
  for (int k = 0; k <= L; k++) {
    float f = k / (float) L;
    float rad = lerp(h.RIM_R, h.NET_BOTTOM_R, f) * (1 + 0.12 * h.swing * f * sin(t * 18 + k));
    float y = ry - h.NET_DEPTH * f * (1 + 0.12 * h.swing * sin(t * 14));
    float sway = 0.03 * h.swing * f * sin(t * 11);
    for (int i = 0; i < N; i++) {
      float ang = TWO_PI * (i + 0.5 * (k % 2)) / N;
      node[i][k] = new PVector(cx + cos(ang) * rad + sway, y, cz + sin(ang) * rad);
    }
  }
  float px = pxPerM(cx, ry - 0.2, cz);
  if (back) {                                                                // 림 받침 (백보드 쪽)
    stroke(205, 72, 30); strokeWeight(max(1.5, 0.02 * px));
    float bw = h.BOARD_W_AT, rb = h.rimW() - h.RIM_R;
    line3D(h.wX(-0.07, bw), ry, h.wZ(-0.07, bw), h.wX(-0.06, rb), ry, h.wZ(-0.06, rb));
    line3D(h.wX(0.07, bw), ry, h.wZ(0.07, bw), h.wX(0.06, rb), ry, h.wZ(0.06, rb));
    float rb2 = h.rimW() - h.RIM_R * 0.85;
    line3D(h.wX(0, bw), ry - 0.12, h.wZ(0, bw), h.wX(0, rb2), ry, h.wZ(0, rb2));
  }
  // 그물: 위는 빨강, 가운데 흰색, 아래 파랑
  int[] band = { color(225, 62, 50), color(240, 240, 240), color(240, 240, 240), color(50, 80, 205) };
  strokeWeight(max(1, 0.012 * px));
  for (int k = 0; k < L; k++) {
    stroke(band[k], 235);
    for (int i = 0; i < N; i++) {
      PVector p = node[i][k];
      PVector q1 = node[i][k + 1];
      PVector q2 = node[k % 2 == 0 ? (i - 1 + N) % N : (i + 1) % N][k + 1];
      for (PVector q : new PVector[] { q1, q2 }) {
        if (behindAxis((p.x + q.x) / 2, (p.y + q.y) / 2, (p.z + q.z) / 2, cx, cz) != back) continue;
        line3D(p.x, p.y, p.z, q.x, q.y, q.z);
      }
    }
  }
  // 림
  stroke(232, 84, 34); strokeWeight(max(2, 2.4 * h.TUBE * px));
  int S = 40;
  for (int s = 0; s < S; s++) {
    float a0 = TWO_PI * s / S, a1 = TWO_PI * (s + 1) / S, am = (a0 + a1) / 2;
    if (behindAxis(cx + cos(am) * h.RIM_R, ry, cz + sin(am) * h.RIM_R, cx, cz) != back) continue;
    line3D(cx + cos(a0) * h.RIM_R, ry, cz + sin(a0) * h.RIM_R, cx + cos(a1) * h.RIM_R, ry, cz + sin(a1) * h.RIM_R);
  }
}

// 골 알림 + 점수
void drawGoalPopup() {
  if (hoops.size() > 0) {
    textAlign(RIGHT, TOP); textSize(18); fill(255, 200, 120);
    text("골: " + goals + "   [B] 농구공", width - 14, 12);
  }
  int age = millis() - goalAt;
  if (age < 1600) {
    float k = age / 1600.0;
    textAlign(CENTER, CENTER);
    textSize(64 + 20 * sin(min(k * 6, PI)));
    fill(255, 170, 60, 255 * (1 - k));
    text(goalText, width / 2, height * 0.28 - k * 30);
  }
  textSize(14);
}
