// 진짜 손을 화면 속 손으로 옮기기 — 웹캠 손 인식(MediaPipe) 결과를 UDP 로 받아서 이용
//  - 손 트래커(UDP 8770)가 보낸 손 위치·관절 21개를 1인칭 시야 안의 3D 위치로 바꾼다 (트래커가 없으면 마우스가 손)
//  - 손 모양 판단: 엄지+검지 붙임 = 집기, 주먹 = 망치 들기, 편 손 = 농구공 받치기
//  - 공 던지기·밀기 슛·손목 스냅은 손의 속도(이전 위치와의 차이)로 정한다
//  교재: 11.2 이징·dist·pmouse(속도), 11.4 mousePressed, 11.6 이벤트

import java.net.*;

class Hand implements Runnable {
  // 트래커 원시 값 (0..1), 다른 스레드에서 씀
  volatile float rawX = 0.5, rawY = 0.6, rawSize = 0.15;
  volatile boolean rawPinch = false;
  volatile int lastPacket = -100000;
  volatile float[] rawJoints = null;       // 21개 관절 (x,y 쌍), 0..1
  float[] joints = new float[42];          // 이징된 관절
  boolean jointsReady = false;
  float depthNow = 0.8;

  float mouseDepthM = 0.8;          // 마우스 모드 깊이
  float sizeSmooth = 0.15;
  PVector pos = new PVector();      // 월드 좌표
  PVector prev = new PVector();
  PVector vel = new PVector();      // 손 자체가 움직인 속도 (월드 방향). 시선을 돌리거나 걸어서 생긴 움직임은 빠짐
  PVector cam = new PVector(0, 0, 0.8);    // 손 위치 (카메라 기준: 오른쪽, 위, 앞)
  PVector camVel = new PVector();          // 손 속도 (카메라 기준) — 슛 판정은 이걸로
  boolean wasVisible = false;
  float screenR;                    // 화면상 반지름 (렌더용)
  boolean pinch = false, wasPinch = false;
  boolean fist = false, wasFist = false;   // 주먹 (망치 잡기용). 아래 updateFist() 참고
  int folded = 0, fistFrames = 0, openFrames = 0;
  Ball holding = null;
  // 최근 속도 기록 (던질 때 "놓는 순간"이 아니라 직전 최고 속도를 씀)
  PVector[] velHistory = new PVector[10];
  int velIndex = 0;
  final float THROW_POWER = 1.4;
  final float HAND_R = 0.11;
  boolean tracked = false;
  boolean visible = false;         // 화면에 손을 그릴지 (추적 중이거나 마우스 모드일 때만)

  // ---- 농구 제스처: 손바닥으로 농구공을 받치고, 위로 쭉 밀면 슛 (웹캠 손 추적일 때만)
  // 골대 쪽으로 자동 보정은 없다: 방향 = 화면 가운데 십자선 쪽, 세기 = 손을 올린 속도
  final float SHOOT_UP = 0.3;      // 이 속도(m/s) 이상으로 손을 올리면 슛 동작 시작
  final float MIN_RISE = 0.08;     // 손이 이만큼(m) 이상 올라가야 슛으로 친다 (손 떨림으로 슛 안 나가게)
  final float HOLD_MIN = 0.25;     // 공을 받친 뒤 이 시간(초)이 지나야 슛 가능
  final float SHOT_GAIN = 6.75;    // 세기 배율: 공 속도 = SHOT_GAIN × (손 올린 속도)^0.3. 크면 같은 동작에 더 멀리
                                   // (^0.3: 손 속도가 2배여도 공은 23% 더 빠름 → 웹캠 떨림에 덜 민감, 그래도 세기 조절은 됨)
  final float SHOT_ARC = 0.87;     // 슛 각도 (라디안, 0.87 = 50도)
  final float RELEASE_Y = 2.0;     // 공이 손을 떠나는 높이 (m)
  float fingerRatio = 2;           // 손목→가운데손가락 끝 / 손목→뿌리 (펴면 ~2, 앞·아래로 꺾으면 작아짐)
  float ratioPeak = 2; int ratioPeakAt = 0, snapSeenAt = -100000;
  boolean wasDown = false;
  float flickSpeed = 0;            // 손가락 비율이 줄어든 속도 (/초) = 스냅 빠르기
  float handUpRecent = 0;          // 최근 손이 위로 올라간 최고 속도 (m/s)
  float lastSnapPower = 0;
  int lostAt = -1;                 // 손이 안 보이기 시작한 시각 (-1 = 보임)
  final float ARM_GAIN = 4.9;      // 팔 슛 세기 배율: 공 속도 = ARM_GAIN × (팔 펴는 속도, 어깨너비/초)^0.3
  Ball snapBall = null;            // 방금 쏜 공: 0.35초 안에 손목을 꺾으면 백스핀
  int snapUntil = 0, snapAt = -100000;
  boolean open = false;            // 손가락을 편 상태 (네 손가락 중 3개 이상)
  int fingersOut = 0;
  boolean palmMode = false;        // holding 을 집지 않고 손바닥으로 받치고 있음
  PVector palm = new PVector();    // 손바닥 가운데 (월드 좌표)
  Ball calling = null;             // 손바닥을 내밀어 부르는 중인 농구공
  float callTime = 0;
  boolean armed = false;           // 위로 미는 중
  float upPeak = 0, closedTime = 0, armY = 0, sidePeak = 0, holdTime = 0;
  int cooldownUntil = 0;
  float lastPush = 0; int lastPushAt = -100000;

  void start() {
    Thread t = new Thread(this, "handvr-udp");
    t.setDaemon(true);
    t.start();
  }

  volatile int packets = 0;
  volatile String lastRaw = "";

  public void run() {
    try (DatagramSocket sock = new DatagramSocket(8770, InetAddress.getByName("127.0.0.1"))) {
      println("[HandVR] UDP listening on 127.0.0.1:8770");
      byte[] buf = new byte[2048];   // 관절 21개 포함 패킷은 약 300바이트
      while (true) {
        DatagramPacket p = new DatagramPacket(buf, buf.length);
        sock.receive(p);
        String s = new String(p.getData(), 0, p.getLength()).trim();
        packets++;
        lastRaw = s;
        if (packets == 1) println("[HandVR] first packet: " + s);
        if (s.startsWith("H,")) {
          String[] v = s.split(",");
          if (v.length >= 5) {
            rawX = Float.parseFloat(v[1]);
            rawY = Float.parseFloat(v[2]);
            rawSize = Float.parseFloat(v[3]);
            rawPinch = v[4].equals("1");
            if (v.length >= 5 + 42) {                       // 21개 관절
              float[] lm = new float[42];
              for (int i = 0; i < 42; i++) lm[i] = Float.parseFloat(v[5 + i]);
              rawJoints = lm;
            }
            lastPacket = millis();
          }
        } else if (s.equals("N")) {
          lastPacket = -100000;     // 손 없음 → 마우스 모드로
        } else if (s.startsWith("P,")) {           // 팔 (어깨·팔꿈치·손목) — Arm.pde
          String[] v = s.split(",");
          if (v.length >= 12) {
            float[] a = new float[14];                 // 2D 11개 + 3D 3개 (예전 트래커면 -1, 0, 0)
            a[11] = -1;
            for (int i = 0; i < 14 && 1 + i < v.length; i++) a[i] = Float.parseFloat(v[1 + i]);
            arm.raw = a;
            arm.lastAt = millis();
          }
        } else if (s.equals("Q")) {
          arm.lastAt = -100000;     // 몸이 안 보임
        }
      }
    } catch (Exception e) {
      println("[HandVR] UDP listener stopped: " + e);
      lastRaw = "SOCKET ERROR: " + e.getMessage();
    }
  }

  void mouseDepth(float count) { mouseDepthM = constrain(mouseDepthM - count * 0.08, 0.35, 1.6); }

  void update(float dt) {
    tracked = millis() - lastPacket < 500;
    visible = tracked || mouseHand;
    if (!visible) {                 // 손이 카메라에 없고 마우스 모드도 꺼짐 → 손 없음
      pinch = false;
      jointsReady = false;
      vel.set(0, 0, 0); camVel.set(0, 0, 0);
      wasVisible = false;
      return;
    }
    float nx, ny, depth;
    if (tracked) {
      nx = rawX; ny = rawY;
      // 웹캠은 모니터 쪽에 있으므로: 팔을 앞으로 뻗음 = 손이 카메라에 가까워져 크게 보임
      // → 손이 클수록 가상 공간 안쪽(멀리)으로 들어간다
      sizeSmooth += (rawSize - sizeSmooth) * 0.3;   // 손 크기 노이즈 완화 (앞뒤 떨림 줄임)
      depth = map(constrain(sizeSmooth, 0.07, 0.28), 0.07, 0.28, 0.45, 1.7);
      pinch = rawPinch;
    } else {
      nx = mouseX / (float) width; ny = mouseY / (float) height;
      depth = mouseDepthM;
      pinch = mousePressed && mouseButton == LEFT;    // 마우스 손: 왼쪽 클릭 = pinch, 오른쪽 클릭 = 주먹
      fist = mousePressed && mouseButton == RIGHT;
    }
    // 시야 안 좌표 (화면 가로/세로 폭이 depth에 비례하므로 depth를 곱한다)
    float r = (nx - 0.5) * depth * 1.2;
    float u = (0.5 - ny) * depth * 0.68 - 0.05;
    depthNow = depth;
    // 관절 이징 (뼈대 손 떨림 완화)
    float[] rj = rawJoints;
    if (tracked && rj != null) {
      if (!jointsReady) { System.arraycopy(rj, 0, joints, 0, 42); jointsReady = true; }
      for (int i = 0; i < 42; i++) joints[i] += (rj[i] - joints[i]) * 0.45;
    } else {
      jointsReady = false;
    }
    if (tracked && rj != null) updateFist(rj);
    if (fist) pinch = false;                // 주먹은 pinch 로 치지 않음 (공은 그대로 엄지+검지로 집기)

    // 이징은 카메라 기준 좌표에서 한다 → 시선을 돌려도 손은 화면에 붙어 있고, 속도에는 "진짜 손이 움직인 것"만 남는다
    if (!wasVisible) cam.set(r, u, depth);
    wasVisible = true;
    PVector prevCam = cam.copy();
    float easing = tracked ? 0.35 : 0.5;    // 11.2 이징
    cam.x += (r - cam.x) * easing;
    cam.y += (u - cam.y) * easing;
    cam.z += (depth - cam.z) * easing;
    prev.set(pos);
    pos = player.toWorld(cam.x, cam.y, cam.z);
    pos.y = max(pos.y, 0.05);
    camVel = PVector.sub(cam, prevCam).div(max(dt, 1e-3));  // pmouse 개념: 이전 위치와의 차 = 속도
    handUpRecent = max(handUpRecent * 0.85, camVel.y);
    PVector o = player.toWorld(0, 0, 0);
    vel = PVector.mult(player.toWorld(1, 0, 0).sub(o), camVel.x);
    vel.add(PVector.mult(player.toWorld(0, 1, 0).sub(o), camVel.y));
    vel.add(PVector.mult(player.toWorld(0, 0, 1).sub(o), camVel.z));
    velHistory[velIndex] = vel.copy();
    velIndex = (velIndex + 1) % velHistory.length;
  }

  // 주먹 판단: 검지~새끼 네 손가락 끝이 가운데 마디(PIP)보다 손목에 더 가까우면 "접힌 손가락".
  // 3개 이상 접히면 주먹. 쥘 때는 3프레임 연속, 펼 때는 손이 펴진 상태(접힌 손가락 1개 이하)가
  // 18프레임(약 0.3초) 이어져야 바뀐다 → 빠르게 휘두르다 인식이 잠깐 흔들려도 망치를 놓치지 않음.
  // 관절 좌표는 640×480 화면 기준 0..1 이라 x 에 4/3 을 곱해 가로세로 비율을 맞춘다.
  void updateFist(float[] lm) {
    folded = 0;
    float wx = lm[0] * 4 / 3.0, wy = lm[1];
    int[][] fingers = { {6, 8}, {10, 12}, {14, 16}, {18, 20} };   // {가운데 마디, 손가락 끝}
    for (int[] f : fingers) {
      float dPip = dist(wx, wy, lm[f[0] * 2] * 4 / 3.0, lm[f[0] * 2 + 1]);
      float dTip = dist(wx, wy, lm[f[1] * 2] * 4 / 3.0, lm[f[1] * 2 + 1]);
      if (dTip < dPip * 1.05) folded++;
    }
    if (folded >= 3)      { fistFrames++; openFrames = 0; }
    else if (folded <= 1) { openFrames++; fistFrames = 0; }
    if (!fist && fistFrames >= 3)  fist = true;
    if (fist && openFrames >= 18)  fist = false;
  }

  // 최근 N프레임 중 가장 빨랐던 속도 (던지기용). 앞뒤(z) 성분은 노이즈가 커서 살짝 눌러줌
  PVector throwVelocity() {
    PVector best = vel.copy();
    for (PVector v : velHistory) if (v != null && v.mag() > best.mag()) best = v;
    return best;
  }

  void interact(ArrayList<Ball> list, float dt) {
    if (!visible) { if (lostAt < 0) lostAt = millis(); } else lostAt = -1;
    // 실제 슛 자세에선 셋으로 올리는 동안 손목이 뒤로 꺾여 손가락이 안 보이기 쉽다:
    // 팔이 보이고 손목이 어깨 근처 이상이면 1.5초까지는 공을 계속 받치고 있는 것으로 본다
    boolean armHolds = arm.ok && (arm.set || arm.extending || arm.shotReady || (arm.up > -0.6 && millis() - lostAt < 1500));
    if (!visible && palmMode && holding != null && armHolds) {
      // 팔을 머리 위로 뻗으면 손이 웹캠 밖으로 나갈 수 있다: 팔이 보이면 슛 동작을 계속 따라간다
      if (arm.shotReady) { arm.shotReady = false; shootFromArm(holding); }
      wasPinch = false;
      return;
    }
    if (!visible) {                 // 손이 사라지면 들고 있던 공은 그 자리에 떨어뜨림
      if (holding != null) { holding.held = false; holding.userMoved = true; holding.vel.set(0, 0, 0); holding = null; }
      palmMode = false; armed = false; calling = null; callTime = 0;
      wasPinch = false;
      return;
    }
    updateGesture();
    checkSnap();
    if (!palmMode) arm.shotReady = false;                         // 공을 받치고 있지 않을 때의 팔 동작은 무시
    if (palmMode) { palmHold(dt); wasPinch = pinch; return; }
    if (holding == null && open && millis() > cooldownUntil) tryCall(list, dt);
    else { calling = null; callTime = 0; }
    if (palmMode) { wasPinch = pinch; return; }                  // 방금 손바닥에 올라옴: 집기 처리는 건너뜀
    // 집기: pinch 되는 "순간"(이벤트)에 화면상 손과 겹치는 공 중 깊이가 비슷한 것
    // (웹캠 하나라 깊이가 부정확 → 화면 겹침 기준으로 넉넉하게, 깊이는 느슨하게)
    if (pinch && !wasPinch && holding == null) {
      Ball best = null; float bestScore = 1e9;
      PVector hc = player.toCamera(pos.x, pos.y, pos.z);
      PVector hs = project(hc);
      if (hs != null) {
        for (Ball b : list) {
          PVector bc = player.toCamera(b.pos.x, b.pos.y, b.pos.z);
          PVector bs = project(bc);
          if (bs == null) continue;
          float screenDist = dist(hs.x, hs.y, bs.x, bs.y);           // 11.2 dist()
          float reach = HAND_R * hs.z + b.r * bs.z + 30;             // 화면상 반지름 합 + 여유
          float depthGap = abs(hc.z - bc.z);
          if (screenDist < reach && depthGap < 1.0) {
            float score = screenDist + depthGap * 60;
            if (score < bestScore) { best = b; bestScore = score; }
          }
        }
      }
      if (best != null) {
        holding = best; best.held = true; best.vel.set(0, 0, 0);
        best.target = null;                                  // 에이전트가 옮기던 중이면 사람이 우선
        if (!best.userMoved) best.grabPos = best.pos.copy();   // 어디서 집었는지 기억
      }
    }
    // 놓기: 손 속도 그대로 던져짐
    if (!pinch && holding != null) {
      holding.held = false;
      holding.userMoved = true;                               // 멈추면 에이전트에 보고됨
      PVector t = throwVelocity();
      // 카메라 기준 축
      PVector o = player.toWorld(0, 0, 0);
      PVector fwd = player.toWorld(0, 0, 1); fwd.sub(o); fwd.normalize();
      PVector rgt = player.toWorld(1, 0, 0); rgt.sub(o); rgt.normalize();
      PVector up  = player.toWorld(0, 1, 0); up.sub(o);  up.normalize();
      float speed = t.mag();
      float vr = t.dot(rgt), vu = t.dot(up), vf = t.dot(fwd);
      if (holding.kind.equals("basketball") && vu > SHOOT_UP) {     // 농구공을 집었다가 위로 던짐 → 손바닥 슛과 같은 방식
        shootFromHand(holding, vu, vr);
      } else {
        // 웹캠은 앞뒤 추정이 약하다 → 앞 성분이 전체 속도의 60% 미만이면 60%로 끌어올림, 뒤로는 절대 안 감
        vf = max(vf, speed * 0.6);
        PVector throwV = PVector.mult(rgt, vr);
        throwV.add(PVector.mult(up, vu));
        throwV.add(PVector.mult(fwd, vf));
        throwV.mult(THROW_POWER);
        println(String.format("[HandVR] throw  right=%.2f up=%.2f fwd=%.2f  (speed %.2f)", vr, vu, vf, speed));
        holding.vel = throwV;
        holding = null;
      }
    }
    // 들고 있는 동안: 손 쪽으로 이징 (끌기 — 무거운 느낌)
    if (holding != null) {
      holding.pos.x += (pos.x - holding.pos.x) * 0.6;
      holding.pos.y += (pos.y - holding.pos.y) * 0.6;
      holding.pos.z += (pos.z - holding.pos.z) * 0.6;
      holding.vel.set(vel);
    }
    // 밀기: 손을 빠르게 휘둘러 공에 닿을 때만 (천천히 다가가면 안 밀려서 집기 쉬움)
    if (holding == null && vel.mag() > 1.2) {
      for (Ball b : list) {
        PVector d = PVector.sub(b.pos, pos);
        float dist = d.mag(), minD = b.r + HAND_R;
        if (dist < minD && dist > 1e-4) {
          d.div(dist);
          float push = vel.dot(d);
          if (push > 0 && b.target == null && !b.shotActive && millis() > cooldownUntil) {   // 방금 쏜 공은 건드리지 않음
            if (!b.userMoved) { b.grabPos = b.pos.copy(); b.userMoved = true; }
            b.pos.add(PVector.mult(d, minD - dist));
            b.vel.add(PVector.mult(d, push * 0.8));
          }
        }
      }
    }
    wasPinch = pinch;
  }

  // 손 모양 읽기: 손가락 끝이 가운데 마디보다 손목에서 충분히 멀면 "편 손가락"
  void updateGesture() {
    if (!(tracked && jointsReady)) { open = false; fingersOut = 0; return; }
    float[] j = joints;
    int[][] fingers = { {6, 8}, {10, 12}, {14, 16}, {18, 20} };    // {가운데 마디, 끝} 검지~새끼
    int n = 0;
    for (int[] k : fingers) {
      float tip = dist(j[0], j[1], j[k[1] * 2], j[k[1] * 2 + 1]);
      float mid = dist(j[0], j[1], j[k[0] * 2], j[k[0] * 2 + 1]);
      if (tip > mid * 1.2) n++;
    }
    fingersOut = n;
    if (n >= 3 && !pinch) open = true;
    else if (n <= 1 || pinch) open = false;
    // 손바닥 가운데 = 손목과 네 손가락 뿌리의 평균. 손 그림과 같은 방식으로 월드 좌표에 놓는다
    float cx0 = (j[8] + j[16]) / 2, cy0 = (j[9] + j[17]) / 2;
    float px = (j[0] + j[10] + j[18] + j[26] + j[34]) / 5, py = (j[1] + j[11] + j[19] + j[27] + j[35]) / 5;
    PVector o = player.toWorld(0, 0, 0);
    PVector rgt = player.toWorld(1, 0, 0).sub(o), up = player.toWorld(0, 1, 0).sub(o);
    palm = PVector.add(pos, PVector.mult(rgt, (px - cx0) * depthNow * 1.2));
    palm.add(PVector.mult(up, -(py - cy0) * depthNow * 0.68));
  }

  // 편 손바닥을 농구공에 대면 바로 받치고, 조금 떨어져 있으면 0.6초 내밀고 있으면 공이 손으로 날아온다
  void tryCall(ArrayList<Ball> list, float dt) {
    PVector ps = project(player.toCamera(palm.x, palm.y, palm.z));
    if (ps == null) return;
    Ball best = null; float bd = 1e9;
    for (Ball b : list) {
      if (!b.kind.equals("basketball") || b.held || b.shotActive || b.pendingShot || b.vel.mag() > 1.5) continue;
      PVector bs = project(player.toCamera(b.pos.x, b.pos.y, b.pos.z));
      if (bs == null) continue;
      float d = dist(ps.x, ps.y, bs.x, bs.y);
      if (d < bd) { bd = d; best = b; }
    }
    if (best == null) { calling = null; callTime = 0; return; }
    if (bd < (best.r + 0.05) * ps.z + 40) { takeOnPalm(best); return; }   // 손바닥이 공에 닿음
    if (bd < 170) {
      if (best != calling) { calling = best; callTime = 0; }
      callTime += dt;
      if (callTime > 0.6) takeOnPalm(best);
    } else { calling = null; callTime = 0; }
  }

  void takeOnPalm(Ball b) {
    holding = b; palmMode = true;
    b.held = true; b.target = null; b.vel.set(0, 0, 0);
    armed = false; upPeak = 0; closedTime = 0; holdTime = 0; calling = null; callTime = 0;
  }

  // 받치고 있는 동안: 공은 손바닥 앞에 붙어 다니고, 손을 위로 빠르게 밀면 정점에서 슛
  void palmHold(float dt) {
    Ball b = holding;
    if (b == null || !balls.contains(b)) { palmMode = false; holding = null; return; }
    PVector o = player.toWorld(0, 0, 0);
    PVector fwd = player.toWorld(0, 0, 1).sub(o), up = player.toWorld(0, 1, 0).sub(o);
    PVector rest = PVector.add(palm, PVector.mult(fwd, b.r + 0.03));
    rest.add(PVector.mult(up, b.r * 0.4));
    b.pos.x += (rest.x - b.pos.x) * 0.45;
    b.pos.y += (rest.y - b.pos.y) * 0.45;
    b.pos.z += (rest.z - b.pos.z) * 0.45;
    b.vel.set(vel);
    holdTime += dt;
    if (arm.ok) {                                                  // 팔이 보이면: 실제 슛 동작(셋 → 팔 펴기)으로만 슛
      armed = false;
      if (arm.shotReady && holdTime > HOLD_MIN) { arm.shotReady = false; shootFromArm(b); return; }
      if (holdTime > HOLD_MIN && snapNow() && arm.releaseNow(snapPower())) { shootFromArm(b); return; }   // 스냅 = 릴리즈
      arm.shotReady = false;
      closedTime = (open || arm.set || arm.extending) ? 0 : closedTime + dt;   // 셋 자세에선 손가락이 안 보여도 괜찮음
      if (closedTime > 0.6) { b.held = false; holding = null; palmMode = false; cooldownUntil = millis() + 600; }
      return;
    }
    float vu = camVel.y;                                           // 진짜 손이 (화면에서) 위로 올라가는 속도
    float vr = camVel.x;                                           // 옆으로 움직이는 속도
    if (!armed && vu > SHOOT_UP && holdTime > HOLD_MIN) { armed = true; upPeak = vu; sidePeak = vr; armY = cam.y; }
    if (armed) {
      if (vu > upPeak) { upPeak = vu; sidePeak = vr; }
      if (vu < upPeak * 0.6 || !open) {                            // 정점을 지났거나 손목을 꺾음
        if (cam.y - armY >= MIN_RISE) { shootFromHand(b, upPeak, sidePeak); return; }
        armed = false;                                             // 조금 움찔한 것뿐: 슛 아님
      }
    }
    closedTime = open ? 0 : closedTime + dt;
    if (closedTime > 0.3) {                                        // 주먹을 쥐면 그냥 내려놓기
      b.held = false; holding = null; palmMode = false;
      cooldownUntil = millis() + 600;
    }
  }

  // 손동작 그대로 슛 (골대 자동 조준 없음)
  //   방향: 화면 가운데 십자선이 가리키는 쪽 + 밀면서 옆으로 움직인 만큼 휨
  //   세기: 손을 위로 올린 속도 (약하면 짧고, 세면 길다)
  void shootFromHand(Ball b, float push, float side) {
    lastPush = push; lastPushAt = millis();
    launch(b, SHOT_GAIN * pow(push, 0.3), side / max(push, 0.1), 12);
    println(String.format("[HandVR] hand shot  push=%.2f m/s  side=%.2f", push, side));
  }

  // 팔 슛: 세기 = 팔을 펴며 손목이 올라간 최고 속도, 옆 = 그때 손목이 옆으로 움직인 정도. 백스핀은 스냅해야 생김
  void shootFromArm(Ball b) {
    float p = arm.shotPower;
    lastPush = p; lastPushAt = millis();
    launch(b, ARM_GAIN * pow(p, 0.3), arm.shotSide / max(p, 0.5), 3);
    snapBall = b; snapUntil = millis() + 350;
    println(String.format("[HandVR] arm shot  extend=%.2f sw/s  side=%.2f", p, arm.shotSide));
  }

  // 공을 손에서 떠나보내기. sideRatio = 위로 대비 옆으로 움직인 비율, spin = 백스핀 세기
  void launch(Ball b, float speed, float sideRatio, float spin) {
    b.held = false; holding = null; palmMode = false; armed = false;
    cooldownUntil = millis() + 800;
    b.pos.y = RELEASE_Y;                                           // 놓는 높이는 시선과 상관없이 일정 (팔을 머리 위로 뻗은 높이)
    Hoop h = nearestHoop(b.pos);
    float D = h != null ? dist(player.x, player.z, h.x, h.rimZ()) : 6;   // 십자선 방향으로 이 거리의 점을 겨눔
    PVector fwd = new PVector(player.x + sin(player.yaw) * D - b.pos.x, 0, player.z + cos(player.yaw) * D - b.pos.z);
    if (fwd.mag() < 0.3) fwd.set(sin(player.yaw), 0, cos(player.yaw));
    fwd.normalize();
    PVector rgt = new PVector(fwd.z, 0, -fwd.x);
    float s = sideRatio;                                           // 위로 올린 것에 비해 옆으로 얼마나 휘둘렀나
    s = abs(s) < 0.25 ? 0 : s - 0.25 * Math.signum(s);              // 조금 흔들린 건 무시
    float aim = constrain(atan(s) * 0.35, -0.4, 0.4);
    PVector dir = PVector.add(PVector.mult(fwd, cos(aim)), PVector.mult(rgt, sin(aim)));
    b.vel = PVector.mult(dir, speed * cos(SHOT_ARC));
    b.vel.y = speed * sin(SHOT_ARC);
    b.omega.set(-dir.z * spin, 0, dir.x * spin);                   // 백스핀
    if (h != null) {
      shots++;
      b.shotActive = true;
      b.feedbackDone = false;
      b.missHint = predictMiss(b, h);
      player.lookAtHoop(h);                                        // 공이 어디로 가는지 보이게 고개를 든다
    }
  }

  // 스냅: 공이 손을 떠난 직후 손목을 꺾어 손가락이 아래(앞)로 가면 백스핀을 크게 → 림에 맞아도 부드럽게
  // 손목 스냅: 가운데손가락 끝이 뿌리보다 아래로 가거나, 앞으로 꺾여 짧아 보임
  boolean fingersDown() {
    if (!jointsReady) return false;
    float[] j = joints;
    float tip = dist(j[0], j[1], j[24], j[25]), mcp = max(dist(j[0], j[1], j[18], j[19]), 1e-4);   // 손목 → 가운데손가락 끝 / 뿌리
    fingerRatio = tip / mcp;
    return j[25] > j[19] || fingerRatio < 1.45;
  }

  // 스냅 "순간": 꺾인 상태로 바뀌었거나, 0.35초 안에 손가락 비율이 확 줄어듦 (손바닥이 카메라를 보고 앞으로 꺾는 경우)
  // 스냅 슛 세기: 손가락을 꺾은 빠르기 + 손을 위로 올린 속도 (팔 슛과 같은 단위)
  float snapPower() {
    lastSnapPower = max(SNAP_MIN_POWER, SNAP_FLICK_GAIN * flickSpeed + HAND_UP_GAIN * max(handUpRecent, 0));
    return lastSnapPower;
  }

  boolean snapNow() {
    if (!(tracked && jointsReady)) { wasDown = false; return false; }
    boolean down = fingersDown();
    int now = millis();
    if (fingerRatio > ratioPeak || now - ratioPeakAt > 350) { ratioPeak = fingerRatio; ratioPeakAt = now; }
    boolean snap = (down && !wasDown) || ratioPeak - fingerRatio > 0.35;
    wasDown = down;
    if (snap) flickSpeed = (ratioPeak - fingerRatio) / max((now - ratioPeakAt) / 1000.0, 0.05);
    if (snap) { snapSeenAt = now; ratioPeak = fingerRatio; ratioPeakAt = now; }
    return snap;
  }

  void checkSnap() {
    if (snapBall == null) return;
    if (millis() > snapUntil) { snapBall = null; return; }
    if (!(tracked && jointsReady)) return;
    if (fingersDown()) {
      PVector v = snapBall.vel;
      float hv = max(sqrt(v.x * v.x + v.z * v.z), 1e-3);
      snapBall.omega.set(-v.z / hv * 28, 0, v.x / hv * 28);
      snapAt = millis();
      snapBall = null;
    }
  }
}
