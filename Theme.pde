// 농구장 배경 테마 (친구 feat/court-theme 에서 가져옴). 테마 이름·setTheme 은 Render.pde 에 있음
//   "court"   : 농구장 (나무 바닥 + 코트 라인 + 체육관 벽 + 천장 조명)
// 체육관 벽은 꽉 찬 면이라, 문·창문 자리는 구멍을 뚫어 두고 그린다 (gymHoles)
// 면을 칠하려면 카메라 뒤로 넘어간 부분을 잘라야 해서, line3D 와 같은 원리로 다각형을 NEAR 평면에서 자른다.
// 플레이어는 항상 방(볼록한 상자) 안에 있으므로 바닥·벽·천장은 화면에서 서로 겹치지 않는다 → 순서 상관없이 칠해도 됨.


// ---------------------------------------------------------------- 다각형 그리기
// p = {x0,y0,z0, x1,y1,z1, ...} 월드 좌표. 카메라 앞쪽만 남기고(Sutherland–Hodgman, 평면 하나) 투영해서 칠한다.
void poly3D(float[] p) {
  int n = p.length / 3;
  PVector[] cam = new PVector[n];
  for (int i = 0; i < n; i++) cam[i] = player.toCamera(p[i * 3], p[i * 3 + 1], p[i * 3 + 2]);
  ArrayList<PVector> keep = new ArrayList<PVector>();
  for (int i = 0; i < n; i++) {
    PVector a = cam[i], b = cam[(i + 1) % n];
    boolean ain = a.z >= NEAR, bin = b.z >= NEAR;
    if (ain) keep.add(a);
    if (ain != bin) keep.add(PVector.lerp(a, b, (NEAR - a.z) / (b.z - a.z)));
  }
  if (keep.size() < 3) return;
  float f = F();
  beginShape();
  for (PVector c : keep) {
    float s = f / max(c.z, NEAR);
    vertex(width / 2 + c.x * s, height / 2 - c.y * s);
  }
  endShape(CLOSE);
}

void floorRect(float x0, float z0, float x1, float z1) {
  poly3D(new float[] { x0, 0, z0, x1, 0, z0, x1, 0, z1, x0, 0, z1 });
}

// 바닥에 그린 폭 w 의 선 (멀어지면 원근에 맞게 가늘어짐)
void floorLine(float x1, float z1, float x2, float z2, float w) {
  float dx = x2 - x1, dz = z2 - z1, len = max(sqrt(dx * dx + dz * dz), 1e-4);
  float nx = -dz / len * w / 2, nz = dx / len * w / 2;
  poly3D(new float[] { x1 + nx, 0, z1 + nz, x2 + nx, 0, z2 + nz, x2 - nx, 0, z2 - nz, x1 - nx, 0, z1 - nz });
}

// 바닥의 호: 중심 (cx, cz), 반지름 r, 각도 a0..a1 (x = cx + r cos a, z = cz + r sin a). 폭 w 의 띠
void floorArc(float cx, float cz, float r, float a0, float a1, float w, int seg) {
  float[] p = new float[(seg + 1) * 6];
  for (int i = 0; i <= seg; i++) {
    float a = lerp(a0, a1, i / (float) seg);
    int o = i * 3, q = (2 * seg + 1 - i) * 3;                 // 바깥 호는 앞으로, 안쪽 호는 거꾸로
    p[o] = cx + (r + w / 2) * cos(a); p[o + 1] = 0; p[o + 2] = cz + (r + w / 2) * sin(a);
    p[q] = cx + (r - w / 2) * cos(a); p[q + 1] = 0; p[q + 2] = cz + (r - w / 2) * sin(a);
  }
  poly3D(p);
}

// 점선 호 (자유투 원의 안쪽 절반)
void floorDashedArc(float cx, float cz, float r, float a0, float a1, float w, int dashes) {
  for (int i = 0; i < dashes; i++) {
    float t0 = (i + 0.2) / dashes, t1 = (i + 0.8) / dashes;
    floorArc(cx, cz, r, lerp(a0, a1, t0), lerp(a0, a1, t1), w, 4);
  }
}

// 바닥의 채운 부채꼴 (센터 서클)
void floorDisc(float cx, float cz, float r, float a0, float a1, int seg) {
  float[] p = new float[(seg + 2) * 3];
  p[0] = cx; p[1] = 0; p[2] = cz;
  for (int i = 0; i <= seg; i++) {
    float a = lerp(a0, a1, i / (float) seg);
    p[(i + 1) * 3] = cx + r * cos(a); p[(i + 1) * 3 + 1] = 0; p[(i + 1) * 3 + 2] = cz + r * sin(a);
  }
  poly3D(p);
}

// 벽 위의 점. wall 0 = 왼쪽(x=-W, u=z), 1 = 오른쪽(x=W, u=z), 2 = 정면(z=D, u=x), 3 = 등 뒤(z=0, u=x)
// (Render.pde 의 벽 함수와 이름이 겹치지 않게 gym 을 붙임)
final String[] GYM_WALLS = { "left", "right", "back", "near" };

float[] gymPoint(int wall, float u, float y) {
  if (wall == 0) return new float[] { -ROOM_W, y, u };
  if (wall == 1) return new float[] { ROOM_W, y, u };
  if (wall == 2) return new float[] { u, y, ROOM_D };
  return new float[] { u, y, 0 };
}

// 이 벽에 뚫어 둘 구멍들 {u0, u1, y0, y1}: 문 (옆방이 보이게), 창문 (밖이 보이게)
ArrayList<float[]> gymHoles(int wall) {
  ArrayList<float[]> holes = new ArrayList<float[]>();
  String name = GYM_WALLS[wall];
  boolean side = wall < 2;
  if (door != null && door.wall.equals(name)) {
    float u = side ? door.c.z : door.c.x;
    holes.add(new float[] { u - door.W / 2, u + door.W / 2, -1, door.H });
  }
  for (RoomWindow w : windows) {
    if (w.wall.equals(name)) holes.add(new float[] { w.pos - w.W / 2, w.pos + w.W / 2, w.CY - w.H / 2, w.CY + w.H / 2 });
  }
  return holes;
}

ArrayList<float[]> curHoles = new ArrayList<float[]>();   // drawGymWall 이 그리는 벽의 구멍

// 직사각형에서 구멍을 하나씩 빼고 남은 조각만 칠한다
void gymRect(int wall, float u0, float u1, float y0, float y1) { gymRectFrom(wall, u0, u1, y0, y1, 0); }

void gymRectFrom(int wall, float u0, float u1, float y0, float y1, int k) {
  if (u1 - u0 < 1e-4 || y1 - y0 < 1e-4) return;
  if (k == curHoles.size()) {
    float[] a = gymPoint(wall, u0, y0), b = gymPoint(wall, u1, y0), c = gymPoint(wall, u1, y1), d = gymPoint(wall, u0, y1);
    poly3D(new float[] { a[0], a[1], a[2], b[0], b[1], b[2], c[0], c[1], c[2], d[0], d[1], d[2] });
    return;
  }
  float[] h = curHoles.get(k);
  if (h[1] <= u0 || h[0] >= u1 || h[3] <= y0 || h[2] >= y1) { gymRectFrom(wall, u0, u1, y0, y1, k + 1); return; }
  float hu0 = max(h[0], u0), hu1 = min(h[1], u1), hy0 = max(h[2], y0), hy1 = min(h[3], y1);
  gymRectFrom(wall, u0, hu0, y0, y1, k + 1);        // 구멍 왼쪽
  gymRectFrom(wall, hu1, u1, y0, y1, k + 1);        // 구멍 오른쪽
  gymRectFrom(wall, hu0, hu1, y0, hy0, k + 1);      // 구멍 아래
  gymRectFrom(wall, hu0, hu1, hy1, y1, k + 1);      // 구멍 위
}

// 가로선(y0 == y1) 또는 세로선(u0 == u1). 구멍 안을 지나는 부분은 빼고 긋는다
void gymLine(int wall, float u0, float y0, float u1, float y1) { gymLineFrom(wall, u0, y0, u1, y1, 0); }

void gymLineFrom(int wall, float u0, float y0, float u1, float y1, int k) {
  if (k == curHoles.size()) {
    float[] a = gymPoint(wall, u0, y0), b = gymPoint(wall, u1, y1);
    line3D(a[0], a[1], a[2], b[0], b[1], b[2]);
    return;
  }
  float[] h = curHoles.get(k);
  if (abs(y1 - y0) < 1e-4) {                                         // 가로선
    float a = min(u0, u1), b = max(u0, u1);
    if (y0 <= h[2] || y0 >= h[3] || h[1] <= a || h[0] >= b) { gymLineFrom(wall, u0, y0, u1, y1, k + 1); return; }
    if (h[0] > a) gymLineFrom(wall, a, y0, h[0], y0, k + 1);
    if (h[1] < b) gymLineFrom(wall, h[1], y0, b, y0, k + 1);
  } else {                                                           // 세로선
    float a = min(y0, y1), b = max(y0, y1);
    if (u0 <= h[0] || u0 >= h[1] || h[3] <= a || h[2] >= b) { gymLineFrom(wall, u0, y0, u1, y1, k + 1); return; }
    if (h[2] > a) gymLineFrom(wall, u0, a, u0, h[2], k + 1);
    if (h[3] < b) gymLineFrom(wall, u0, h[3], u0, b, k + 1);
  }
}

// ---------------------------------------------------------------- 농구장
// 코트 치수는 방(가로 8 m, 깊이 8 m)에 맞게 줄인 하프 코트. 골대는 정면 벽 쪽(에이전트 기본 농구대 자리 z=7.2 → 림 z≈6.7).
final float COURT_BASE_Z = ROOM_D - 0.1;      // 엔드라인
final float COURT_SIDE_X = ROOM_W - 0.15;     // 사이드라인
final float COURT_HALF_Z = 0.1;               // 하프라인 (등 뒤 벽 바로 앞)
final float COURT_RIM_Z = 6.7;                // 바닥 그림 기준 림 위치
final float COURT_KEY_W = 1.5;                // 페인트존 반폭
final float COURT_FT_Z = 4.6;                 // 자유투 라인
final float COURT_3PT_R = 4.2, COURT_3PT_X = 3.4;
final float LINE_W = 0.06;

void drawCourtRoom() {
  noStroke();
  drawCourtCeiling();
  for (int w = 0; w < 4; w++) drawGymWall(w);
  drawCourtFloor();
  // 모서리 (벽-벽, 벽-천장, 벽-바닥) 를 살짝 어둡게 그어 공간감
  stroke(30, 30, 36); strokeWeight(2);
  float[][] corners = { {-ROOM_W, 0}, {ROOM_W, 0}, {ROOM_W, ROOM_D}, {-ROOM_W, ROOM_D} };
  for (int i = 0; i < 4; i++) {
    float[] c = corners[i], n = corners[(i + 1) % 4];
    line3D(c[0], 0, c[1], c[0], ROOM_H, c[1]);
    line3D(c[0], ROOM_H, c[1], n[0], ROOM_H, n[1]);
    line3D(c[0], 0, c[1], n[0], 0, n[1]);
  }
}

void drawCourtFloor() {
  // 1) 나무 판자: 골대 방향(z)으로 길게 깔린 띠. 톤 3가지를 섞는다
  float plank = 0.32;
  int n = ceil(2 * ROOM_W / plank);
  color[] tones = { color(204, 148, 88), color(194, 138, 80), color(212, 158, 98) };
  noStroke();
  for (int i = 0; i < n; i++) {
    float x0 = -ROOM_W + i * plank, x1 = min(x0 + plank, ROOM_W);
    fill(tones[(i * 7 + i / 3) % 3]);
    floorRect(x0, 0, x1, ROOM_D);
  }
  // 판자 이음매 (세로) + 엇갈린 끝 이음매 (가로)
  stroke(150, 100, 58, 150); strokeWeight(1);
  for (int i = 1; i < n; i++) line3D(-ROOM_W + i * plank, 0, 0, -ROOM_W + i * plank, 0, ROOM_D);
  for (int i = 0; i < n; i++) {
    float x0 = -ROOM_W + i * plank, x1 = min(x0 + plank, ROOM_W);
    for (float z = (i * 1.37) % 1.9 + 0.3; z < ROOM_D; z += 1.9) line3D(x0, 0, z, x1, 0, z);
  }

  // 2) 페인트존과 센터 서클 색칠
  noStroke();
  fill(176, 54, 42);
  floorRect(-COURT_KEY_W, COURT_FT_Z, COURT_KEY_W, COURT_BASE_Z);
  floorDisc(0, COURT_HALF_Z, 1.2, 0, PI, 32);
  fill(232, 122, 40);
  floorDisc(0, COURT_HALF_Z, 0.5, 0, PI, 20);

  // 3) 흰 라인
  fill(246, 244, 236);
  // 바깥 경계: 사이드라인 2개, 엔드라인, 하프라인
  floorLine(-COURT_SIDE_X, COURT_HALF_Z, -COURT_SIDE_X, COURT_BASE_Z, LINE_W);
  floorLine( COURT_SIDE_X, COURT_HALF_Z,  COURT_SIDE_X, COURT_BASE_Z, LINE_W);
  floorLine(-COURT_SIDE_X - LINE_W / 2, COURT_BASE_Z, COURT_SIDE_X + LINE_W / 2, COURT_BASE_Z, LINE_W);
  floorLine(-COURT_SIDE_X - LINE_W / 2, COURT_HALF_Z, COURT_SIDE_X + LINE_W / 2, COURT_HALF_Z, LINE_W);
  // 페인트존 테두리 + 자유투 라인
  floorLine(-COURT_KEY_W, COURT_FT_Z, -COURT_KEY_W, COURT_BASE_Z, LINE_W);
  floorLine( COURT_KEY_W, COURT_FT_Z,  COURT_KEY_W, COURT_BASE_Z, LINE_W);
  floorLine(-COURT_KEY_W - LINE_W / 2, COURT_FT_Z, COURT_KEY_W + LINE_W / 2, COURT_FT_Z, LINE_W);
  // 자유투 서클: 바깥 절반 실선, 페인트존 안쪽 절반 점선
  floorArc(0, COURT_FT_Z, 1.2, PI, TWO_PI, LINE_W, 32);
  floorDashedArc(0, COURT_FT_Z, 1.2, 0, PI, LINE_W, 7);
  // 노차지 구역 반원
  floorArc(0, COURT_RIM_Z, 0.9, PI, TWO_PI, LINE_W, 24);
  floorLine(-0.9, COURT_RIM_Z, -0.9, COURT_RIM_Z + 0.35, LINE_W);
  floorLine( 0.9, COURT_RIM_Z,  0.9, COURT_RIM_Z + 0.35, LINE_W);
  // 3점 라인: 코너 직선 + 호
  float dz = sqrt(COURT_3PT_R * COURT_3PT_R - COURT_3PT_X * COURT_3PT_X);
  float meetZ = COURT_RIM_Z - dz;
  floorLine(-COURT_3PT_X, meetZ, -COURT_3PT_X, COURT_BASE_Z, LINE_W);
  floorLine( COURT_3PT_X, meetZ,  COURT_3PT_X, COURT_BASE_Z, LINE_W);
  floorArc(0, COURT_RIM_Z, COURT_3PT_R, atan2(-dz, -COURT_3PT_X), atan2(-dz, COURT_3PT_X), LINE_W, 48);
  // 센터 서클 테두리
  floorArc(0, COURT_HALF_Z, 1.2, 0, PI, LINE_W, 32);
  floorArc(0, COURT_HALF_Z, 0.5, 0, PI, LINE_W * 0.8, 20);
}

// 체육관 벽: 아래는 남색 보호 패드, 주황 띠, 위는 밝은 블록 벽 + 높은 창문
void drawGymWall(int wall) {
  boolean side = wall < 2;
  float len = side ? ROOM_D : 2 * ROOM_W;
  float u0 = side ? 0 : -ROOM_W, u1 = u0 + len;
  final float PAD = 1.3, STRIPE = 0.14;
  curHoles = gymHoles(wall);
  noStroke();
  fill(204, 198, 186); gymRect(wall, u0, u1, PAD + STRIPE, ROOM_H);
  fill(30, 50, 94);    gymRect(wall, u0, u1, 0, PAD);
  fill(232, 122, 40);  gymRect(wall, u0, u1, PAD, PAD + STRIPE);
  // 블록 줄눈 (가로)
  stroke(186, 180, 168); strokeWeight(1);
  for (float y = PAD + STRIPE + 0.4; y < ROOM_H - 0.05; y += 0.4) gymLine(wall, u0, y, u1, y);
  // 패드 이음매 (세로, 1 m 마다)
  stroke(18, 32, 64); strokeWeight(2);
  for (float u = u0 + 1; u < u1 - 0.01; u += 1) gymLine(wall, u, 0.02, u, PAD);
  // 높은 창문: 옆벽 3개, 정면·등 뒤 벽은 골대가 가려지지 않게 양쪽 끝에 2개
  float[] centers = side ? new float[] { 1.6, 4.0, 6.4 } : new float[] { -2.7, 2.7 };
  for (float c : centers) {
    noStroke(); fill(156, 196, 228);
    gymRect(wall, c - 0.7, c + 0.7, 2.7, 3.5);
    fill(196, 224, 244, 160);                          // 유리에 비친 빛
    gymRect(wall, c - 0.7, c - 0.2, 2.7, 3.5);
    stroke(236, 236, 232); strokeWeight(3);
    gymLine(wall, c - 0.7, 2.7, c + 0.7, 2.7); gymLine(wall, c + 0.7, 2.7, c + 0.7, 3.5);
    gymLine(wall, c + 0.7, 3.5, c - 0.7, 3.5); gymLine(wall, c - 0.7, 3.5, c - 0.7, 2.7);
    gymLine(wall, c, 2.7, c, 3.5);
  }
}

// 천장: 어두운 판 + 철골 보 + 조명
void drawCourtCeiling() {
  float y = ROOM_H;
  noStroke(); fill(52, 54, 60);
  poly3D(new float[] { -ROOM_W, y, 0, ROOM_W, y, 0, ROOM_W, y, ROOM_D, -ROOM_W, y, ROOM_D });
  stroke(78, 80, 90); strokeWeight(3);
  for (float z = 0.8; z < ROOM_D; z += 1.6) line3D(-ROOM_W, y, z, ROOM_W, y, z);
  noStroke();
  for (float lx = -2; lx <= 2; lx += 2) {
    for (float lz = 1.6; lz < ROOM_D; lz += 2.4) {
      fill(255, 246, 214);
      poly3D(new float[] { lx - 0.6, y, lz - 0.18, lx + 0.6, y, lz - 0.18, lx + 0.6, y, lz + 0.18, lx - 0.6, y, lz + 0.18 });
    }
  }
}
