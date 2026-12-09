// 직접 원근 투영 렌더러 (P3D 없이 2D로 3D 그리기)
//  화면x = width/2  + cx * F / cz
//  화면y = height/2 - cy * F / cz        (F = 초점거리, cz = 카메라 앞 거리)
// 교재 8장 변환의 원리를 수식으로 직접 구현한 것. 6장 예제의 screenX/screenY와 같은 역할.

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

void drawRoom() {
  // 바닥 격자 (4장 반복 규칙)
  strokeWeight(1);
  for (int i = -int(ROOM_W); i <= ROOM_W; i++) {
    stroke(i == 0 ? color(90, 100, 130) : color(58, 62, 78));
    line3D(i, 0, 0, i, 0, ROOM_D);
  }
  for (int k = 0; k <= ROOM_D; k++) {
    stroke(58, 62, 78);
    line3D(-ROOM_W, 0, k, ROOM_W, 0, k);
  }
  // 벽 테두리 + 천장 모서리
  stroke(110, 118, 150); strokeWeight(2);
  float[][] corners = { {-ROOM_W, 0}, {ROOM_W, 0}, {ROOM_W, ROOM_D}, {-ROOM_W, ROOM_D} };
  for (int i = 0; i < 4; i++) {
    float[] c = corners[i], n = corners[(i + 1) % 4];
    line3D(c[0], 0, c[1], c[0], ROOM_H, c[1]);
    line3D(c[0], ROOM_H, c[1], n[0], ROOM_H, n[1]);
  }
  // 정면 벽에 포스터 느낌의 사각형 하나 (기준점 역할). 농구대가 있으면 겹쳐 보여서 안 그림
  if (hoops.size() > 0) return;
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
}

Drawable hoopPart(float depth, Hoop h, int part) {
  Drawable d = new Drawable(depth, null, null, false);
  d.hoop = h; d.part = part;
  return d;
}

void drawObjects() {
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
    float rc = player.toCamera(h.x, h.RIM_Y, h.rimZ()).z;
    list.add(hoopPart(player.toCamera(h.x, h.BOARD_BOTTOM + h.BOARD_H / 2, h.boardZ()).z, h, 0));
    list.add(hoopPart(rc + 0.2, h, 1));
    list.add(hoopPart(rc - 0.2, h, 2));
  }
  list.add(new Drawable(player.toCamera(hand.pos.x, hand.pos.y, hand.pos.z).z, null, null, true));
  list.sort((p, q) -> Float.compare(q.depth, p.depth));   // 먼 것부터 (painter's algorithm)

  // 그림자 먼저 (깊이감)
  noStroke();
  for (Ball b : balls) drawShadow(b.pos, b.r, b.pos.y);
  if (hand.visible) drawShadow(hand.pos, hand.HAND_R, hand.pos.y);

  for (Drawable d : list) {
    if (d.isHand) { if (hand.holding == null) drawHand(); }
    else if (d.hoop != null) { if (d.part == 0) drawHoopStructure(d.hoop); else drawHoopRim(d.hoop, d.part == 1); }
    else if (d.box != null) { if (d.part == 0) drawBox(d.box); else drawBin(d.box, d.part); }
    else drawBall(d.ball);
  }
  if (hand.holding != null) drawHand();   // 들고 있을 땐 손가락이 공을 덮도록 맨 위에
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
  text(mode + "    pinch: " + (hand.pinch ? "YES" : "no") + (hand.holding != null ? "   holding" : ""), 14, 12);
  text("WASD move   <- -> turn   up/down look   R reset   Enter = AI prompt   " + int(frameRate) + " fps", 14, 32);
  // 중앙 크로스헤어
  stroke(255, 90); strokeWeight(1);
  line(width / 2 - 8, height / 2, width / 2 + 8, height / 2);
  line(width / 2, height / 2 - 8, width / 2, height / 2 + 8);
}
