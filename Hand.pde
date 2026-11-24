// 가상 손: Python 트래커(UDP 8770)에서 받은 진짜 손 위치를 1인칭 시야 안으로 넣는다.
// 트래커가 꺼져 있으면 마우스가 손 역할 (클릭 = pinch, 휠 = 앞/뒤)
// 교재: 11.2 이징·dist·pmouse(속도), 11.4 mousePressed, 11.6 이벤트(집기 = 누르는 순간 한 번)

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
  PVector vel = new PVector();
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
      vel.set(0, 0, 0);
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
    PVector target = player.toWorld(r, u, depth);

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

    prev.set(pos);
    float easing = tracked ? 0.35 : 0.5;    // 11.2 이징
    pos.x += (target.x - pos.x) * easing;
    pos.y += (target.y - pos.y) * easing;
    pos.z += (target.z - pos.z) * easing;
    pos.y = max(pos.y, 0.05);
    vel = PVector.sub(pos, prev).div(max(dt, 1e-3));  // pmouse 개념: 이전 위치와의 차 = 속도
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
    if (!visible) {                 // 손이 사라지면 들고 있던 공은 그 자리에 떨어뜨림
      if (holding != null) { holding.held = false; holding.userMoved = true; holding.vel.set(0, 0, 0); holding = null; }
      wasPinch = false;
      return;
    }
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
      // 웹캠은 앞뒤 추정이 약하다 → 앞 성분이 전체 속도의 60% 미만이면 60%로 끌어올림, 뒤로는 절대 안 감
      vf = max(vf, speed * 0.6);
      PVector throwV = PVector.mult(rgt, vr);
      throwV.add(PVector.mult(up, vu));
      throwV.add(PVector.mult(fwd, vf));
      throwV.mult(THROW_POWER);
      if (holding.kind.equals("basketball") && hoops.size() > 0 && throwV.y > 0.8) {   // 위로 던졌으면 슛으로 침
        shots++;
        holding.shotActive = true;
        throwV = assistThrow(holding, throwV);                                       // 농구대 쪽으로 살짝 보정
      }
      println(String.format("[HandVR] throw  right=%.2f up=%.2f fwd=%.2f  (speed %.2f)", vr, vu, vf, speed));
      holding.vel = throwV;
      holding = null;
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
          if (push > 0 && b.target == null) {
            if (!b.userMoved) { b.grabPos = b.pos.copy(); b.userMoved = true; }
            b.pos.add(PVector.mult(d, minD - dist));
            b.vel.add(PVector.mult(d, push * 0.8));
          }
        }
      }
    }
    wasPinch = pinch;
  }
}
