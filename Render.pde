// 3D 방 그리기 — P3D 없이 원근 투영 공식을 직접 써서 2D 화면에 그림
//  - 화면x = width/2 + cx*F/cz,  화면y = height/2 - cy*F/cz  (cz = 카메라 앞 거리, 교재 8장 변환 원리)
//  - 배경 바꾸기: 기본 방 / 우주(별·행성·별똥별) / 게임방(네온) — 농구장은 Theme.pde
//  - 공·손·농구공 그리기, 가까운 것이 앞에 오도록 거리순 정렬, 화면 위 안내 글

final float NEAR = 0.08;
float F() { return width * 0.78; }

// 카메라 좌표 → 화면 좌표. cz가 NEAR보다 작으면 null (카메라 뒤)
PVector project(PVector cam) {
  if (cam.z < NEAR) return null;
  float s = F() / cam.z;
  return new PVector(width / 2 + cam.x * s, height / 2 - cam.y * s, s);
}

// 3D 선분: 한쪽이 카메라 뒤면 NEAR 평면에서 잘라서 그림
void line3D(float x1, float y1, float z1, float x2, float y2, float z2) {
  PVector a = player.toCamera(x1, y1, z1), b = player.toCamera(x2, y2, z2);
  if (a.z < NEAR && b.z < NEAR) return;
  if (a.z < NEAR) { float t = (NEAR - a.z) / (b.z - a.z); a = PVector.lerp(a, b, t); }
  if (b.z < NEAR) { float t = (NEAR - b.z) / (a.z - b.z); b = PVector.lerp(b, a, t); }
  PVector pa = project(a), pb = project(b);
  if (pa == null || pb == null) return;
  line(pa.x, pa.y, pb.x, pb.y);
}

// ============================================================== 배경 바꾸기 (겉모습만 바뀜)
//  "우주 분위기로 바꿔줘" / "게임방 배경으로 바꿔줘" / "기본 배경으로" → 에이전트 op: set_theme {theme}
//  T 키 (테스트용) = 기본 → 우주 → 게임방. 방 크기·물체·게임은 그대로이고 배경, 바닥 격자, 벽 선, 장식만 바뀐다
//  default : 지금까지의 회색 방
//  space   : 검은 우주. 색색의 별(반짝임), 성운 4개, 나선 은하, 혜성, 별똥별, 고리 행성·지구·줄무늬 거대 행성·붉은 행성·달,
//            방 밖을 천천히 도는 소행성. 별·행성은 아주 멀리 있어서 걸어도 안 따라옴
//  game    : 어두운 보라 방. 네온 격자, 벽의 네온 띠, 네온 글자(HIGH SCORE, PRESS START, 1UP, INSERT COIN), 게임패드·번개·하트·별·도형,
//            천장 네온 사각형, 바닥 네온 원, 천장 테두리 전구, 뒷벽 GAME ROOM 간판과 흐르는 화살표
//  court   : 농구장 (나무 바닥·코트 라인·체육관 벽·천장 조명, Theme.pde)

String theme = "default";

void setTheme(String t) {
  if (!t.equals("space") && !t.equals("game") && !t.equals("court")) t = "default";
  theme = t;
}

void drawBackdrop() {
  if (theme.equals("space")) drawSpaceSky();
  else if (theme.equals("game")) background(16, 8, 30);
  else background(24, 26, 32);
}

// ---------------------------------------------------------------- 우주 배경 그리기 (별·은하·행성·별똥별)
final int STAR_N = 750;
final float SKY_DIST = 200;              // 별·행성까지 거리 (m). 플레이어를 따라다녀서 무한히 먼 것처럼 보임
float[] starX, starY, starZ, starSize, starPhase;
color[] starC;
float[] galX, galY, galA;                // 나선 은하의 점 (은하 평면 좌표), 밝기
int shootStart = -100000, nextShoot = 3000;
PVector shootFrom = new PVector(), shootDir = new PVector();

void initStars() {                       // 하늘 전체(구)에 고르게 흩어진 방향들 (9장 배열)
  starX = new float[STAR_N]; starY = new float[STAR_N]; starZ = new float[STAR_N];
  starSize = new float[STAR_N]; starPhase = new float[STAR_N]; starC = new color[STAR_N];
  for (int i = 0; i < STAR_N; i++) {
    float y = random(-1, 1), a = random(TWO_PI), r = sqrt(1 - y * y);
    starX[i] = r * cos(a); starY[i] = y; starZ[i] = r * sin(a);
    starSize[i] = random(1) < 0.08 ? random(2.6, 3.8) : random(1.0, 2.2);
    starPhase[i] = random(TWO_PI);
    float k = random(1);                 // 별 색: 대부분 흰색, 가끔 푸른 별·노란 별·붉은 별
    starC[i] = k < 0.7 ? color(225, 230, 255) : k < 0.82 ? color(160, 190, 255) : k < 0.94 ? color(255, 230, 170) : color(255, 160, 140);
  }
  // 나선 은하: 팔 두 개를 따라 점을 뿌림
  int n = 260;
  galX = new float[n]; galY = new float[n]; galA = new float[n];
  for (int i = 0; i < n; i++) {
    float t = random(1), arm = (i % 2) * PI;
    float ang = arm + t * 3.2 * PI + random(-0.35, 0.35);
    float rad = 0.08 + t + random(-0.06, 0.06);
    galX[i] = rad * cos(ang); galY[i] = rad * sin(ang);
    galA[i] = (1 - t) * 0.8 + 0.2;
  }
}

// 방향 (dx, dy, dz) 으로 아주 먼 곳의 월드 좌표
PVector skyPoint(float dx, float dy, float dz, float dist) {
  return new PVector(player.x + dx * dist, player.EYE + dy * dist, player.z + dz * dist);
}
PVector skyDir(float dx, float dy, float dz) { return new PVector(dx, dy, dz).normalize(); }

void drawSpaceSky() {
  background(4, 5, 14);
  if (starX == null) initStars();
  // 성운: 크고 옅은 원을 겹쳐 뿌연 빛
  noStroke();
  drawGlowCloud(skyDir(0.25, 0.45, 0.86), 38, color(120, 60, 210));
  drawGlowCloud(skyDir(-0.8, 0.1, -0.55), 32, color(40, 110, 200));
  drawGlowCloud(skyDir(0.9, -0.15, 0.3), 30, color(210, 70, 140));
  drawGlowCloud(skyDir(-0.3, 0.8, -0.5), 34, color(60, 170, 170));
  // 별 (반짝임 = sin)
  for (int i = 0; i < STAR_N; i++) {
    PVector p = projW(skyPoint(starX[i], starY[i], starZ[i], SKY_DIST));
    if (p == null || p.x < -5 || p.x > width + 5 || p.y < -5 || p.y > height + 5) continue;
    float tw = 0.65 + 0.35 * sin(millis() * 0.003 + starPhase[i]);
    fill(starC[i], 255 * tw);
    ellipse(p.x, p.y, starSize[i], starSize[i]);
  }
  drawGalaxy(skyDir(0.12, 0.45, 0.88), 16);
  drawShootingStar();
  drawComet(skyDir(0.32, 0.5, 0.8), skyDir(1, 0.35, 0.1));
  // 행성들 (MoleMachine.pde 의 shadedSphere 로 명암). 앞쪽 하늘
  drawRingedPlanet(skyDir(-0.42, 0.26, 0.87), 12, color(222, 170, 110));
  drawEarth(skyDir(0.48, 0.12, 0.87), 5.5);
  // 옆·뒤쪽 하늘 (고개를 돌리면 보임)
  drawGasGiant(skyDir(-0.38, 0.28, -0.88), 17);                                          // 뒤
  PVector red = skyDir(0.42, 0.42, -0.8);
  shadedSphere(skyPoint(red.x, red.y, red.z, SKY_DIST), 3.6, color(215, 90, 60));          // 뒤: 붉은 행성
  drawMoon(skyDir(0.97, 0.18, 0.1), 6);                                                  // 오른쪽: 달
  drawRingedPlanet(skyDir(-0.96, 0.22, -0.1), 5, color(150, 200, 220));                  // 왼쪽: 고리 있는 얼음 행성
  drawAsteroids();
}

// 나선 은하: 은하 평면을 비스듬히 눕혀서 점으로 그림
void drawGalaxy(PVector dir, float size) {
  PVector c = skyPoint(dir.x, dir.y, dir.z, SKY_DIST);
  PVector u = dir.cross(new PVector(0, 1, 0)); u.normalize();
  PVector v = u.cross(dir); v.normalize();
  PVector pc = projW(c);
  if (pc == null) return;
  noStroke();
  for (int k = 0; k < 4; k++) { fill(255, 230, 200, 30 - k * 6); ellipse(pc.x, pc.y, size * pc.z * (0.35 + k * 0.15), size * pc.z * (0.18 + k * 0.07)); }
  for (int i = 0; i < galX.length; i++) {
    float gx = galX[i] * size, gy = galY[i] * size * 0.42;        // 0.42 = 기울어져서 납작하게 보임
    PVector p = projW(c.x + u.x * gx + v.x * gy, c.y + u.y * gx + v.y * gy, c.z + u.z * gx + v.z * gy);
    if (p == null) continue;
    fill(200, 210, 255, 200 * galA[i]);
    ellipse(p.x, p.y, 1.8, 1.8);
  }
}

// 혜성: 밝은 머리 + 옅어지는 꼬리
void drawComet(PVector dir, PVector tail) {
  PVector head = skyPoint(dir.x, dir.y, dir.z, SKY_DIST);
  PVector ph = projW(head);
  if (ph == null) return;
  PVector side = tail.cross(dir); side.normalize();
  for (int i = -6; i <= 6; i++) {
    PVector end = PVector.add(head, PVector.mult(tail, 26 - abs(i) * 1.5));
    end.add(PVector.mult(side, i * 0.7));
    PVector pe = projW(end);
    if (pe == null) continue;
    stroke(170, 220, 255, 70 - abs(i) * 9); strokeWeight(2);
    line(ph.x, ph.y, pe.x, pe.y);
  }
  noStroke();
  fill(200, 240, 255, 80); ellipse(ph.x, ph.y, 16, 16);
  fill(255); ellipse(ph.x, ph.y, 6, 6);
}

// 지구 같은 행성: 파란 바다 + 초록 대륙 + 흰 구름 + 대기 빛
void drawEarth(PVector dir, float r) {
  PVector c = skyPoint(dir.x, dir.y, dir.z, SKY_DIST);
  PVector p = projW(c);
  if (p == null) return;
  float R = r * p.z;
  noStroke();
  fill(110, 180, 255, 40); ellipse(p.x, p.y, R * 2.4, R * 2.4);
  shadedSphere(c, r, color(50, 110, 220));
  float sh = millis() * 0.00002 * R;                     // 대륙이 아주 천천히 돎
  fill(70, 160, 80, 220);
  ellipse(p.x - R * 0.3 + sh % (R * 0.2), p.y - R * 0.2, R * 0.55, R * 0.4);
  ellipse(p.x + R * 0.25, p.y + R * 0.25, R * 0.45, R * 0.55);
  ellipse(p.x - R * 0.05, p.y + R * 0.45, R * 0.3, R * 0.2);
  fill(255, 255, 255, 150);
  ellipse(p.x + R * 0.1, p.y - R * 0.45, R * 0.7, R * 0.14);
  ellipse(p.x - R * 0.35, p.y + R * 0.1, R * 0.4, R * 0.1);
}

// 줄무늬 거대 행성 (목성처럼)
void drawGasGiant(PVector dir, float r) {
  PVector c = skyPoint(dir.x, dir.y, dir.z, SKY_DIST);
  PVector p = projW(c);
  if (p == null) return;
  float R = r * p.z;
  shadedSphere(c, r, color(205, 160, 120));
  color[] bands = { color(170, 110, 80), color(235, 205, 165), color(185, 125, 90), color(225, 190, 150), color(160, 100, 75) };
  for (int i = 0; i < bands.length; i++) {
    float y = (-0.6 + i * 0.3) * R, half = sqrt(max(0, R * R - y * y)) * 0.97;
    stroke(bands[i], 130); strokeWeight(R * 0.11);
    line(p.x - half + R * 0.06, p.y + y, p.x + half - R * 0.06, p.y + y);
  }
  noStroke();
  fill(200, 90, 60, 200); ellipse(p.x + R * 0.3, p.y + R * 0.32, R * 0.32, R * 0.17);   // 큰 붉은 점
}

// 달: 회색 + 크레이터
void drawMoon(PVector dir, float r) {
  PVector c = skyPoint(dir.x, dir.y, dir.z, SKY_DIST);
  PVector p = projW(c);
  if (p == null) return;
  float R = r * p.z;
  shadedSphere(c, r, color(185, 185, 190));
  noStroke();
  float[][] cr = { {-0.3, -0.25, 0.28}, {0.25, 0.1, 0.2}, {-0.05, 0.4, 0.16}, {0.35, -0.35, 0.12}, {-0.45, 0.2, 0.1} };
  for (float[] k : cr) {
    fill(120, 120, 128, 170); ellipse(p.x + k[0] * R, p.y + k[1] * R, k[2] * R * 2, k[2] * R * 1.7);
    fill(215, 215, 220, 120); ellipse(p.x + k[0] * R - k[2] * R * 0.25, p.y + k[1] * R - k[2] * R * 0.25, k[2] * R, k[2] * R * 0.7);
  }
}

// 소행성: 방 바깥 가까운 곳에서 천천히 도는 돌덩이 (멀리 있는 별과 달리 걸으면 위치가 바뀌어 보임)
void drawAsteroids() {
  float[][] rocks = { {14, 2.5, 0.9, 0}, {18, -2, 1.3, 1.1}, {22, 6, 1.6, 2.3}, {16, 4, 0.7, 3.0}, {25, -4, 1.9, 4.0},
                      {19, 1, 1.0, 4.9}, {15, 7, 0.8, 5.6}, {23, 3, 1.4, 0.6} };
  for (float[] k : rocks) {
    float a = k[3] + millis() * 0.00003 * (30 / k[0]);
    PVector c = new PVector(k[0] * cos(a), k[1], ROOM_D / 2 + k[0] * sin(a));
    shadedSphere(c, k[2], color(130, 115, 100));
  }
}

void drawGlowCloud(PVector dir, float r, color c) {
  PVector p = projW(skyPoint(dir.x, dir.y, dir.z, SKY_DIST));
  if (p == null) return;
  for (int k = 0; k < 6; k++) {
    float rr = r * p.z * (1 - k * 0.14);
    fill(red(c), green(c), blue(c), 9 + k * 3);
    ellipse(p.x + k * rr * 0.06, p.y - k * rr * 0.04, rr * 2.2, rr * 1.5);
  }
}

void drawRingedPlanet(PVector dir, float r, color base) {
  PVector c = skyPoint(dir.x, dir.y, dir.z, SKY_DIST);
  PVector cc = player.toCamera(c.x, c.y, c.z);
  if (cc.z < NEAR) return;
  PVector u = new PVector(0.95, 0.22, 0.25), v = new PVector(-0.12, 0.36, 0.28);   // 기울어진 고리 평면
  int N = 64;
  PVector[] ring = new PVector[N + 1];
  float[] ringZ = new float[N + 1];
  for (int i = 0; i <= N; i++) {
    float a = TWO_PI * i / N;
    PVector w = PVector.add(c, PVector.add(PVector.mult(u, r * 1.9 * cos(a)), PVector.mult(v, r * 1.9 * sin(a))));
    PVector cw = player.toCamera(w.x, w.y, w.z);
    ringZ[i] = cw.z;
    ring[i] = project(cw);
  }
  drawRingHalf(ring, ringZ, cc.z, true);      // 행성 뒤쪽 고리
  shadedSphere(c, r, base);
  drawRingHalf(ring, ringZ, cc.z, false);     // 행성 앞쪽 고리
}

void drawRingHalf(PVector[] ring, float[] ringZ, float centerZ, boolean back) {
  for (int i = 0; i < ring.length - 1; i++) {
    if (ring[i] == null || ring[i + 1] == null) continue;
    if ((ringZ[i] > centerZ) != back) continue;
    stroke(235, 210, 160, 90); strokeWeight(7);
    line(ring[i].x, ring[i].y, ring[i + 1].x, ring[i + 1].y);
    stroke(250, 230, 190, 200); strokeWeight(2);
    line(ring[i].x, ring[i].y, ring[i + 1].x, ring[i + 1].y);
  }
  noStroke();
}

// 별똥별: 3~7초마다 하나가 0.8초 동안 하늘을 가로지름
void drawShootingStar() {
  if (millis() > nextShoot) {
    shootStart = millis();
    nextShoot = millis() + int(random(3000, 7000));
    float yaw = player.yaw + random(-0.7, 0.7);           // 지금 보는 쪽 하늘에
    shootFrom.set(sin(yaw), random(0.2, 0.55), cos(yaw));
    shootFrom.normalize();
    shootDir.set(random(-1, 1), random(-0.5, -0.2), random(-0.3, 0.3));
    shootDir.normalize();
  }
  float t = (millis() - shootStart) / 800.0;
  if (t > 1) return;
  PVector head = PVector.add(shootFrom, PVector.mult(shootDir, 0.35 * t));
  PVector tail = PVector.add(shootFrom, PVector.mult(shootDir, max(0, 0.35 * t - 0.12)));
  PVector ph = projW(skyPoint(head.x, head.y, head.z, SKY_DIST)), pt = projW(skyPoint(tail.x, tail.y, tail.z, SKY_DIST));
  if (ph == null || pt == null) return;
  float fade = sin(t * PI);
  stroke(255, 255, 255, 200 * fade); strokeWeight(2);
  line(pt.x, pt.y, ph.x, ph.y);
  noStroke(); fill(255, 255, 255, 255 * fade);
  ellipse(ph.x, ph.y, 4, 4);
}

// ---------------------------------------------------------------- 게임방 배경 그리기 (네온) + 벽 위 좌표 함수
final color NEON_PINK = #FF3CB4, NEON_CYAN = #28E1FF, NEON_YELLOW = #FFE646;   // (255,60,180) (40,225,255) (255,230,70)

// 네온 선: 굵고 옅은 빛 + 가늘고 밝은 심
void neonLine(float x1, float y1, float z1, float x2, float y2, float z2, color c, float w, float glow) {
  stroke(c, 40 * glow); strokeWeight(w * 5);
  line3D(x1, y1, z1, x2, y2, z2);
  stroke(c, 230 * glow); strokeWeight(w);
  line3D(x1, y1, z1, x2, y2, z2);
}

// 벽 위의 네온 도형. pts = {벽을 따라가는 좌표, 높이} 목록, wall = left / right / back
void neonShape(String wall, float[][] pts, color c, float glow) {
  for (int i = 0; i < pts.length; i++) {
    float[] a = pts[i], b = pts[(i + 1) % pts.length];
    PVector pa = wallPoint(wall, a[0], a[1]), pb = wallPoint(wall, b[0], b[1]);
    neonLine(pa.x, pa.y, pa.z, pb.x, pb.y, pb.z, c, 2.5, glow);
  }
}

PVector wallPoint(String wall, float along, float h) {
  if (wall.equals("left"))  return new PVector(-ROOM_W + 0.01, h, along);
  if (wall.equals("right")) return new PVector(ROOM_W - 0.01, h, along);
  if (wall.equals("near"))  return new PVector(along, h, 0.01);           // 처음 등 뒤 벽 (z = 0)
  return new PVector(along, h, ROOM_D - 0.01);
}

// 방 안에서 그 벽을 바라볼 때의 "오른쪽" 방향 (글자를 왼쪽→오른쪽으로 쓰는 방향)
PVector wallRight(String wall) {
  if (wall.equals("left"))  return new PVector(0, 0, 1);
  if (wall.equals("right")) return new PVector(0, 0, -1);
  if (wall.equals("near"))  return new PVector(-1, 0, 0);
  return new PVector(1, 0, 0);
}
// 그 벽에서 방 안쪽을 향하는 방향
PVector wallInward(String wall) {
  if (wall.equals("left"))  return new PVector(1, 0, 0);
  if (wall.equals("right")) return new PVector(-1, 0, 0);
  if (wall.equals("near"))  return new PVector(0, 0, 1);
  return new PVector(0, 0, -1);
}

float[][] circlePts(float ca, float ch, float r, int n) {
  float[][] p = new float[n][2];
  for (int i = 0; i < n; i++) { p[i][0] = ca + r * cos(TWO_PI * i / n); p[i][1] = ch + r * sin(TWO_PI * i / n); }
  return p;
}

// 네온 글자 (선으로 된 글꼴). 글자 칸은 가로 2 × 세로 4, 선분 {x1, y1, x2, y2} 목록
float[] glyph(char c) {
  switch (c) {
    case 'A': return new float[] {0,0,0,3, 0,3,1,4, 1,4,2,3, 2,3,2,0, 0,2,2,2};
    case 'C': return new float[] {2,4,0,4, 0,4,0,0, 0,0,2,0};
    case 'E': return new float[] {2,4,0,4, 0,4,0,0, 0,0,2,0, 0,2,1.5,2};
    case 'G': return new float[] {2,4,0,4, 0,4,0,0, 0,0,2,0, 2,0,2,2, 2,2,1,2};
    case 'H': return new float[] {0,0,0,4, 2,0,2,4, 0,2,2,2};
    case 'I': return new float[] {1,0,1,4, 0,4,2,4, 0,0,2,0};
    case 'L': return new float[] {0,4,0,0, 0,0,2,0};
    case 'N': return new float[] {0,0,0,4, 0,4,2,0, 2,0,2,4};
    case 'O': return new float[] {0,0,2,0, 2,0,2,4, 2,4,0,4, 0,4,0,0};
    case 'P': return new float[] {0,0,0,4, 0,4,2,4, 2,4,2,2, 2,2,0,2};
    case 'R': return new float[] {0,0,0,4, 0,4,2,4, 2,4,2,2, 2,2,0,2, 0,2,2,0};
    case 'S': return new float[] {2,4,0,4, 0,4,0,2, 0,2,2,2, 2,2,2,0, 2,0,0,0};
    case 'T': return new float[] {0,4,2,4, 1,4,1,0};
    case 'U': return new float[] {0,4,0,0, 0,0,2,0, 2,0,2,4};
    case 'V': return new float[] {0,4,1,0, 1,0,2,4};
    case 'Y': return new float[] {0,4,1,2, 2,4,1,2, 1,2,1,0};
    case '1': return new float[] {0.4,3,1,4, 1,4,1,0, 0.3,0,1.7,0};
  }
  return new float[0];                                   // 빈칸 등
}

// 벽에 네온 글자 쓰기: along = 첫 글자 왼쪽 아래 위치, h = 글자 높이(m)
void neonText(String wall, String s, float along, float baseY, float h, color c, float glow) {
  PVector o = wallPoint(wall, along, baseY), r = wallRight(wall);
  float sc = h / 4;
  for (int i = 0; i < s.length(); i++) {
    float[] g = glyph(s.charAt(i));
    float ox = i * 3 * sc;
    for (int k = 0; k + 3 < g.length; k += 4) {
      float ax = ox + g[k] * sc, ay = g[k + 1] * sc, bx = ox + g[k + 2] * sc, by = g[k + 3] * sc;
      neonLine(o.x + r.x * ax, o.y + ay, o.z + r.z * ax, o.x + r.x * bx, o.y + by, o.z + r.z * bx, c, 2, glow);
    }
  }
}

// 네온 게임패드 (둥근 몸통 + 십자키 + 버튼 두 개)
void drawNeonGamepad(String wall, float ca, float ch, float glow) {
  float[][] body = new float[28][2];
  for (int i = 0; i < 28; i++) {                         // 가로로 긴 둥근 몸통 (위는 납작, 아래 양쪽 손잡이)
    float t = TWO_PI * i / 28;
    float x = 0.62 * cos(t), y = 0.3 * sin(t);
    if (sin(t) < 0) y *= 1 + 0.6 * abs(cos(t));           // 아래쪽 손잡이 부분을 늘림
    body[i][0] = ca + x; body[i][1] = ch + y;
  }
  neonShape(wall, body, NEON_CYAN, glow);
  // 십자키 (게임패드 왼쪽)
  float dx = ca - 0.3, dy = ch + 0.02, s = 0.06, l = 0.15;
  float[][] cross = { {dx - s, dy + l}, {dx + s, dy + l}, {dx + s, dy + s}, {dx + l, dy + s}, {dx + l, dy - s}, {dx + s, dy - s},
                      {dx + s, dy - l}, {dx - s, dy - l}, {dx - s, dy - s}, {dx - l, dy - s}, {dx - l, dy + s}, {dx - s, dy + s} };
  neonShape(wall, cross, NEON_PINK, glow);
  // 버튼 두 개 (게임패드 오른쪽)
  neonShape(wall, circlePts(ca + 0.24, ch + 0.08, 0.06, 12), NEON_YELLOW, glow);
  neonShape(wall, circlePts(ca + 0.38, ch - 0.04, 0.06, 12), NEON_PINK, glow);
}

void drawGameRoom() {
  float pulse = 0.85 + 0.15 * sin(millis() * 0.004);
  // 고장 난 네온처럼 가끔 한 번씩 깜빡
  float flicker = (millis() / 90) % 47 == 0 ? 0.35 : 1;
  // 바닥 격자: 분홍·하늘색 번갈아
  for (int i = -int(ROOM_W); i <= ROOM_W; i++)
    neonLine(i, 0, 0, i, 0, ROOM_D, i % 2 == 0 ? NEON_PINK : NEON_CYAN, 1.2, 0.55 * pulse);
  for (int k = 0; k <= ROOM_D; k++)
    neonLine(-ROOM_W, 0, k, ROOM_W, 0, k, k % 2 == 0 ? NEON_CYAN : NEON_PINK, 1.2, 0.55 * pulse);
  // 방 모서리 + 천장 테두리 + 벽 아래 띠
  float[][] corners = { {-ROOM_W, 0}, {ROOM_W, 0}, {ROOM_W, ROOM_D}, {-ROOM_W, ROOM_D} };
  for (int i = 0; i < 4; i++) {
    float[] c = corners[i], n = corners[(i + 1) % 4];
    neonLine(c[0], 0, c[1], c[0], ROOM_H, c[1], NEON_CYAN, 2, pulse);
    neonLine(c[0], ROOM_H, c[1], n[0], ROOM_H, n[1], NEON_PINK, 2, pulse);
    neonLine(c[0], 0.08, c[1], n[0], 0.08, n[1], NEON_PINK, 2, pulse);
  }
  // 옆벽 가운데 높이의 두 줄 네온 띠
  for (String w : new String[] {"left", "right"}) {
    PVector a = wallPoint(w, 0, 1.05), b = wallPoint(w, ROOM_D, 1.05);
    neonLine(a.x, a.y, a.z, b.x, b.y, b.z, NEON_CYAN, 1.5, pulse);
    neonLine(a.x, a.y + 0.12, a.z, b.x, b.y + 0.12, b.z, NEON_PINK, 1.5, pulse);
  }
  // ---- 왼쪽 벽: HIGH SCORE 글자, 게임패드, 번개 (점수판 자리 z 4.6~6.4 는 비워 둠)
  neonText("left", "HIGH SCORE", 1.0, 3.05, 0.42, NEON_CYAN, pulse);
  drawNeonGamepad("left", 2.4, 1.95, pulse);
  float[][] bolt = { {6.9, 3.0}, {7.5, 3.0}, {7.2, 2.4}, {7.6, 2.4}, {6.8, 1.4}, {7.05, 2.1}, {6.65, 2.1} };
  neonShape("left", bolt, NEON_YELLOW, pulse * flicker);
  // ---- 오른쪽 벽: PRESS START 글자(깜빡임), 하트, 별, 세모·동그라미
  boolean blinkOn = (millis() / 600) % 2 == 0;
  neonText("right", "PRESS START", 7.2, 3.05, 0.42, NEON_YELLOW, blinkOn ? pulse : 0.25);
  float[][] heart = new float[24][2];
  for (int i = 0; i < 24; i++) {                       // 하트 곡선 (sin, cos 로 그린 모양)
    float t = TWO_PI * i / 24;
    heart[i][0] = 6.4 - 0.032 * 16 * pow(sin(t), 3);
    heart[i][1] = 2.05 + 0.032 * (13 * cos(t) - 5 * cos(2 * t) - 2 * cos(3 * t) - cos(4 * t));
  }
  neonShape("right", heart, NEON_PINK, pulse);
  float[][] star = new float[10][2];
  for (int i = 0; i < 10; i++) {
    float a = -HALF_PI + TWO_PI * i / 10 + millis() * 0.0004, rr = i % 2 == 0 ? 0.55 : 0.23;   // 천천히 돎
    star[i][0] = 4.4 + rr * cos(a);
    star[i][1] = 2.05 - rr * sin(a);
  }
  neonShape("right", star, NEON_YELLOW, pulse);
  float[][] tri = { {2.9, 1.6}, {2.3, 1.6}, {2.6, 2.15} };
  neonShape("right", tri, NEON_CYAN, pulse);
  neonShape("right", circlePts(1.7, 1.88, 0.27, 20), NEON_PINK, pulse);
  // ---- 천장: 가운데 네온 사각형 두 겹 + 대각선 (위를 보면 보임)
  for (int k = 0; k < 2; k++) {
    float m = 1.2 + k * 0.9;
    float[][] ring = { {-ROOM_W + m, m}, {ROOM_W - m, m}, {ROOM_W - m, ROOM_D - m}, {-ROOM_W + m, ROOM_D - m} };
    for (int i = 0; i < 4; i++) {
      float[] a = ring[i], b = ring[(i + 1) % 4];
      neonLine(a[0], ROOM_H - 0.01, a[1], b[0], ROOM_H - 0.01, b[1], k == 0 ? NEON_PINK : NEON_CYAN, 2, pulse);
    }
  }
  // 천장 가운데 원 + 바퀴살 (천천히 돎)
  for (int i = 0; i < 32; i++) {
    float a1 = TWO_PI * i / 32, a2 = TWO_PI * (i + 1) / 32;
    neonLine(1.0 * cos(a1), ROOM_H - 0.01, 4 + 1.0 * sin(a1), 1.0 * cos(a2), ROOM_H - 0.01, 4 + 1.0 * sin(a2), NEON_YELLOW, 2, pulse);
  }
  for (int i = 0; i < 8; i++) {
    float a = TWO_PI * i / 8 + millis() * 0.0005;
    neonLine(1.0 * cos(a), ROOM_H - 0.01, 4 + 1.0 * sin(a), 2.0 * cos(a), ROOM_H - 0.01, 4 + 2.0 * sin(a), i % 2 == 0 ? NEON_PINK : NEON_CYAN, 1.5, pulse);
  }
  // 천장 대각선
  neonLine(-ROOM_W, ROOM_H - 0.01, 0, -1.0, ROOM_H - 0.01, 3, NEON_CYAN, 1.2, 0.6 * pulse);
  neonLine(ROOM_W, ROOM_H - 0.01, 0, 1.0, ROOM_H - 0.01, 3, NEON_CYAN, 1.2, 0.6 * pulse);
  neonLine(-ROOM_W, ROOM_H - 0.01, ROOM_D, -1.0, ROOM_H - 0.01, 5, NEON_CYAN, 1.2, 0.6 * pulse);
  neonLine(ROOM_W, ROOM_H - 0.01, ROOM_D, 1.0, ROOM_H - 0.01, 5, NEON_CYAN, 1.2, 0.6 * pulse);
  // ---- 바닥 가운데 네온 원 (댄스 무대처럼 숨 쉬듯 커졌다 작아짐)
  float rr = 1.3 + 0.08 * sin(millis() * 0.003);
  for (int i = 0; i < 40; i++) {
    float a1 = TWO_PI * i / 40, a2 = TWO_PI * (i + 1) / 40;
    neonLine(rr * cos(a1), 0.01, 4 + rr * sin(a1), rr * cos(a2), 0.01, 4 + rr * sin(a2), NEON_YELLOW, 1.8, 0.8 * pulse);
  }
  // ---- 천장 테두리를 따라 도는 전구 (오락기 간판 불빛처럼 차례로 켜짐)
  noStroke();
  int step = (millis() / 120) % 3;
  for (int i = 0; i < 4; i++) {
    float[] c = corners[i], n = corners[(i + 1) % 4];
    float len = dist(c[0], c[1], n[0], n[1]);
    int count = int(len / 0.4);
    for (int j = 0; j < count; j++) {
      float t = (j + 0.5) / count;
      PVector bp = projW(lerp(c[0], n[0], t) * 0.995, ROOM_H - 0.18, lerp(c[1], n[1], t) * 0.998 + 0.01);
      if (bp == null) continue;
      boolean on = (j + i) % 3 == step;
      float s = max(2, 0.07 * bp.z);
      fill(on ? color(255, 240, 160) : color(120, 70, 40), on ? 255 : 160);
      ellipse(bp.x, bp.y, s, s);
      if (on) { fill(255, 220, 120, 50); ellipse(bp.x, bp.y, s * 3, s * 3); }
    }
  }
  // 뒷벽 간판: 네온 테두리 + GAME ROOM 글자 (농구대 백보드보다 위)
  float[][] frame = { {-1.7, 3.05}, {1.7, 3.05}, {1.7, 3.8}, {-1.7, 3.8} };
  neonShape("back", frame, NEON_CYAN, pulse);
  PVector p = projW(0, 3.42, ROOM_D - 0.01);
  if (p != null) {
    textAlign(CENTER, CENTER);
    textSize(max(1, 0.42 * p.z));
    for (int k = 3; k >= 1; k--) {                     // 번지는 빛
      fill(NEON_PINK, 45 * flicker);
      text("GAME ROOM", p.x + k * 1.5, p.y);
      text("GAME ROOM", p.x - k * 1.5, p.y);
    }
    fill(255, 200, 240, 255 * flicker);
    text("GAME ROOM", p.x, p.y);
    // 간판 양옆의 흐르는 화살표 >>>  <<<
    for (int k = 0; k < 3; k++) {
      float g = ((millis() / 200 + k) % 3 == 0) ? 1 : 0.35;
      float ox = 1.95 + k * 0.32;
      float[][] rArrow = { {ox, 3.62}, {ox + 0.2, 3.42}, {ox, 3.22} };
      float[][] lArrow = { {-ox, 3.62}, {-ox - 0.2, 3.42}, {-ox, 3.22} };
      for (float[][] ar : new float[][][] {rArrow, lArrow})
        for (int i = 0; i < 2; i++) {
          PVector a = wallPoint("back", ar[i][0], ar[i][1]), b = wallPoint("back", ar[i + 1][0], ar[i + 1][1]);
          neonLine(a.x, a.y, a.z, b.x, b.y, b.z, NEON_YELLOW, 2.5, g * pulse);
        }
    }
    // 오른쪽 위 구석: 1UP, INSERT COIN (깜빡)
    neonText("back", "1UP", 2.7, 2.55, 0.3, NEON_PINK, pulse);
    if ((millis() / 500) % 2 == 0) neonText("back", "INSERT COIN", 1.45, 0.9, 0.2, NEON_CYAN, pulse);
    textAlign(LEFT, BASELINE);
  }
  noStroke();
}

// ---------------------------------------------------------------- 방과 물체 그리기 (먼 것부터)
void drawRoom() {
  if (theme.equals("game")) { drawGameRoom(); return; }
  if (theme.equals("court")) {                    // 농구장 배경 (Theme.pde). 꽉 찬 벽이 문틀을 덮으니 문틀을 다시 그림
    drawCourtRoom();
    if (door != null) door.drawFrame();
    return;
  }
  boolean space = theme.equals("space");
  // 바닥 격자 (4장 반복 규칙)
  strokeWeight(1);
  color gridC = space ? color(50, 70, 130, 170) : color(58, 62, 78);       // 우주: 유리 바닥처럼 옅은 파란 격자
  for (int i = -int(ROOM_W); i <= ROOM_W; i++) {
    stroke(i == 0 ? (space ? color(110, 150, 240, 200) : color(90, 100, 130)) : gridC);
    line3D(i, 0, 0, i, 0, ROOM_D);
  }
  for (int k = 0; k <= ROOM_D; k++) {
    stroke(gridC);
    line3D(-ROOM_W, 0, k, ROOM_W, 0, k);
  }
  // 벽 테두리 + 천장 모서리
  stroke(space ? color(130, 170, 255, 150) : color(110, 118, 150)); strokeWeight(2);
  float[][] corners = { {-ROOM_W, 0}, {ROOM_W, 0}, {ROOM_W, ROOM_D}, {-ROOM_W, ROOM_D} };
  for (int i = 0; i < 4; i++) {
    float[] c = corners[i], n = corners[(i + 1) % 4];
    line3D(c[0], 0, c[1], c[0], ROOM_H, c[1]);
    line3D(c[0], ROOM_H, c[1], n[0], ROOM_H, n[1]);
  }
  // 정면 벽에 포스터 느낌의 사각형 하나 (기준점 역할). 농구대가 있으면 겹쳐 보여서 안 그림. 우주에선 안 그림
  if (hoops.size() > 0 || space || findWindow("back") != null) return;   // 창문을 달면 그 자리는 창문
  if (door != null && door.wall.equals("back") && abs(door.pos) < 1.6) return;   // 문이 그 자리에 있으면
  stroke(200, 80, 70); strokeWeight(3);
  line3D(-1, 1.2, ROOM_D, 1, 1.2, ROOM_D);
  line3D(1, 1.2, ROOM_D, 1, 2.4, ROOM_D);
  line3D(1, 2.4, ROOM_D, -1, 2.4, ROOM_D);
  line3D(-1, 2.4, ROOM_D, -1, 1.2, ROOM_D);
}

// 깊이 정렬용
class Drawable {
  float depth; Ball ball; Box box; boolean isHand;
  int part = 0;                 // 통(open 상자)은 둘로 나눠 그린다: 1 = 안쪽이 보이는 벽(먼저), 2 = 바깥이 보이는 벽(나중)
  Drawable(float d, Ball b, Box x, boolean h) { depth = d; ball = b; box = x; isHand = h; }
  Drawable(float d, Box x, int part) { depth = d; box = x; this.part = part; }
  Hoop hoop;                    // 농구대: part 0 = 받침대·기둥·백보드, 1 = 림·그물 뒤쪽 절반, 2 = 앞쪽 절반
  boolean isHammer = false;     // 망치 (Hammer.pde)
  boolean isMole = false;       // 두더지잡기 기계 (MoleMachine.pde)
}

Drawable hoopPart(float depth, Hoop h, int part) {
  Drawable d = new Drawable(depth, null, null, false);
  d.hoop = h; d.part = part;
  return d;
}

// world = 방에 있는 물체(공, 상자, 농구대, 바닥의 망치, 두더지 기계), mine = 내 손과 손에 든 것(망치, 공)
void drawObjects(boolean world, boolean mine) {
  ArrayList<Drawable> list = new ArrayList<Drawable>();
  for (Ball b : balls) list.add(new Drawable(player.toCamera(b.pos.x, b.pos.y, b.pos.z).z, b, null, false));
  for (Box x : boxes) {
    if (!x.open) { list.add(new Drawable(player.toCamera(x.x, x.top() / 2, x.z).z, null, x, false)); continue; }
    // 통: 안쪽 면이 보이는 벽 → (안에 든 공) → 바깥 면이 보이는 벽 순서가 되도록 깊이를 양 끝으로 잡는다
    float near = Float.MAX_VALUE, far = -Float.MAX_VALUE;
    for (int i = 0; i < 4; i++) {
      float cz = player.toCamera(x.x + (i % 2 == 0 ? -1 : 1) * x.w / 2, x.top() / 2, x.z + (i < 2 ? -1 : 1) * x.d / 2).z;
      near = min(near, cz); far = max(far, cz);
    }
    list.add(new Drawable(far + 0.01, x, 1));
    list.add(new Drawable(near - 0.01, x, 2));
  }
  for (Hoop h : hoops) {          // 림 안을 지나는 공이 뒤쪽 그물과 앞쪽 그물 사이에 그려지도록 셋으로 나눈다
    float rc = player.toCamera(h.rimX(), h.RIM_Y, h.rimZ()).z;
    PVector bc = h.boardCenter();
    list.add(hoopPart(player.toCamera(bc.x, bc.y, bc.z).z, h, 0));
    list.add(hoopPart(rc + 0.2, h, 1));
    list.add(hoopPart(rc - 0.2, h, 2));
  }
  list.add(new Drawable(player.toCamera(hand.pos.x, hand.pos.y, hand.pos.z).z, null, null, true));
  PVector hm = hammer.center();
  Drawable hd = new Drawable(player.toCamera(hm.x, hm.y, hm.z).z, null, null, false);
  hd.isHammer = true;
  list.add(hd);
  if (moleMachine != null) {      // 기계 뒤쪽 모서리 깊이로: 기계 위에 있는 망치·공은 기계보다 나중에 그려진다
    MoleMachine m = moleMachine;
    PVector back = m.L(0, m.TOP_H, m.D / 2);
    Drawable md = new Drawable(player.toCamera(back.x, back.y, back.z).z, null, null, false);
    md.isMole = true;
    list.add(md);
  }
  list.sort((p, q) -> Float.compare(q.depth, p.depth));   // 먼 것부터 (painter's algorithm)

  // 그림자 먼저 (깊이감)
  noStroke();
  for (Ball b : balls) if ((b.held ? mine : world)) drawShadow(b.pos, b.r, b.pos.y);
  if (hand.visible && mine) drawShadow(hand.pos, hand.HAND_R, hand.pos.y);
  if (hammer.held ? mine : world) hammer.drawShadow();

  for (Drawable d : list) {
    boolean isMine = d.isHand || (d.isHammer && hammer.held) || (d.ball != null && d.ball.held);
    if (isMine ? !mine : !world) continue;
    if (d.isHand) { if (hand.holding == null) drawHand(); }
    else if (d.isHammer) hammer.draw();
    else if (d.isMole) moleMachine.draw();
    else if (d.hoop != null) { if (d.part == 0) drawHoopStructure(d.hoop); else drawHoopRim(d.hoop, d.part == 1); }
    else if (d.box != null) { if (d.part == 0) drawBox(d.box); else drawBin(d.box, d.part); }
    else drawBall(d.ball);
  }
  if (!mine) return;
  if (hand.holding != null) drawHand();   // 들고 있을 땐 손가락이 공을 덮도록 맨 위에
  hammer.drawSparks();                    // 때린 자리 번쩍임은 맨 위에
}

// MediaPipe 21개 관절 연결 (뼈대)
final int[][] BONES = {
  {0,1},{1,2},{2,3},{3,4},        // 엄지
  {0,5},{5,6},{6,7},{7,8},        // 검지
  {9,10},{10,11},{11,12},         // 중지
  {13,14},{14,15},{15,16},        // 약지
  {0,17},{17,18},{18,19},{19,20}, // 새끼
  {5,9},{9,13},{13,17}            // 손바닥
};

void drawShadow(PVector p, float r, float h) {
  PVector s = project(player.toCamera(p.x, 0.001, p.z));
  if (s == null) return;
  float fade = constrain(1 - h / 2.5, 0.15, 1);
  fill(0, 0, 0, 110 * fade);
  ellipse(s.x, s.y, 2 * r * s.z, 2 * r * s.z * 0.35);
}

// 장애물 상자
void drawBox(Box b) {
  float hh = b.top();
  if (hh < 0.01) return;
  drawCuboid(b.x - b.w / 2, b.x + b.w / 2, hh, b.z - b.d / 2, b.z + b.d / 2, 214, 140, 70);
}

// 통(위가 뚫린 상자). part 1 = 카메라에서 안쪽 면이 보이는 벽 + 바닥, part 2 = 바깥 면이 보이는 벽.
// 안에 든 공은 깊이 정렬로 이 둘 사이에 그려져서, 앞벽이 공의 아랫부분을 가린다.
void drawBin(Box b, int part) {
  float hh = b.top();
  if (hh < 0.01) return;
  float x0 = b.x - b.w / 2, x1 = b.x + b.w / 2, z0 = b.z - b.d / 2, z1 = b.z + b.d / 2;
  // 벽 순서(Box.walls): 왼쪽, 오른쪽, 앞, 뒤.  카메라가 벽의 바깥쪽에 있으면 "앞을 가리는 벽"
  boolean[] outer = { player.x < x0, player.x > x1, player.z < z0, player.z > z1 };
  float[][] ws = b.walls();
  if (part == 1) {                         // 통 바닥: 살짝 어둡게 (공 그림자가 비쳐 보이도록 반투명)
    PVector[] f = new PVector[4];
    float[][] fc = { {x0, z0}, {x1, z0}, {x1, z1}, {x0, z1} };
    boolean ok = true;
    for (int i = 0; i < 4; i++) { f[i] = project(player.toCamera(fc[i][0], 0.002, fc[i][1])); if (f[i] == null) ok = false; }
    if (ok) { noStroke(); fill(60, 38, 18, 150); quad(f[0].x, f[0].y, f[1].x, f[1].y, f[2].x, f[2].y, f[3].x, f[3].y); }
  }
  // 이번에 그릴 벽들을 먼 것부터
  int[] idx = new int[4]; float[] dep = new float[4]; int n = 0;
  for (int i = 0; i < 4; i++) {
    if (outer[i] != (part == 2)) continue;
    idx[n] = i;
    dep[n] = player.toCamera((ws[i][0] + ws[i][1]) / 2, hh / 2, (ws[i][2] + ws[i][3]) / 2).z;
    n++;
  }
  for (int i = 1; i < n; i++) {
    for (int j = i; j > 0 && dep[j] > dep[j - 1]; j--) {
      float td = dep[j]; dep[j] = dep[j - 1]; dep[j - 1] = td;
      int ti = idx[j]; idx[j] = idx[j - 1]; idx[j - 1] = ti;
    }
  }
  for (int i = 0; i < n; i++) {
    float[] s = ws[idx[i]];
    drawCuboid(s[0], s[1], hh, s[2], s[3], 196, 152, 98);
  }
}

// 바닥에 놓인 직육면체: 꼭짓점 8개를 투영해서 보이는 면을 먼 것부터 칠한다
void drawCuboid(float x0, float x1, float hh, float z0, float z1, float cr, float cg, float cb) {
  float[][] c = { {x0, 0, z0}, {x1, 0, z0}, {x1, 0, z1}, {x0, 0, z1}, {x0, hh, z0}, {x1, hh, z0}, {x1, hh, z1}, {x0, hh, z1} };
  PVector[] cam = new PVector[8], s = new PVector[8];
  boolean allVisible = true;
  for (int i = 0; i < 8; i++) {
    cam[i] = player.toCamera(c[i][0], c[i][1], c[i][2]);
    s[i] = project(cam[i]);
    if (s[i] == null) allVisible = false;
  }
  if (!allVisible) {                       // 카메라에 너무 가까우면 선으로만
    stroke(cr, cg, cb); strokeWeight(2);
    int[][] edges = { {0,1},{1,2},{2,3},{3,0},{4,5},{5,6},{6,7},{7,4},{0,4},{1,5},{2,6},{3,7} };
    for (int[] e : edges) line3D(c[e[0]][0], c[e[0]][1], c[e[0]][2], c[e[1]][0], c[e[1]][1], c[e[1]][2]);
    return;
  }
  int[][] faces = { {4, 5, 6, 7}, {0, 1, 5, 4}, {1, 2, 6, 5}, {2, 3, 7, 6}, {3, 0, 4, 7} };   // 윗면, 앞, 오른쪽, 뒤, 왼쪽
  float[] shade = { 1.0, 0.82, 0.66, 0.5, 0.66 };
  float[] depth = new float[5];
  int[] order = { 0, 1, 2, 3, 4 };
  for (int f = 0; f < 5; f++) {
    for (int k = 0; k < 4; k++) depth[f] += cam[faces[f][k]].z;
  }
  for (int i = 1; i < 5; i++) {            // 먼 면부터 (삽입 정렬)
    for (int j = i; j > 0 && depth[order[j]] > depth[order[j - 1]]; j--) {
      int t = order[j]; order[j] = order[j - 1]; order[j - 1] = t;
    }
  }
  stroke(cr * 0.42, cg * 0.4, cb * 0.36); strokeWeight(1.5);
  for (int i = 0; i < 5; i++) {
    int f = order[i];
    fill(cr * shade[f], cg * shade[f], cb * shade[f]);
    quad(s[faces[f][0]].x, s[faces[f][0]].y, s[faces[f][1]].x, s[faces[f][1]].y,
         s[faces[f][2]].x, s[faces[f][2]].y, s[faces[f][3]].x, s[faces[f][3]].y);
  }
}

// 농구공 솔기: 공의 로컬 좌표(단위구) 위 곡선 4개 — 가로 큰 원, 세로 큰 원, 양옆 곡선
PVector[][] seams = null;
PVector[] pebbles = null;
void buildSeams() {
  int n = 56;
  float k = 0.62, rr = sqrt(1 - k * k);
  seams = new PVector[4][n + 1];
  for (int i = 0; i <= n; i++) {
    float a = TWO_PI * i / n;
    seams[0][i] = new PVector(cos(a), 0, sin(a));
    seams[1][i] = new PVector(0, cos(a), sin(a));
    seams[2][i] = new PVector(k, rr * cos(a), rr * sin(a));
    seams[3][i] = new PVector(-k, rr * cos(a), rr * sin(a));
  }
  randomSeed(7);
  pebbles = new PVector[160];                     // 오돌토돌한 표면 점
  for (int i = 0; i < pebbles.length; i++) pebbles[i] = PVector.random3D();
  randomSeed(millis());
}

// 로컬 단위벡터 → 월드 점이 카메라를 향한 면(보이는 반구)에 있으면 화면 좌표, 아니면 null
PVector ballSurface(Ball b, PVector lp, PVector eye) {
  float[] m = b.rot;
  float nx = m[0] * lp.x + m[1] * lp.y + m[2] * lp.z;
  float ny = m[3] * lp.x + m[4] * lp.y + m[5] * lp.z;
  float nz = m[6] * lp.x + m[7] * lp.y + m[8] * lp.z;
  float wx = b.pos.x + nx * b.r, wy = b.pos.y + ny * b.r, wz = b.pos.z + nz * b.r;
  if (nx * (eye.x - wx) + ny * (eye.y - wy) + nz * (eye.z - wz) <= 0) return null;
  return project(player.toCamera(wx, wy, wz));
}

void drawBasketball(Ball b) {
  PVector c = player.toCamera(b.pos.x, b.pos.y, b.pos.z);
  PVector s = project(c);
  if (s == null || c.z <= b.r) return;
  if (seams == null) buildSeams();
  float d = 2 * F() * b.r / sqrt(c.z * c.z - b.r * b.r);   // 실제 외곽선 크기 (가까우면 조금 더 큼) → 솔기 끝이 가장자리와 맞음
  float al = (b.held && hand.palmMode) ? 0.45 : 1;          // 손바닥에 받치고 있으면 반투명 → 공 너머로 농구대를 보며 조준
  noStroke();
  fill(118, 46, 20, 255 * al);                     ellipse(s.x, s.y, d, d);                                // 가장자리 그늘
  fill(192, 88, 40, 255 * al);                     ellipse(s.x - d * 0.04, s.y - d * 0.04, d * 0.9, d * 0.9);
  fill(220, 112, 56, 255 * al);                    ellipse(s.x - d * 0.1, s.y - d * 0.1, d * 0.62, d * 0.62);
  fill(255, 196, 150, 70 * al);                    ellipse(s.x - d * 0.2, s.y - d * 0.22, d * 0.28, d * 0.22); // 하이라이트
  PVector eye = new PVector(player.x, player.EYE, player.z);
  if (d > 28) {
    fill(120, 50, 24, 70 * al);
    float pd = max(1, d * 0.012);
    for (PVector p : pebbles) { PVector q = ballSurface(b, p, eye); if (q != null) ellipse(q.x, q.y, pd, pd); }
  }
  stroke(40, 22, 15, 255 * al); strokeWeight(max(1, d * 0.022)); noFill();
  for (PVector[] curve : seams) {
    PVector prev = null;
    for (PVector lp : curve) {
      PVector q = ballSurface(b, lp, eye);
      if (q != null && prev != null) line(prev.x, prev.y, q.x, q.y);
      prev = q;
    }
  }
  if (b.held) { noFill(); stroke(255, 255, 255, 200 * al); strokeWeight(3); ellipse(s.x, s.y, d + 10, d + 10); }
}

void drawBall(Ball b) {
  if (b.kind.equals("basketball")) { drawBasketball(b); return; }
  PVector s = project(player.toCamera(b.pos.x, b.pos.y, b.pos.z));
  if (s == null) return;
  float d = 2 * b.r * s.z;
  noStroke();
  fill(red(b.c) * 0.55, green(b.c) * 0.55, blue(b.c) * 0.55);
  ellipse(s.x, s.y, d, d);
  fill(b.c);
  ellipse(s.x - d * 0.08, s.y - d * 0.08, d * 0.82, d * 0.82);
  fill(255, 255, 255, 140);
  ellipse(s.x - d * 0.22, s.y - d * 0.24, d * 0.22, d * 0.18);
  if (b.held) { noFill(); stroke(255, 255, 255, 200); strokeWeight(3); ellipse(s.x, s.y, d + 10, d + 10); }
}

void drawHand() {
  if (!hand.visible) return;
  if (hand.tracked) {                       // 웹캠 추적 중엔 손 모양만 그림 (원 없음)
    if (hand.jointsReady) drawSkeletonHand();
    return;
  }
  // 여기부터는 마우스 손(M 키) 전용 원
  PVector s = project(player.toCamera(hand.pos.x, hand.pos.y, hand.pos.z));
  if (s == null) return;
  float d = 2 * hand.HAND_R * s.z;
  hand.screenR = d / 2;
  // 손바닥
  stroke(255, 230, 200); strokeWeight(2);
  fill(255, 220, 190, hand.pinch ? 230 : 120);
  ellipse(s.x, s.y, d, d);
  // 엄지·검지 두 점: 펴면 벌어지고 pinch면 붙음
  float gap = hand.pinch ? d * 0.05 : d * 0.45;
  fill(255, 240, 220);
  noStroke();
  ellipse(s.x - gap, s.y - d * 0.1, d * 0.3, d * 0.3);
  ellipse(s.x + gap, s.y - d * 0.1, d * 0.3, d * 0.3);
  if (hand.pinch) { noFill(); stroke(255, 255, 255); strokeWeight(2); ellipse(s.x, s.y, d * 1.25, d * 1.25); }
}

// 뼈대 손: 21개 관절을 pinch 점 기준 상대 좌표로 놓고 손 위치(hand.pos) 주변에 3D로 배치해 투영
boolean drawSkeletonHand() {
  float[] j = hand.joints;
  float depth = hand.depthNow;
  // 기준점 = 엄지끝·검지끝 중점 (hand.pos가 이 점에 대응)
  float cx0 = (j[4 * 2] + j[8 * 2]) / 2, cy0 = (j[4 * 2 + 1] + j[8 * 2 + 1]) / 2;
  PVector o = player.toWorld(0, 0, 0);
  PVector rgt = player.toWorld(1, 0, 0); rgt.sub(o);
  PVector up  = player.toWorld(0, 1, 0); up.sub(o);

  PVector[] sp = new PVector[21];
  for (int i = 0; i < 21; i++) {
    float dr = (j[i * 2] - cx0) * depth * 1.2;
    float du = -(j[i * 2 + 1] - cy0) * depth * 0.68;
    PVector w = PVector.add(hand.pos, PVector.mult(rgt, dr));
    w.add(PVector.mult(up, du));
    sp[i] = project(player.toCamera(w.x, w.y, w.z));
    if (sp[i] == null) return false;
  }
  float scale = sp[0].z;                  // 픽셀/미터
  hand.screenR = 0.06 * scale;

  // 손 크기 기준 = 손바닥 폭 (검지 뿌리 ~ 새끼 뿌리)
  float palmW = dist(sp[5].x, sp[5].y, sp[17].x, sp[17].y);
  float fw = max(palmW * 0.30, 6);        // 손가락 굵기
  color skin = color(255, 214, 180), shade = color(232, 180, 146), edge = color(150, 95, 70);
  int[][] fingers = { {1,2,3,4}, {5,6,7,8}, {9,10,11,12}, {13,14,15,16}, {17,18,19,20} };
  float[] thick = { 1.15, 1.0, 1.05, 0.95, 0.82 };   // 엄지가 가장 굵고 새끼가 가장 가늘다
  strokeCap(ROUND); strokeJoin(ROUND);

  // 1) 윤곽선: 손 전체를 살짝 굵게 어두운 색으로 먼저 그려서 하나의 실루엣으로 만든다
  for (int pass = 0; pass < 2; pass++) {
    float extra = pass == 0 ? 5 : 0;
    color c = pass == 0 ? edge : skin;
    // 손바닥 (손목-엄지뿌리-검지뿌리-...-새끼뿌리)
    stroke(c); strokeWeight(fw * 0.9 + extra); fill(c);
    beginShape();
    vertex(sp[0].x, sp[0].y); vertex(sp[1].x, sp[1].y); vertex(sp[5].x, sp[5].y);
    vertex(sp[9].x, sp[9].y); vertex(sp[13].x, sp[13].y); vertex(sp[17].x, sp[17].y);
    endShape(CLOSE);
    // 손가락: 뿌리는 굵게, 끝은 가늘게
    noFill();
    for (int f = 0; f < 5; f++) {
      int[] k = fingers[f];
      for (int i = 0; i < 3; i++) {
        float taper = 1.0 - i * 0.12;
        stroke(c); strokeWeight(fw * thick[f] * taper + extra);
        line(sp[k[i]].x, sp[k[i]].y, sp[k[i + 1]].x, sp[k[i + 1]].y);
      }
    }
  }
  // 2) 손가락 마디 주름 + 손톱 (살짝만)
  for (int f = 0; f < 5; f++) {
    int[] k = fingers[f];
    PVector tip = sp[k[3]], pre = sp[k[2]];
    float w = fw * thick[f] * 0.76;
    noStroke(); fill(255, 236, 222, 210);
    ellipse(lerp(pre.x, tip.x, 0.85), lerp(pre.y, tip.y, 0.85), w * 0.62, w * 0.62);   // 손톱
    stroke(shade); strokeWeight(max(1.5, fw * 0.07));
    for (int i = 1; i < 3; i++) {                                                     // 마디 주름
      PVector a = sp[k[i - 1]], m = sp[k[i]];
      float dx = m.x - a.x, dy = m.y - a.y, len = max(sqrt(dx * dx + dy * dy), 1);
      float nx = -dy / len * w * 0.3, ny = dx / len * w * 0.3;
      line(m.x - nx, m.y - ny, m.x + nx, m.y + ny);
    }
  }
  // 3) 집는 중 표시
  if (hand.pinch) {
    noFill(); stroke(255, 255, 140, 220); strokeWeight(3);
    float px = (sp[4].x + sp[8].x) / 2, py = (sp[4].y + sp[8].y) / 2;
    ellipse(px, py, fw * 1.8, fw * 1.8);
  }
  return true;
}

// 농구 제스처 표시: 부르는 중인 공에 줄어드는 고리, 받치고 있을 때 손바닥 고리, 슛 세기
void drawGestureHints() {
  if (hand.calling != null) {
    Ball b = hand.calling;
    PVector s = project(player.toCamera(b.pos.x, b.pos.y, b.pos.z));
    if (s != null) {
      float k = constrain(hand.callTime / 0.6, 0, 1), d = 2 * b.r * s.z;
      noFill(); stroke(255, 170, 60, 220); strokeWeight(3);
      arc(s.x, s.y, d + 26, d + 26, -HALF_PI, -HALF_PI + TWO_PI * k);
    }
  }
  String tip = null;
  if (hand.palmMode && arm.ok) {
    tip = arm.extending ? "슛!" : arm.set ? "셋 OK - 팔을 쭉 펴면서 슛, 놓을 때 손목 스냅" :
          "팔꿈치를 굽혀 공을 이마 앞으로 (셋)";
  }
  else if (hand.palmMode) tip = hand.armed ? "슛!" : "십자선을 농구대에 맞추고 손을 위로 쭉 밀면 슛 (팔이 안 보여서 밀기 방식)";
  else if (hand.calling != null) tip = "손바닥을 그대로 내밀고 있으면 공이 손으로 와요";
  else if (hand.open && hand.tracked) {
    for (Ball b : balls) if (b.kind.equals("basketball")) { tip = "손바닥을 농구공 쪽으로 내밀어 보세요"; break; }
  }
  if (millis() - hand.snapAt < 1200) tip = "손목 스냅 좋아요! (백스핀)";
  if (millis() - shotFeedbackAt < 2500) {                       // 빗나간 슛: 어디로 갔는지
    tip = shotFeedback + (millis() - hand.lastPushAt < 6000 ? "   (방금 힘 " + nf(hand.lastPush, 1, 2) + ")" : "");
  }
  if (tip != null) {
    textAlign(CENTER, CENTER); textSize(18);
    float w = textWidth(tip) + 28, y = 74;                       // 화면 위쪽 (손·공을 가리지 않게)
    noStroke(); fill(10, 12, 18, 170); rect(width / 2 - w / 2, y - 16, w, 32, 8);
    fill(255, 196, 110); text(tip, width / 2, y);
    textSize(14);
  }
}

void drawHUD() {
  fill(255, 200); noStroke();
  textSize(14);
  textAlign(LEFT, TOP);
  String mode = hand.tracked ? "HAND: webcam tracker" : (mouseHand ? "HAND: mouse (M = off)" : "HAND: none (show your hand / M = mouse hand)");
  String hammerText = hammer.held ? "   HAMMER: holding (open hand = put down)  hits " + hammer.hits
                                  : (hammer.canGrab() ? "   HAMMER: make a fist to pick up" : "");
  text(mode + "    pinch: " + (hand.pinch ? "YES" : "no") + "   fist: " + (hand.fist ? "YES" : "no") + " (" + hand.folded + "/4)"
       + (hand.holding != null ? "   holding" : "") + hammerText, 14, 12);
  text("WASD move   <- -> turn   up/down look   R reset   Enter = AI prompt   " + int(frameRate) + " fps", 14, 32);
  // 중앙 크로스헤어
  stroke(255, 90); strokeWeight(1);
  line(width / 2 - 8, height / 2, width / 2 + 8, height / 2);
  line(width / 2, height / 2 - 8, width / 2, height / 2 + 8);
}
