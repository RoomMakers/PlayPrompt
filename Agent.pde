// AI 에이전트와 대화하기 — UDP 통신과 직접 만든 입력창 이용
//  - 화면 아래 입력창에 쓴 문장을 Python 에이전트(ai/agent_server.py)로 보내고 (UDP 8771)
//  - 에이전트가 돌려준 "행동 목록"(공 만들기, 농구대 세우기, 배경 바꾸기 …)을 방에 적용한다 (UDP 8772)
//  - 손으로 공을 옮기면 그 사실도 에이전트에게 알려서 다시 정리할 수 있게 한다
//  교재: 11.5 키보드, 11.6 이벤트(keyPressed/keyTyped), 10장 텍스트, 16장 GUI

import java.util.concurrent.ConcurrentLinkedQueue;

class AgentLink implements Runnable {
  final int BAR_H = 46;
  String input = "";
  boolean focused = false;
  boolean auto = false;                // 손으로 옮기면 자동으로 다시 배치 (TAB 으로 켜기)
  ArrayList<String> log = new ArrayList<String>();
  String status = "";
  volatile int lastPong = -100000;
  volatile String mode = "";
  ConcurrentLinkedQueue<String> inbox = new ConcurrentLinkedQueue<String>();
  DatagramSocket sendSock;
  int lastStateSent = 0;

  void start() {
    try { sendSock = new DatagramSocket(); } catch (Exception e) { println("[agent] " + e); }
    Thread t = new Thread(this, "handvr-agent");
    t.setDaemon(true);
    t.start();
    say("AI", "Enter 를 누르고 명령을 입력하세요. 예) 빨간 구체를 왼쪽에 배치하고 초록 구체 주변에 장애물을 만들어줘");
  }

  public void run() {                  // 수신 스레드: 받은 글자를 그대로 대기열에 넣기만 한다
    try (DatagramSocket sock = new DatagramSocket(8772, InetAddress.getByName("127.0.0.1"))) {
      byte[] buf = new byte[65535];
      while (true) {
        DatagramPacket p = new DatagramPacket(buf, buf.length);
        sock.receive(p);
        inbox.add(new String(p.getData(), 0, p.getLength(), java.nio.charset.StandardCharsets.UTF_8));
      }
    } catch (Exception e) {
      println("[agent] listener stopped: " + e);
    }
  }

  boolean connected() { return millis() - lastPong < 3000; }

  // ---------------------------------------------------------------- 에이전트에게 보내기 (UDP)
  void send(JSONObject msg) {
    if (sendSock == null) return;
    try {
      byte[] data = msg.format(-1).getBytes(java.nio.charset.StandardCharsets.UTF_8);
      sendSock.send(new DatagramPacket(data, data.length, InetAddress.getByName("127.0.0.1"), 8771));
    } catch (Exception e) {
      println("[agent] send failed: " + e);
    }
  }

  JSONObject stateJSON() {
    JSONObject st = new JSONObject();
    JSONArray bs = new JSONArray();
    for (Ball b : balls) {
      JSONObject o = new JSONObject();
      o.setString("id", b.id);
      o.setString("color", b.colorName);
      o.setFloat("x", b.target != null ? b.target.x : b.pos.x);
      o.setFloat("y", b.pos.y);
      o.setFloat("z", b.target != null ? b.target.z : b.pos.z);
      o.setFloat("r", b.r);
      o.setBoolean("held", b.held);
      o.setString("kind", b.kind);
      bs.append(o);
    }
    JSONArray xs = new JSONArray();
    for (Box x : boxes) {
      JSONObject o = new JSONObject();
      o.setFloat("x", x.x); o.setFloat("z", x.z);
      o.setFloat("w", x.w); o.setFloat("h", x.h); o.setFloat("d", x.d);
      o.setString("tag", x.tag);
      o.setBoolean("open", x.open);
      xs.append(o);
    }
    st.setJSONArray("balls", bs);
    st.setJSONArray("boxes", xs);
    JSONArray hs = new JSONArray();
    for (Hoop h : hoops) {
      JSONObject o = new JSONObject();
      o.setFloat("x", h.x); o.setFloat("z", h.z); o.setInt("score", h.score);
      if (h.wall().length() > 0) o.setString("wall", h.wall());
      hs.append(o);
    }
    st.setJSONArray("hoops", hs);
    JSONArray sb = new JSONArray();
    for (Scoreboard s : scoreboards) {
      JSONObject o = new JSONObject();
      o.setString("wall", s.wall); o.setFloat("pos", s.pos);
      sb.append(o);
    }
    st.setJSONArray("scoreboards", sb);
    JSONObject sc = new JSONObject();
    sc.setInt("goals", goals); sc.setInt("shots", shots); sc.setInt("streak", streak);
    st.setJSONObject("score", sc);
    if (moleMachine != null) {                 // 두더지잡기 기계 (없으면 키 자체가 없음)
      JSONObject mm = new JSONObject();
      mm.setString("wall", moleMachine.wall);
      mm.setFloat("x", moleMachine.x); mm.setFloat("z", moleMachine.z);
      mm.setBoolean("playing", moleMachine.playing);
      mm.setInt("score", moleMachine.score);
      mm.setFloat("time_left", moleMachine.timeLeft());
      st.setJSONObject("mole_machine", mm);
    }
    st.setFloat("gravity", gravity);
    st.setString("theme", theme);
    JSONArray ws = new JSONArray();
    for (RoomWindow w : windows) {
      JSONObject o = new JSONObject();
      o.setString("wall", w.wall); o.setFloat("pos", w.pos);
      o.setBoolean("left_open", w.targetL > 0.3); o.setBoolean("right_open", w.targetR > 0.3);
      ws.append(o);
    }
    st.setJSONArray("windows", ws);
    if (door != null) {
      JSONObject d = new JSONObject();
      d.setString("wall", door.wall); d.setFloat("pos", door.pos);
      d.setBoolean("open", door.target > 0.01);
      d.setBoolean("player_in_next_room", !playerInMain());
      st.setJSONObject("door", d);
    }
    JSONObject pl = new JSONObject();             // 지금 서 있는 곳과 보는 방향: "앞/왼쪽/뒤" 를 사용자 기준으로 풀 때 쓴다
    pl.setFloat("x", player.x); pl.setFloat("z", player.z); pl.setFloat("yaw", player.yaw);
    st.setJSONObject("player", pl);
    return st;
  }

  void sendPrompt(String text) {
    say("나", text);
    JSONObject m = new JSONObject();
    m.setString("type", "prompt");
    m.setString("text", text);
    m.setJSONObject("state", stateJSON());
    send(m);
    status = connected() ? "에이전트가 생각 중..." : "에이전트가 꺼져 있어요 (ai/START_AGENT.cmd 실행)";
  }

  // 사람이 손으로 공을 옮겼다 (Ball.update 에서 공이 멈췄을 때 호출)
  void ballMoved(Ball b, PVector from) {
    if (!auto || !connected() || b.kind.equals("basketball")) return;   // 농구공은 던지고 노는 공이라 되돌리지 않음
    JSONObject m = new JSONObject();
    m.setString("type", "moved");
    m.setString("id", b.id);
    JSONArray f = new JSONArray(); f.append(from.x); f.append(from.z);
    JSONArray t = new JSONArray(); t.append(b.pos.x); t.append(b.pos.z);
    m.setJSONArray("from", f);
    m.setJSONArray("to", t);
    m.setJSONObject("state", stateJSON());
    send(m);
  }

  // ---------------------------------------------------------------- 받은 행동을 방에 적용하기
  void update() {
    if (millis() - lastStateSent > 1000) {       // 1초마다 현재 상태 전송 (연결 확인 겸용)
      lastStateSent = millis();
      JSONObject m = new JSONObject();
      m.setString("type", "state");
      m.setJSONObject("state", stateJSON());
      send(m);
    }
    String raw;
    while ((raw = inbox.poll()) != null) {
      JSONObject m = null;
      try { m = parseJSONObject(raw); } catch (Exception e) { println("[agent] bad message: " + e); }
      if (m == null) continue;
      String type = m.getString("type", "");
      if (type.equals("pong")) {
        lastPong = millis();
        mode = m.getString("mode", "");
      } else if (type.equals("status")) {
        status = m.getString("text", "");
      } else if (type.equals("actions")) {
        status = "";
        JSONArray acts = m.getJSONArray("actions");
        if (acts != null) for (int i = 0; i < acts.size(); i++) apply(acts.getJSONObject(i));
        String s = m.getString("say", "");
        if (s.length() > 0) say("AI", s);
      }
    }
  }

  // 에이전트가 보낸 행동 하나를 3D 공간에 적용
  void apply(JSONObject a) {
    String op = a.getString("op", "");
    if (op.equals("move")) {
      Ball b = findBall(a.getString("id", ""));
      if (b != null && !b.held) {
        b.target = new PVector(a.getFloat("x", b.pos.x), 0, a.getFloat("z", b.pos.z));
        b.userMoved = false;
        b.startAt = millis() + int(a.getFloat("delay", 0) * 1000);
        b.hop = 0;
        for (Box x : boxes) {          // 통 안으로 들어가거나 통에서 나오는 이동이면 벽을 넘도록 띄운다
          if (x.open && (x.contains(b.pos.x, b.pos.z) || x.contains(b.target.x, b.target.z))) {
            b.hop = max(b.hop, x.h + 0.45);
            b.hopDist = max(x.w, x.d) / 2 + b.r;
          }
        }
      }
    } else if (op.equals("create_ball")) {
      String id = a.getString("id", "ball" + balls.size());
      if (findBall(id) == null) {
        String kind = a.getString("kind", "plain");
        boolean bb = kind.equals("basketball");
        float r = a.getFloat("r", bb ? 0.18 : 0.2);
        Ball nb = new Ball(id, bb ? "orange" : a.getString("color", "white"), a.getFloat("x", 0), 2.2, a.getFloat("z", 4), r);
        nb.kind = kind;
        balls.add(nb);
      }
    } else if (op.equals("add_hoop")) {
      Hoop h = hoopFor(a);                 // rel / wall 이 있으면 그 벽을 등지고 (Placement.pde), 아니면 x, z 그대로
      hoops.add(h);
      player.lookAtHoop(h);                // 새로 세운 농구대가 보이게
    } else if (op.equals("remove_hoop")) {
      hoops.clear();
    } else if (op.equals("add_scoreboard")) {
      WallSpot sp = spotFor(a, 0.85, "scoreboard", "left");   // rel 이 있으면 나 기준 방향 (Placement.pde)
      String wall = sp.wall.equals("front") ? "near" : sp.wall;   // "front" 로 와도 등 뒤 벽(near)
      if (!wall.equals("right") && !wall.equals("back") && !wall.equals("near")) wall = "left";
      Scoreboard old = findScoreboard(wall);           // 같은 벽에 이미 있으면 바꿔 단다
      if (old != null) scoreboards.remove(old);
      float p = sp.pos;
      scoreboards.add(new Scoreboard(wall, Float.isNaN(p) ? defaultScoreboardPos(wall) : p));
    } else if (op.equals("remove_scoreboard")) {
      String wall = a.getString("wall", "");
      for (int i = scoreboards.size() - 1; i >= 0; i--)
        if (wall.length() == 0 || scoreboards.get(i).wall.equals(wall)) scoreboards.remove(i);
    } else if (op.equals("add_mole_machine")) {          // 두더지잡기 기계를 벽 쪽에 놓기 (MoleMachine.pde)
      WallSpot sp = spotFor(a, 0.95, "mole", "back");         // rel 이 있으면 나 기준 방향 (Placement.pde)
      placeMoleMachine(sp.wall, sp.pos);
    } else if (op.equals("start_mole_game")) {           // 30초 게임 시작 (기계가 없으면 먼저 놓음)
      if (moleMachine == null) placeMoleMachine("back", Float.NaN);
      moleMachine.start();
    } else if (op.equals("remove_mole_machine")) {
      moleMachine = null;
    } else if (op.equals("reset_score")) {
      resetScore();
    } else if (op.equals("shoot")) {
      Ball b = findBall(a.getString("id", ""));
      if (b != null && !b.held) {
        b.pendingShot = true; b.shootAt = millis() + int(a.getFloat("delay", 0) * 1000);
        if (hoops.size() > 0) player.lookAtHoop(nearestHoop(b.pos));
      }
    } else if (op.equals("remove")) {
      Ball b = findBall(a.getString("id", ""));
      if (b != null) {
        if (hand.holding == b) hand.holding = null;
        balls.remove(b);
      }
    } else if (op.equals("add_box")) {
      Box nb = new Box(a.getFloat("x", 0), a.getFloat("z", 4), a.getFloat("w", 0.4), a.getFloat("h", 0.6),
                       a.getFloat("d", 0.4), a.getString("tag", "box"));
      nb.open = a.getBoolean("open", false);
      boxes.add(nb);
    } else if (op.equals("clear_boxes")) {
      String tag = a.getString("tag", "");
      for (int i = boxes.size() - 1; i >= 0; i--) {
        if (tag.length() == 0 || boxes.get(i).tag.equals(tag)) boxes.remove(i);
      }
    } else if (op.equals("set_color")) {
      Ball b = findBall(a.getString("id", ""));
      if (b != null) { b.colorName = a.getString("color", b.colorName); b.c = colorFor(b.colorName); }
    } else if (op.equals("set_gravity")) {
      gravity = a.getFloat("value", 9.8);
    } else if (op.equals("add_window")) {               // 창문 (Window.pde)
      WallSpot sp = spotFor(a, 1.07, "window", "back");       // rel 이 있으면 나 기준 방향 (Placement.pde)
      placeWindow(sp.wall, sp.pos);
    } else if (op.equals("open_window") || op.equals("close_window")) {
      if (windows.size() == 0) placeWindow("back", Float.NaN);
      setWindowOpen(a.getString("wall", ""), a.getString("side", "both"), op.equals("open_window"));
    } else if (op.equals("remove_window")) {
      String wall = a.getString("wall", "");
      for (int i = windows.size() - 1; i >= 0; i--)
        if (wall.length() == 0 || windows.get(i).wall.equals(wall)) windows.remove(i);
      grabbedWindow = null;
    } else if (op.equals("add_door")) {                 // 문 + 옆방 (Door.pde). 방향을 안 주면 내 앞
      if (!a.hasKey("rel") && !a.hasKey("wall")) a.setString("rel", "front");
      WallSpot sp = spotFor(a, 0.6, "door", "back");
      placeDoor(sp.wall, sp.pos);
    } else if (op.equals("open_door") || op.equals("close_door")) {
      if (door == null) { WallSpot sp = relativeSpot("front", 0.6, "door"); placeDoor(sp.wall, sp.pos); }
      setDoorOpen(op.equals("open_door"));
    } else if (op.equals("remove_door")) {
      removeDoor();
    } else if (op.equals("set_theme")) {                 // 방 겉모습만 바꾸기: default / space / game (Render.pde)
      setTheme(a.getString("theme", "default"));
    } else if (op.equals("reset")) {
      resetScene();
    }
  }

  void say(String who, String text) {
    log.add(who + ": " + text);
    while (log.size() > 4) log.remove(0);
  }

  // ---------------------------------------------------------------- 입력창에 글 쓰기 (키보드 이벤트)
  void focus() { focused = true; composing = false;moveF = moveB = moveL = moveR = false; turnLeft = turnRight = lookUp = lookDown = false; }

  void keyDown() {                     // keyPressed() 에서 호출 (입력창이 켜져 있을 때)
    if (key == ESC) { key = 0; focused = false; return; }      // key = 0 : ESC 로 스케치가 꺼지지 않게
    if (key == ENTER || key == RETURN) {
      String t = input.trim();
      input = "";
      composing = false;
      focused = false;
      if (t.length() > 0) sendPrompt(t);
      return;
    }
    if (key == BACKSPACE) {
      if (input.length() > 0) {
        String rest = input.substring(0, input.length() - 1);
        // 조합 중이면 자모 하나만 지움 (게임 → 게이), 아니면 글자 통째로
        String back = composing ? hangulBack(input.charAt(input.length() - 1)) : "";
        input = rest + back;
        composing = back.length() > 0;
      }
      return;
    }
    if (keyCode == 86 && keyEvent != null && keyEvent.isControlDown()) paste();   // Ctrl+V
  }

  boolean composing = false;           // 마지막 글자가 자모를 합치는 중인지 (맥: 자모가 하나씩 들어옴, Hangul.pde)

  void typed(char ch) {                // keyTyped() 에서 호출. 윈도우: 완성된 글자, 맥: 자모 하나씩
    if (ch == CODED || ch < 32 || ch == 127) return;
    if (isJamoCons(ch) || isJamoVowel(ch)) {
      String joined = composing && input.length() > 0 ? hangulJoin(input.charAt(input.length() - 1), ch) : null;
      if (joined != null) {
        input = input.substring(0, input.length() - 1) + joined;
        composing = true;
        return;
      }
      if (input.length() < 200) { input += ch; composing = true; }
      return;
    }
    composing = false;
    if (input.length() < 200) input += ch;
  }

  void paste() {
    try {
      Object data = java.awt.Toolkit.getDefaultToolkit().getSystemClipboard()
        .getData(java.awt.datatransfer.DataFlavor.stringFlavor);
      if (data != null) {
        String s = data.toString().replace('\n', ' ').replace('\r', ' ');
        input = (input + s).substring(0, min(200, input.length() + s.length()));
        composing = false;
      }
    } catch (Throwable e) {
      println("[agent] paste failed: " + e);
    }
  }

  // ---------------------------------------------------------------- 입력창과 대화 그리기
  void draw() {
    float y0 = height - BAR_H;
    textAlign(LEFT, CENTER);
    // 대화 기록 (입력창 바로 위)
    textSize(15);
    float ly = y0 - 8 - log.size() * 22;
    if (log.size() > 0) {
      noStroke(); fill(10, 12, 18, 150);
      rect(0, ly - 6, width, log.size() * 22 + 14);
    }
    for (int i = 0; i < log.size(); i++) {
      String line = log.get(i);
      if (line.startsWith("나:")) fill(150, 200, 255); else fill(235, 235, 220);
      text(fit(line, width - 28, false), 14, ly + i * 22 + 11);
    }
    // 입력창
    noStroke(); fill(14, 16, 22, 240);
    rect(0, y0, width, BAR_H);
    stroke(focused ? color(120, 180, 255) : color(70, 76, 96)); strokeWeight(2);
    line(0, y0, width, y0);
    textSize(17);
    String right = connected()
      ? (mode.equals("llm") ? "AI 연결됨 (LLM)" : "AI 연결됨 (오프라인 규칙)") + "   자동 재배치: " + (auto ? "켜짐" : "꺼짐") + " [TAB]"
      : "에이전트 꺼짐 - ai/START_AGENT.cmd";
    textSize(13);
    float rw = textWidth(right);
    fill(connected() ? color(140, 220, 160) : color(255, 150, 130));
    text(right, width - rw - 14, y0 + BAR_H / 2);
    textSize(17);
    float maxW = width - rw - 60;
    if (focused) {
      String caret = (millis() / 500) % 2 == 0 ? "|" : " ";
      fill(255);
      text("> " + fit(input, maxW - 30, true) + caret, 14, y0 + BAR_H / 2);
    } else if (status.length() > 0) {
      fill(255, 220, 140);
      text(fit(status, maxW, false), 14, y0 + BAR_H / 2);
    } else {
      fill(140, 146, 165);
      text(fit("> Enter 를 누르거나 여기를 클릭해서 명령 입력", maxW, false), 14, y0 + BAR_H / 2);
    }
    textSize(14);
  }

  // 너비에 맞게 자르기. keepTail = true 면 뒤쪽(방금 친 글자)을 남긴다
  String fit(String s, float maxW, boolean keepTail) {
    if (textWidth(s) <= maxW) return s;
    if (keepTail) {
      while (s.length() > 1 && textWidth("…" + s) > maxW) s = s.substring(1);
      return "…" + s;
    }
    while (s.length() > 1 && textWidth(s + "…") > maxW) s = s.substring(0, s.length() - 1);
    return s + "…";
  }
}
