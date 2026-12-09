// 팔 인식 (hand_server.py 의 Pose 결과): 어깨·팔꿈치·손목으로 "실제 농구 슛 동작"을 읽는다.
//   1) 셋     : 공을 손바닥에 받친 채 팔꿈치를 굽히고(115도 미만), 손을 어깨 높이 근처 이상으로, 팔꿈치는 손 아래
//   2) 릴리즈 : 셋에서 팔꿈치를 빠르게 펴며 손목이 올라가다가, 팔이 거의 펴지는 순간(150도 이상) 공이 손을 떠남
//   3) 스냅   : 손을 떠난 직후 손목을 꺾으면(손가락이 아래로) 백스핀 → 림에 맞아도 부드럽게 튐 (Hand.pde)
// 세기 = 팔을 펴는 동안 손목이 올라간 최고 속도. 어깨 너비 단위라서 웹캠과의 거리와 상관없다.
// 팔이 안 보이면(Q 패킷) Hand.pde 의 "손 밀기" 방식으로 돌아간다.

final float SET_ANGLE = 115;      // 이보다 팔꿈치가 굽어 있어야 "셋"
final float RELEASE_ANGLE = 150;  // 이보다 펴지면 공을 놓음
final float START_ANG_VEL = 180;  // 팔꿈치가 이 속도(도/초) 이상으로 펴지기 시작하면 슛 동작
final float START_UP_VEL = 1.2;   // 그때 손목이 이 속도(어깨너비/초) 이상으로 올라가야 함
final float MIN_ARM_RISE = 0.35;  // 슛 동작 동안 손목이 어깨너비의 이만큼 이상 올라가야 슛으로 침

class Arm {
  volatile float[] raw = null;     // aspect, vis, sx, sy, ex, ey, wx, wy, ox, oy, t
  volatile int lastAt = -100000;
  int seen = -1;                   // 마지막으로 처리한 패킷의 시각(t)
  boolean ok = false;              // 어깨·팔꿈치·손목이 다 보임
  float angle = 90, up = 0, side = 0;           // 팔꿈치 각도(도), 손목 높이·옆 위치(어깨 기준, 어깨너비 단위)
  float angVel = 0, upVel = 0, sideVel = 0;
  PVector S = new PVector(), E = new PVector(), W = new PVector();   // 그리기용 (화면 비율 보정 좌표)
  float sw = 0.2;                  // 어깨 너비
  // 슛 단계
  boolean set = false, extending = false;
  int setFrames = 0, lostSet = 0, extendStart = 0;
  float peakUp = 0, peakSide = 0, startUp = 0;
  boolean shotReady = false;       // 팔이 다 펴짐 → Hand 가 공을 놓는다
  float shotPower = 0, shotSide = 0;

  void update() {
    float[] r = raw;
    ok = r != null && millis() - lastAt < 400 && r[1] > 0.5;
    if (!ok) { set = false; extending = false; setFrames = 0; return; }
    int t = int(r[10]);
    if (t == seen) return;                       // 카메라 프레임이 새로 왔을 때만 (초당 20~30번)
    boolean first = seen < 0 || t - seen > 400;
    float dt = first ? 0.033 : constrain((t - seen) / 1000.0, 0.01, 0.2);
    seen = t;
    float a = r[0];
    S.set(r[2] * a, r[3]); E.set(r[4] * a, r[5]); W.set(r[6] * a, r[7]);
    sw = max(dist(S.x, S.y, r[8] * a, r[9]), 0.04);
    float ang = degrees(PVector.angleBetween(PVector.sub(S, E), PVector.sub(W, E)));
    float u = (S.y - W.y) / sw, sd = (W.x - S.x) / sw;
    if (first) {
      angle = ang; up = u; side = sd; angVel = upVel = sideVel = 0;
    } else {                                     // 살짝 부드럽게 + 속도
      float na = lerp(angle, ang, 0.6), nu = lerp(up, u, 0.6), ns = lerp(side, sd, 0.6);
      angVel = (na - angle) / dt; upVel = (nu - up) / dt; sideVel = (ns - side) / dt;
      angle = na; up = nu; side = ns;
    }
    step();
  }

  void step() {
    boolean setPose = angle < SET_ANGLE && up > -0.3 && E.y > W.y;   // 굽힘 + 손이 어깨 근처 이상 + 팔꿈치가 손 아래
    if (!extending) {
      if (setPose && abs(upVel) < 3) { if (++setFrames >= 3) set = true; lostSet = 0; }
      else { setFrames = 0; if (set && ++lostSet > 8) set = false; }   // 잠깐 흐트러져도 0.3초쯤은 유지
      if (set && angVel > START_ANG_VEL && upVel > START_UP_VEL) {
        extending = true; extendStart = millis();
        peakUp = upVel; peakSide = sideVel; startUp = up;
      }
    } else {
      if (upVel > peakUp) { peakUp = upVel; peakSide = sideVel; }
      boolean straight = angle > RELEASE_ANGLE || (angle > RELEASE_ANGLE - 15 && angVel < 60);
      if (straight && up - startUp > MIN_ARM_RISE) {
        shotReady = true; shotPower = peakUp; shotSide = peakSide;
        extending = false; set = false; setFrames = 0;
      } else if (millis() - extendStart > 700 || upVel < -1) {
        extending = false;                       // 펴다 말았음 → 슛 아님
      }
    }
  }

  String phase() {
    if (!ok) return "팔 안 보임";
    if (extending) return "슛!";
    if (set) return "셋 OK";
    return "준비";
  }
}

// 오른쪽 위 작은 창: 웹캠에 보이는 팔 (어깨-팔꿈치-손목)과 지금 단계
void drawArmWidget() {
  boolean any = false;
  for (Ball b : balls) if (b.kind.equals("basketball")) any = true;
  if (!any || !hand.tracked) return;
  float bx = width - 188, by = 40, bw = 174, bh = 170;
  noStroke(); fill(10, 12, 18, 170); rect(bx, by, bw, bh, 8);
  textAlign(LEFT, TOP); textSize(13);
  if (!arm.ok) {
    fill(255, 150, 130);
    text("팔이 안 보여요", bx + 10, by + 10);
    fill(200);
    text("어깨·팔꿈치·손이\n웹캠에 다 보이게\n뒤로 앉아 주세요\n(지금은 밀기 방식)", bx + 10, by + 32);
    return;
  }
  // 어깨를 왼쪽 위에 두고 그 기준으로 팔꿈치·손목
  float k = 48 / arm.sw, cx = bx + bw / 2, cy = by + bh * 0.8;
  PVector s = new PVector(cx, cy), e = new PVector(cx + (arm.E.x - arm.S.x) * k, cy + (arm.E.y - arm.S.y) * k);
  PVector w = new PVector(cx + (arm.W.x - arm.S.x) * k, cy + (arm.W.y - arm.S.y) * k);
  int c = arm.extending ? color(255, 200, 80) : arm.set ? color(120, 230, 140) : color(150, 200, 255);
  stroke(c); strokeWeight(7); strokeCap(ROUND);
  line(s.x, s.y, e.x, e.y); line(e.x, e.y, w.x, w.y);
  noStroke(); fill(c);
  ellipse(s.x, s.y, 12, 12); ellipse(e.x, e.y, 12, 12); ellipse(w.x, w.y, 12, 12);
  fill(230);
  text(arm.phase() + "   팔꿈치 " + round(arm.angle) + "°", bx + 10, by + 8);
}
