import java.util.Arrays;
import java.util.List;

// 점수판: 벽에 붙는 전광판 (에이전트 add_scoreboard). 골 / 슛 / 성공률 / 연속 골.
// 판 얼굴은 PGraphics 에 한 번 그려 두고(점수가 바뀔 때만 다시), 벽 위에 원근에 맞춰 세로 띠로 나눠 붙인다.
// (JAVA2D 렌더러는 사각형에 이미지를 원근으로 입히지 못해서, 띠마다 아핀 변환으로 근사)

int goals = 0, shots = 0, streak = 0, bestStreak = 0;
PFont sbLabelFont, sbDigitFont;

void resetScore() {
  goals = shots = streak = bestStreak = 0;
  for (Hoop h : hoops) h.score = 0;
}

// 이 PC 에 있는 첫 번째 글꼴 (없으면 Processing 기본 글꼴)
PFont pickFont(String[] names, int size) {
  List<String> have = Arrays.asList(PFont.list());
  for (String n : names) if (have.contains(n)) return createFont(n, size, true);
  return createFont("SansSerif", size, true);
}

class Scoreboard {
  String wall;                   // "left" | "right" | "back"(정면 먼 벽, z=D) | "front"(시작 위치 등 뒤 벽, z=0)
  float pos;                     // 벽을 따라 판 가운데 위치 (left/right: z, back/front: x)
  final float W = 1.7, H = 0.95, Y0 = 1.55;   // 판 크기(m), 아래 모서리 높이
  final int FW = 480, FH = 268, NS = 24;      // 얼굴 해상도, 원근용 띠 개수
  PGraphics face;
  PImage[] strips;
  int[] edges;
  String drawnKey = "";

  Scoreboard(String wall, float pos) {
    this.wall = wall;
    boolean across = wall.equals("back") || wall.equals("front");   // x 방향으로 놓이는 벽
    float lim = across ? ROOM_W - W / 2 - 0.1 : ROOM_D - W / 2 - 0.1;
    this.pos = constrain(pos, across ? -lim : W / 2 + 0.3, lim);
  }

  // 판 위의 점: u = 0(보는 사람 기준 왼쪽)..1(오른쪽), v = 0(아래)..1(위)
  PVector at(float u, float v) {
    float y = Y0 + v * H, off = (u - 0.5) * W;
    if (wall.equals("left"))  return new PVector(-ROOM_W + 0.02, y, pos + off);
    if (wall.equals("right")) return new PVector( ROOM_W - 0.02, y, pos - off);
    if (wall.equals("front")) return new PVector(pos - off, y, 0.02);   // -z 를 보고 서면 왼쪽이 +x
    return new PVector(pos + off, y, ROOM_D - 0.02);
  }

  PVector screen(float u, float v) { PVector p = at(u, v); return project(player.toCamera(p.x, p.y, p.z)); }

  void refresh() {
    boolean flash = millis() - goalAt < 1200;
    String key = goals + "/" + shots + "/" + streak + "/" + bestStreak + "/" + (flash ? (millis() / 150) % 2 : -1);
    if (key.equals(drawnKey) && strips != null) return;
    drawnKey = key;
    if (face == null) {
      face = createGraphics(FW, FH);
      if (sbLabelFont == null) {
        sbLabelFont = pickFont(new String[] { "Malgun Gothic Bold", "Malgun Gothic", "Noto Sans CJK KR Bold", "Noto Sans CJK KR" }, 30);
        sbDigitFont = pickFont(new String[] { "Consolas Bold", "Consolas", "DejaVu Sans Mono Bold", "Monospaced.bold" }, 150);
      }
    }
    boolean lit = flash && (millis() / 150) % 2 == 0;
    face.beginDraw();
    face.background(lit ? color(90, 38, 8) : color(12, 12, 16));
    face.noFill(); face.stroke(72, 76, 88); face.strokeWeight(8); face.rect(4, 4, FW - 8, FH - 8, 12);
    face.textFont(sbLabelFont);
    face.textAlign(CENTER, TOP); face.textSize(26); face.fill(225, 228, 235);
    face.text(flash ? "골인!" : "SCORE", FW / 2, 14);
    // LED 숫자: 꺼진 칸(88)을 어둡게 깔고 그 위에 점수
    String g = nf(goals, 2), ghost = goals > 99 ? "888" : "88";
    face.textFont(sbDigitFont); face.textSize(140); face.textAlign(CENTER, CENTER);
    face.fill(52, 22, 8);    face.text(ghost, FW / 2, 112);
    face.fill(255, 122, 32); face.text(g, FW / 2, 112);
    // 아래 줄: 슛 / 성공률 / 연속
    String[] label = { "슛", "성공률", "연속 (최고)" };
    String[] value = { str(shots), shots > 0 ? min(100, round(100.0 * goals / shots)) + "%" : "-", streak + " (" + bestStreak + ")" };
    for (int i = 0; i < 3; i++) {
      float cx = FW * (i + 0.5) / 3;
      face.stroke(40, 42, 50); face.strokeWeight(2);
      if (i > 0) face.line(FW * i / 3.0, 196, FW * i / 3.0, FH - 16);
      face.noStroke();
      face.textFont(sbLabelFont); face.textAlign(CENTER, TOP);
      face.textSize(18); face.fill(150, 156, 170); face.text(label[i], cx, 196);
      face.textSize(30); face.fill(255, 196, 70);   face.text(value[i], cx, 220);
    }
    face.endDraw();
    // 세로 띠로 자르기 (이웃 띠와 1px 겹치게)
    strips = new PImage[NS];
    edges = new int[NS + 1];
    for (int i = 0; i <= NS; i++) edges[i] = i * FW / NS;
    for (int i = 0; i < NS; i++) strips[i] = face.get(edges[i], 0, min(edges[i + 1] + 1, FW) - edges[i], FH);
  }

  void draw() {
    // 판 뒤 그림자 + 테두리(두께감)
    noStroke(); fill(0, 0, 0, 90);
    PVector a = screen(-0.02, -0.04), b = screen(1.02, -0.04), c = screen(1.02, 1.03), d = screen(-0.02, 1.03);
    if (a == null || b == null || c == null || d == null) return;
    quad(a.x, a.y, b.x, b.y, c.x, c.y, d.x, d.y);
    refresh();
    for (int i = 0; i < NS; i++) {
      float u0 = edges[i] / (float) FW, u1 = edges[i + 1] / (float) FW;
      PVector tl = screen(u0, 1), tr = screen(u1, 1), bl = screen(u0, 0), br = screen(u1, 0);
      if (tl == null || tr == null || bl == null || br == null) continue;
      // 띠 가운데 높이로 아핀 근사 (좌우 높이가 다른 원근을 띠마다 나눠서 맞춤)
      float w = strips[i].width;
      float sx = (tr.x - tl.x + br.x - bl.x) / 2 / (edges[i + 1] - edges[i]);
      float sy = (tr.y - tl.y + br.y - bl.y) / 2 / (edges[i + 1] - edges[i]);
      float vx = ((bl.x - tl.x) + (br.x - tr.x)) / 2 / FH, vy = ((bl.y - tl.y) + (br.y - tr.y)) / 2 / FH;
      pushMatrix();
      applyMatrix(sx, vx, tl.x, sy, vy, tl.y);
      image(strips[i], 0, 0, w, FH);
      popMatrix();
    }
    // 벽에 고정하는 금속 테두리
    stroke(70, 74, 84); strokeWeight(max(2, 0.03 * pxPerM(at(0.5, 0.5).x, at(0.5, 0.5).y, at(0.5, 0.5).z)));
    PVector p0 = at(-0.01, -0.02), p1 = at(1.01, -0.02), p2 = at(1.01, 1.02), p3 = at(-0.01, 1.02);
    line3D(p0.x, p0.y, p0.z, p1.x, p1.y, p1.z); line3D(p1.x, p1.y, p1.z, p2.x, p2.y, p2.z);
    line3D(p2.x, p2.y, p2.z, p3.x, p3.y, p3.z); line3D(p3.x, p3.y, p3.z, p0.x, p0.y, p0.z);
  }
}

// 위치를 안 정했으면: 좌우 벽은 농구대 조금 앞쪽(슛하면서 같이 보이게), 뒷벽은 농구대 옆
float defaultScoreboardPos(String wall) {
  Hoop h = hoops.size() > 0 ? hoops.get(0) : null;
  if (wall.equals("back")) return h == null ? -2.2 : (h.x <= 0 ? h.x + 2.2 : h.x - 2.2);
  if (wall.equals("front")) return 0;
  return h == null ? 5.0 : h.rimZ() - 1.2;
}

Scoreboard findScoreboard(String wall) {
  for (Scoreboard s : scoreboards) if (s.wall.equals(wall)) return s;
  return null;
}
