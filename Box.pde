// 상자: 에이전트가 만든다.
//   open = false : 속이 찬 장애물. 공은 부딪혀 튕긴다.
//   open = true  : 위가 뚫린 통(바구니). 얇은 벽 4장으로 되어 있어 공을 안에 넣을 수 있다.

class Box {
  float x, z, w, h, d;
  String tag;
  boolean open = false;
  final float WALL = 0.05;      // 통의 벽 두께 (m)
  float grow = 0;               // 0 → 1 로 자라나며 등장 (이징)

  Box(float x, float z, float w, float h, float d, String tag) {
    this.x = x; this.z = z; this.w = w; this.h = h; this.d = d; this.tag = tag;
  }

  void update() { grow += (1 - grow) * 0.15; }

  float top() { return h * grow; }

  // 바닥에서 본 사각형 안에 (px, pz) 가 들어 있는가
  boolean contains(float px, float pz) {
    return abs(px - x) < w / 2 && abs(pz - z) < d / 2;
  }

  // 통의 벽 4장: {x0, x1, z0, z1}  순서 = 왼쪽, 오른쪽, 앞(z 작은 쪽), 뒤
  float[][] walls() {
    float x0 = x - w / 2, x1 = x + w / 2, z0 = z - d / 2, z1 = z + d / 2;
    return new float[][] {
      {x0, x0 + WALL, z0, z1}, {x1 - WALL, x1, z0, z1},
      {x0 + WALL, x1 - WALL, z0, z0 + WALL}, {x0 + WALL, x1 - WALL, z1 - WALL, z1}
    };
  }

  void collide(Ball b) {
    float hh = top();
    if (!open) { collideSlab(b, x - w / 2, x + w / 2, hh, z - d / 2, z + d / 2); return; }
    for (float[] s : walls()) collideSlab(b, s[0], s[1], hh, s[2], s[3]);
    if (contains(b.pos.x, b.pos.z) && b.pos.y < hh + b.r) {   // 통 안: 굴러다니지 말고 금방 자리잡게
      b.vel.x *= 0.92; b.vel.z *= 0.92;
      if (b.vel.y > 0) b.vel.y *= 0.8;
    }
  }

  // 공(구)과 직육면체(바닥 ~ hh) 충돌: 직육면체에서 공 중심에 가장 가까운 점을 찾는다
  void collideSlab(Ball b, float x0, float x1, float hh, float z0, float z1) {
    float cx = constrain(b.pos.x, x0, x1);
    float cy = constrain(b.pos.y, 0, hh);
    float cz = constrain(b.pos.z, z0, z1);
    float dx = b.pos.x - cx, dy = b.pos.y - cy, dz = b.pos.z - cz;
    float dist = sqrt(dx * dx + dy * dy + dz * dz);
    if (dist >= b.r) return;
    if (dist > 1e-4) {
      float nx = dx / dist, ny = dy / dist, nz = dz / dist;
      float push = b.r - dist;
      b.pos.x += nx * push; b.pos.y += ny * push; b.pos.z += nz * push;
      float vn = b.vel.x * nx + b.vel.y * ny + b.vel.z * nz;
      float bounce = open ? 1.3 : 1.6;     // 통의 벽은 덜 튕긴다
      if (vn < 0) { b.vel.x -= bounce * vn * nx; b.vel.y -= bounce * vn * ny; b.vel.z -= bounce * vn * nz; }
    } else {
      // 공 중심이 직육면체 안에 있음 → 더 얕게 박힌 쪽(x 또는 z)으로 밀어냄
      float mx = (x0 + x1) / 2, mz = (z0 + z1) / 2;
      float px = ((x1 - x0) / 2 + b.r) - abs(b.pos.x - mx), pz = ((z1 - z0) / 2 + b.r) - abs(b.pos.z - mz);
      if (px < pz) b.pos.x += (b.pos.x >= mx ? px : -px);
      else         b.pos.z += (b.pos.z >= mz ? pz : -pz);
    }
  }
}
