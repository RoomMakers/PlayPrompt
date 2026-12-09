// 1인칭 플레이어: 위치(x, z), 눈높이, 시선 각도(yaw)
// WASD = 시선 기준 전후좌우 이동 (11.5 keyPressed 변수처럼 "누르고 있는 동안" 이동)

class Player {
  float x, z, yaw, pitch;         // pitch > 0 = 아래를 봄
  float lookPitch = Float.NaN;    // 값이 있으면 그 각도로 천천히 고개를 돌림 (슛할 때 농구대 보기). ↑↓ 누르면 취소
  final float EYE = 1.6;
  final float SPEED = 2.2;        // m/s
  final float TURN = radians(90); // rad/s

  Player() { reset(); }

  void reset() { x = 0; z = 0.8; yaw = 0; pitch = radians(22); }   // 바닥의 공이 보이도록 살짝 내려다본 채로 시작

  void update(float dt) {
    float turn = (hand != null && hand.palmMode) ? TURN * 0.35 : TURN;   // 농구공을 받치고 있으면 천천히 돌아서 정밀 조준
    if (turnLeft)  yaw -= turn * dt;
    if (turnRight) yaw += turn * dt;
    if (lookDown || lookUp) lookPitch = Float.NaN;
    if (lookDown)  pitch += TURN * 0.7 * dt;
    if (lookUp)    pitch -= TURN * 0.7 * dt;
    if (!Float.isNaN(lookPitch)) {
      pitch += (lookPitch - pitch) * 0.08;
      if (abs(lookPitch - pitch) < radians(0.3)) lookPitch = Float.NaN;
    }
    pitch = constrain(pitch, radians(-50), radians(70));

    float fx = sin(yaw), fz = cos(yaw);   // forward
    float rx = cos(yaw), rz = -sin(yaw);  // right
    float mx = 0, mz = 0;
    if (moveF) { mx += fx; mz += fz; }
    if (moveB) { mx -= fx; mz -= fz; }
    if (moveR) { mx += rx; mz += rz; }
    if (moveL) { mx -= rx; mz -= rz; }
    float len = sqrt(mx * mx + mz * mz);
    if (len > 0) {
      x += mx / len * SPEED * dt;
      z += mz / len * SPEED * dt;
    }
    x = constrain(x, -ROOM_W + 0.3, ROOM_W - 0.3);
    z = constrain(z, 0.3, ROOM_D - 0.3);
  }

  // 농구대가 백보드까지 화면에 다 들어오도록 고개 들기
  void lookAtHoop(Hoop h) {
    lookPitch = atan2(EYE - 1.9, max(dist(x, z, h.x, h.rimZ()), 0.5));
  }

  // 월드 좌표 → 카메라 좌표 (cx: 오른쪽, cy: 위, cz: 앞)
  PVector toCamera(float wx, float wy, float wz) {
    float dx = wx - x, dy = wy - EYE, dz = wz - z;
    float cx = dx * cos(yaw) - dz * sin(yaw);          // 8.2 좌표축 회전 (yaw)
    float cz = dx * sin(yaw) + dz * cos(yaw);
    float cy2 = dy * cos(pitch) + cz * sin(pitch);     // pitch 회전
    float cz2 = -dy * sin(pitch) + cz * cos(pitch);
    return new PVector(cx, cy2, cz2);
  }

  // 카메라 좌표(오른쪽 r, 위 u, 앞 f) → 월드 좌표 (toCamera의 역변환)
  PVector toWorld(float r, float u, float f) {
    float dy = u * cos(pitch) - f * sin(pitch);
    float cz = u * sin(pitch) + f * cos(pitch);
    return new PVector(x + r * cos(yaw) + cz * sin(yaw), EYE + dy, z - r * sin(yaw) + cz * cos(yaw));
  }
}
