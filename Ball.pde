// 공 굴리기 — 중력·바닥 튕김·벽 반사 물리 (교재 14장 떨어지는 파티클의 3D 버전)
//  - 에이전트가 옮길 때는 목표 지점으로 부드럽게 이동 (11.2 이징)
//  - 손으로 옮기면 표시해 두었다가 에이전트에게 알림
//  - 농구공은 솔기가 굴러가는 대로 돌아가고, 슛한 공이 빗나가면 어디로 빗나갔는지 알려 줌

class Ball {
  PVector pos, vel;
  float r;
  color c;
  String id, colorName;
  boolean held = false;
  PVector target = null;        // 에이전트가 지정한 목적지 (있으면 물리 대신 미끄러지듯 이동)
  PVector grabPos = null;       // 사람이 건드리기 직전 위치
  boolean userMoved = false;    // 사람이 손으로 옮겼고 아직 에이전트에 보고 안 함
  int restFrames = 0;
  float hop = 0;                // > 0 이면 이만큼 떠올라서 이동 (통의 벽을 넘어 들어가거나 나올 때)
  float hopDist = 0.6;          // 목적지에서 이 거리 안으로 들어오면 내려오기 시작
  int startAt = 0;
  String kind = "plain";        // "plain" 또는 "basketball"
  boolean pendingShot = false;  // shootAt 이 되면 가장 가까운 농구대로 슛
  int shootAt = 0;
  boolean shotActive = false;   // 슛해서 날아가는 중 (골 없이 바닥에 닿으면 연속 골 끊김)
  boolean feedbackDone = false; // 이번 슛의 결과(골/빗나감)를 이미 알려줬나
  String missHint = "";         // 빗나가면 보여줄 말 (슛하는 순간 계산)
  float lastY = 0;              // 지난 프레임 높이 (골 판정)
  // 회전 (농구공 솔기를 굴러가는 대로 돌리기 위해): 3x3 회전 행렬, 각속도
  float[] rot = { 1, 0, 0, 0, 1, 0, 0, 0, 1 };
  PVector omega = new PVector();
  PVector lastPos = null;
  int spinCount = 0;              // 이 시각(millis)이 되어야 출발 → 여러 공을 상자에 하나씩 넣기

  boolean gliding() { return target != null && millis() >= startAt; }

  Ball(String id, String colorName, float x, float y, float z, float r) {
    this.id = id;
    this.colorName = colorName;
    this.c = colorFor(colorName);
    pos = new PVector(x, y, z);
    vel = new PVector();
    this.r = r;
  }

  void update(float dt) {
    if (pendingShot && millis() >= shootAt) {
      pendingShot = false;
      Hoop h = nearestHoop(pos);
      if (h != null && !held) {
        target = null;
        vel = h.shotVelocity(pos, 0.015);
        shots++;
        shotActive = true;
        feedbackDone = false;
        missHint = predictMiss(this, h);
        float hv = max(sqrt(vel.x * vel.x + vel.z * vel.z), 1e-3);
        omega.set(-vel.z / hv * 12, 0, vel.x / hv * 12);    // 백스핀
      }
    }
    if (held) { restFrames = 0; return; }

    if (gliding()) {                         // 에이전트 이동: 살짝 떠서 목적지로 이징
      float far = dist(pos.x, pos.z, target.x, target.z);
      float lift = hop > 0 ? hop * min(far, hopDist) / hopDist : min(far, 0.6) * 0.5;
      boolean rising = hop > 0 && far > hopDist && pos.y < r + hop * 0.8;   // 벽을 넘을 땐 먼저 위로
      if (!rising) {
        pos.x += (target.x - pos.x) * 0.10;
        pos.z += (target.z - pos.z) * 0.10;
      }
      pos.y += ((r + lift) - pos.y) * 0.2;
      vel.set(0, 0, 0);
      if (far < 0.03) {
        pos.x = target.x; pos.z = target.z; target = null;
        if (hop > 0) vel.set(0, -0.5, 0);    // 통 안으로는 살며시 떨어뜨린다
        hop = 0;
      }
      return;
    }

    vel.y -= gravity * dt;
    pos.add(PVector.mult(vel, dt));

    if (pos.y < r) {                         // 바닥
      pos.y = r;
      if (shotActive) {                      // 슛이 빗나감
        if (!feedbackDone) { shotFeedback = missHint; shotFeedbackAt = millis(); }   // 골 없이 바닥에 떨어짐 = 빗나감
        shotActive = false; streak = 0;
      }
      vel.y *= kind.equals("basketball") ? -0.72 : -0.55;   // 농구공은 더 통통 튄다
      vel.x *= 0.96; vel.z *= 0.96;          // 구름 마찰
      if (abs(vel.y) < 0.3) vel.y = 0;
    }
    if (pos.x < -ROOM_W + r) { pos.x = -ROOM_W + r; vel.x *= -0.7; }
    if (pos.x >  ROOM_W - r) { pos.x =  ROOM_W - r; vel.x *= -0.7; }
    if (pos.z < r)           { pos.z = r;           vel.z *= -0.7; }
    if (pos.z >  ROOM_D - r) { pos.z =  ROOM_D - r; vel.z *= -0.7; }
    if (pos.y > ROOM_H - r)  { pos.y = ROOM_H - r;  vel.y *= -0.5; }
    if (!kind.equals("basketball")) vel.mult(0.999);      // 농구공은 공기 저항 없음 (슛 궤도가 정확하게)
    for (Box bx : boxes) bx.collide(this);
    for (Hoop h : hoops) h.collide(this);

    // 사람이 옮긴 공이 멈추면 에이전트에게 "어디서 어디로 옮겨졌다" 보고
    if (userMoved) {
      if (vel.mag() < 0.25) restFrames++; else restFrames = 0;
      if (restFrames > 30) {
        userMoved = false;
        restFrames = 0;
        if (grabPos != null && dist(grabPos.x, grabPos.z, pos.x, pos.z) > 0.35) agent.ballMoved(this, grabPos);
        grabPos = null;
      }
    }
  }

  // 굴러간 만큼 회전 (바닥에선 미끄러짐 없이 구르고, 공중에선 돌던 대로 계속 돈다)
  void spin(float dt) {
    if (lastPos == null) {
      lastPos = pos.copy();
      // 처음엔 무작위로 기울여 둔다 (솔기가 굴러가는 방향과 나란하면 세로줄만 보여서 어색함)
      rotateBy(0.6, 0.64, 0.48, random(TWO_PI));
      rotateBy(0, 1, 0, random(TWO_PI));
      return;
    }
    float dx = pos.x - lastPos.x, dz = pos.z - lastPos.z;
    lastPos.set(pos);
    if (held) omega.mult(0.9);
    else if (pos.y < r + 0.02) omega.set(dz / (r * dt), 0, -dx / (r * dt));
    float w = omega.mag();
    if (w * dt > 1e-4) rotateBy(omega.x / w, omega.y / w, omega.z / w, w * dt);
  }

  void rotateBy(float ax, float ay, float az, float ang) {   // 로드리게스 회전 공식: rot = M * rot
    float c = cos(ang), s = sin(ang), t = 1 - c;
    float[] m = { t*ax*ax + c,    t*ax*ay - s*az, t*ax*az + s*ay,
                  t*ax*ay + s*az, t*ay*ay + c,    t*ay*az - s*ax,
                  t*ax*az - s*ay, t*ay*az + s*ax, t*az*az + c };
    float[] n = new float[9];
    for (int i = 0; i < 3; i++)
      for (int j = 0; j < 3; j++)
        n[i * 3 + j] = m[i * 3] * rot[j] + m[i * 3 + 1] * rot[3 + j] + m[i * 3 + 2] * rot[6 + j];
    rot = n;
    if (++spinCount % 120 == 0) orthonormalize();
  }

  void orthonormalize() {                                     // 오차가 쌓여 찌그러지지 않게
    PVector c0 = new PVector(rot[0], rot[3], rot[6]).normalize();
    PVector c1 = new PVector(rot[1], rot[4], rot[7]);
    c1.sub(PVector.mult(c0, c0.dot(c1))).normalize();
    PVector c2 = c0.cross(c1);
    rot = new float[] { c0.x, c1.x, c2.x, c0.y, c1.y, c2.y, c0.z, c1.z, c2.z };
  }
}

color colorFor(String name) {
  if (name.equals("red"))    return color(234, 67, 53);
  if (name.equals("blue"))   return color(66, 133, 244);
  if (name.equals("green"))  return color(52, 168, 83);
  if (name.equals("yellow")) return color(251, 188, 4);
  if (name.equals("orange")) return color(255, 140, 40);
  if (name.equals("purple")) return color(160, 90, 220);
  if (name.equals("pink"))   return color(255, 130, 180);
  return color(235, 235, 240);
}

Ball findBall(String id) {
  if (id == null) return null;
  for (Ball b : balls) if (b.id.equals(id)) return b;
  return null;
}

// 공이 통(open 상자) 안, 벽 높이 아래에 있는가
boolean inBin(Ball b) {
  for (Box x : boxes) if (x.open && x.contains(b.pos.x, b.pos.z) && b.pos.y < x.top() + b.r) return true;
  return false;
}

// 공끼리 겹치면 밀어내고 속도 교환 (간단 탄성 충돌)
void resolveBallCollisions() {
  for (int i = 0; i < balls.size(); i++) {
    for (int j = i + 1; j < balls.size(); j++) {
      Ball a = balls.get(i), b = balls.get(j);
      PVector d = PVector.sub(b.pos, a.pos);
      float dist = d.mag(), minD = a.r + b.r;
      if (dist < minD && dist > 1e-4) {
        d.div(dist);
        float overlap = minD - dist;
        boolean aFixed = a.held || a.gliding(), bFixed = b.held || b.gliding();
        if (!aFixed) a.pos.sub(PVector.mult(d, overlap * (bFixed ? 1 : 0.5)));
        if (!bFixed) b.pos.add(PVector.mult(d, overlap * (aFixed ? 1 : 0.5)));
        float va = a.vel.dot(d), vb = b.vel.dot(d);
        if (va - vb > 0) {
          float impulse = (va - vb) * (inBin(a) || inBin(b) ? 0.55 : 0.8);   // 통 안에서는 덜 튕긴다
          if (!aFixed) a.vel.sub(PVector.mult(d, impulse));
          if (!bFixed) b.vel.add(PVector.mult(d, impulse));
        }
      }
    }
  }
}
