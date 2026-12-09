// 나 기준 방향으로 벽에 설치하기: "내 앞에 / 왼쪽에 / 오른쪽에 / 뒤에 두더지잡기 설치해줘"
//
//  지금 서 있는 자리에서 그 방향(앞·왼쪽·오른쪽·뒤)으로 바닥을 따라 선을 쭉 긋고,
//  그 선이 처음 닿는 벽의 닿은 지점에 물건을 붙인다. → 같은 "왼쪽에"라도 어디 서서 어디를 보느냐에 따라 자리가 달라짐
//  농구대도 됨: 그 벽을 등지고 방 안쪽을 보며 섬 (hoopFor)
//  그 자리에 이미 다른 물건(두더지 기계·점수판·창문·농구대)이 있거나 구석이라 모자라면 벽을 따라 가까운 빈자리로 민다
//  에이전트는 op 에 rel: "front" | "left" | "right" | "behind" 만 붙여 보내고, 실제 벽·위치 계산은 여기서 한다
//  (스케치가 플레이어의 정확한 위치와 방향을 알고 있으니까)
//
//  벽 이름: back = 처음 보는 정면 먼 벽(z = ROOM_D), left = 왼쪽(x = -ROOM_W), right = 오른쪽(x = ROOM_W),
//           near = 처음 서 있는 곳 등 뒤 벽(z = 0)
//  pos     : 벽을 따라간 가운데 위치. back / near 는 x, left / right 는 z

class WallSpot {
  String wall;
  float pos;
  WallSpot(String wall, float pos) { this.wall = wall; this.pos = pos; }
}

String[] REL_NAMES = { "front", "left", "right", "behind" };
String relKo(String rel) {
  return rel.equals("left") ? "왼쪽" : rel.equals("right") ? "오른쪽" : rel.equals("behind") ? "뒤" : "앞";
}
String wallKo(String wall) {
  return wall.equals("left") ? "왼쪽 벽" : wall.equals("right") ? "오른쪽 벽" : wall.equals("near") ? "뒤쪽(처음 등 뒤) 벽" : "정면 벽";
}

// 나 기준 방향 → 바닥 위 방향 벡터 (Player.pde 와 같은 축: 앞 = (sin yaw, cos yaw), 오른쪽 = (cos yaw, -sin yaw))
PVector relDir(String rel) {
  float fx = sin(player.yaw), fz = cos(player.yaw);
  float rx = cos(player.yaw), rz = -sin(player.yaw);
  if (rel.equals("left"))   return new PVector(-rx, 0, -rz);
  if (rel.equals("right"))  return new PVector(rx, 0, rz);
  if (rel.equals("behind")) return new PVector(-fx, 0, -fz);
  return new PVector(fx, 0, fz);
}

// 내 자리에서 dir 방향으로 그은 선이 처음 닿는 벽과 그 지점
WallSpot rayToWall(PVector dir) {
  float px = constrain(player.x, -ROOM_W + 0.05, ROOM_W - 0.05), pz = constrain(player.z, 0.05, ROOM_D - 0.05);   // 옆방에 있으면 원래 방 가장자리에서
  float best = 1e9; String wall = "back";
  if (dir.x < -1e-4) { float t = (-ROOM_W - px) / dir.x; if (t < best) { best = t; wall = "left"; } }
  if (dir.x >  1e-4) { float t = ( ROOM_W - px) / dir.x; if (t < best) { best = t; wall = "right"; } }
  if (dir.z >  1e-4) { float t = (ROOM_D - pz) / dir.z;  if (t < best) { best = t; wall = "back"; } }
  if (dir.z < -1e-4) { float t = (0 - pz) / dir.z;       if (t < best) { best = t; wall = "near"; } }
  float hx = px + dir.x * best, hz = pz + dir.z * best;
  return new WallSpot(wall, (wall.equals("back") || wall.equals("near")) ? hx : hz);
}

// 벽을 따라 놓을 수 있는 범위 (물건 반폭 half 가 구석을 넘지 않게)
float wallMin(String wall, float half) { return (wall.equals("back") || wall.equals("near")) ? -ROOM_W + half + 0.1 : half + 0.1; }
float wallMax(String wall, float half) { return (wall.equals("back") || wall.equals("near")) ?  ROOM_W - half - 0.1 : ROOM_D - half - 0.1; }

// 그 벽에 이미 붙어 있는 물건들의 {가운데, 반폭}. skip = 지금 옮기려는 물건 종류(자기 자신은 빼고 셈)
ArrayList<float[]> wallTaken(String wall, String skip) {
  ArrayList<float[]> t = new ArrayList<float[]>();
  boolean alongX = wall.equals("back") || wall.equals("near");
  if (moleMachine != null && moleMachine.wall.equals(wall) && !skip.equals("mole"))
    t.add(new float[] { alongX ? moleMachine.x : moleMachine.z, 1.3 });          // 기계 + 옆의 START 버튼
  for (Scoreboard s : scoreboards)
    if (s.wall.equals(wall) && !(skip.equals("scoreboard"))) t.add(new float[] { s.pos, s.W / 2 });
  for (RoomWindow w : windows)
    if (w.wall.equals(wall) && !(skip.equals("window"))) t.add(new float[] { w.pos, w.W / 2 + w.FR });
  if (door != null && door.wall.equals(wall) && !skip.equals("door")) t.add(new float[] { door.pos, door.W / 2 + door.JAMB });
  for (Hoop h : hoops)                                                    // 벽을 등지고 선 농구대 (백보드 + 받침대)
    if (h.wall().equals(wall) && !skip.equals("hoop")) t.add(new float[] { alongX ? h.x : h.z, 0.8 });   // 백보드 1.5 m
  return t;
}

// 나 기준 방향(rel)으로 놓을 자리. half = 그 물건 반폭, kind = "mole" | "scoreboard" | "window"
WallSpot relativeSpot(String rel, float half, String kind) {
  WallSpot hit = rayToWall(relDir(rel));
  float lo = wallMin(hit.wall, half), hi = wallMax(hit.wall, half);
  float want = constrain(hit.pos, lo, hi);
  ArrayList<float[]> taken = wallTaken(hit.wall, kind);
  // 닿은 지점에서 시작해 양옆으로 5 cm 씩 넓혀 가며 빈자리 찾기
  for (int k = 0; k <= 160; k++) {
    for (int sgn = -1; sgn <= 1; sgn += 2) {
      float c = want + sgn * k * 0.05;
      if (c < lo || c > hi) continue;
      boolean free = true;
      for (float[] o : taken) if (abs(c - o[0]) < half + o[1] + 0.1) { free = false; break; }
      if (free) return new WallSpot(hit.wall, c);
      if (k == 0) break;
    }
  }
  return new WallSpot(hit.wall, want);                 // 빈자리가 없으면 그냥 닿은 지점 (겹칠 수 있음)
}

// 농구대: rel(나 기준 방향) 이나 wall 이 있으면 그 벽을 등지고 기둥이 벽에서 0.8 m 떨어진 곳에 방 안쪽을 보고 선다.
// 둘 다 없으면 예전처럼 x, z (정면 벽 쪽을 등지고 처음 서 있는 곳을 봄)
final float HOOP_FROM_WALL = 0.8;
Hoop hoopFor(JSONObject a) {
  String rel = a.getString("rel", "");
  String wall = a.getString("wall", "");
  WallSpot s = null;
  for (String r : REL_NAMES) if (r.equals(rel)) s = relativeSpot(rel, 0.6, "new_hoop");
  if (s == null && (wall.equals("back") || wall.equals("left") || wall.equals("right") || wall.equals("near"))) {
    float p = a.getFloat("pos", Float.NaN);
    if (Float.isNaN(p)) p = (wall.equals("back") || wall.equals("near")) ? 0 : ROOM_D / 2;
    s = new WallSpot(wall, constrain(p, wallMin(wall, 0.6), wallMax(wall, 0.6)));
  }
  if (s == null) return new Hoop(a.getFloat("x", 0), a.getFloat("z", 7.2));
  PVector in = wallInward(s.wall);
  PVector on = wallPoint(s.wall, s.pos, 0);
  Hoop h = new Hoop(on.x + in.x * HOOP_FROM_WALL, on.z + in.z * HOOP_FROM_WALL, in.x, in.z);
  String how = rel.length() > 0 ? "내 " + relKo(rel) + " → " : "";
  println("[HandVR] hoop placed " + (rel.length() > 0 ? rel + " of player (" + nf(player.x, 0, 2) + ", " + nf(player.z, 0, 2)
          + ", yaw " + int(degrees(player.yaw)) + ") -> " : "") + s.wall + " wall at " + nf(s.pos, 0, 2) + "  pole (" + nf(h.x, 0, 2) + ", " + nf(h.z, 0, 2) + ")");
  agent.say("AI", how + wallKo(s.wall) + "에 농구대를 세웠어요");
  return h;
}

// 에이전트 행동에 rel 이 있으면 그걸로, 없으면 wall/pos 그대로
WallSpot spotFor(JSONObject a, float half, String kind, String defWall) {
  String rel = a.getString("rel", "");
  for (String r : REL_NAMES) {
    if (r.equals(rel)) {
      WallSpot s = relativeSpot(rel, half, kind);
      println("[HandVR] " + kind + " placed " + rel + " of player (" + nf(player.x, 0, 2) + ", " + nf(player.z, 0, 2) + ", yaw "
              + int(degrees(player.yaw)) + ") -> " + s.wall + " wall at " + nf(s.pos, 0, 2));
      agent.say("AI", "내 " + relKo(rel) + " → " + wallKo(s.wall) + "에 놓았어요");
      return s;
    }
  }
  return new WallSpot(a.getString("wall", defWall), a.getFloat("pos", Float.NaN));
}
