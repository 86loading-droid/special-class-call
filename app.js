(function () {
  "use strict";
  // 두 가지 방식을 같은 화면으로 씁니다.
  //  인터넷 중계: https 주소(GitHub Pages)로 열었을 때 — 학교 와이파이·랜선·5G 어디서나
  //  학교망 직접: 학교 중계 컴퓨터 주소(http://학교망IP:8080)로 열었을 때
  const $ = (id) => document.getElementById(id);
  const RELAY = location.protocol === "https:" && !!window.Relay;
  const KEY = RELAY ? "scc-session-relay" : "scc-session";
  const POLL_MS = 1500;
  const TTL = (window.SCC && window.SCC.callTtlMs) || 600000;
  const state = { myCalls: new Set(), sentId: null, session: null, activeCallId: null, lastSeenCallId: null, ackedIds: new Set(), repeatTimer: null, pollTimer: null, audioCtx: null, stops: [], beat: null };

  function setStatus(t) { $("status").textContent = t; }
  function log(t) { const p = document.createElement("p"); p.textContent = new Date().toLocaleTimeString("ko-KR") + "  " + t; $("log").prepend(p); }

  // ---------- 소리 ----------
  function ctx() { if (!state.audioCtx) state.audioCtx = new (window.AudioContext || window.webkitAudioContext)(); return state.audioCtx; }
  function beep(c, freq, start, dur, vol) {
    const o = c.createOscillator(), g = c.createGain();
    o.type = "square"; o.frequency.value = freq;
    g.gain.setValueAtTime(0, start); g.gain.linearRampToValueAtTime(vol, start + 0.01); g.gain.linearRampToValueAtTime(0, start + dur);
    o.connect(g).connect(c.destination); o.start(start); o.stop(start + dur + 0.02);
  }
  function playSound() {
    if (!$("sound-on").checked) return;
    const c = ctx(); if (c.state === "suspended") c.resume().catch(() => {});
    const t = c.currentTime, v = Number($("volume").value) * 0.4;
    if ($("sound-choice").value === "chime") [523, 659, 784].forEach((f, i) => beep(c, f, t + i * 0.35, 0.3, v));
    else for (let i = 0; i < 3; i++) beep(c, 880, t + i * 0.5, 0.35, v);
  }

  // ---------- 화면 꺼짐 방지 ----------
  let wakeLock = null;
  async function keepAwake() {
    if (!("wakeLock" in navigator)) return;
    if (!$("keep-awake").checked || !state.session || document.visibilityState !== "visible") return releaseWake();
    if (wakeLock) return;
    try { wakeLock = await navigator.wakeLock.request("screen"); wakeLock.addEventListener("release", () => { wakeLock = null; }); } catch (e) { wakeLock = null; }
  }
  function releaseWake() { if (wakeLock) { wakeLock.release().catch(() => {}); wakeLock = null; } }
  document.addEventListener("visibilitychange", keepAwake);
  $("keep-awake").addEventListener("change", keepAwake);

  // ---------- 알람 ----------
  function showAlarm(title, detail, drill) {
    $("alarm-title").textContent = (drill ? "[훈련] " : "") + title;
    $("alarm-detail").textContent = detail;
    $("alarm").classList.remove("hidden");
    $("alarm").classList.toggle("flash", $("visual-on").checked);
    if (navigator.vibrate) navigator.vibrate([400, 200, 400, 200, 400]);
  }
  function hideAlarm() { $("alarm").classList.add("hidden"); $("alarm").classList.remove("flash"); }
  function startRepeat(id) { stopRepeat(); state.repeatTimer = setInterval(() => { if (state.activeCallId !== id) return stopRepeat(); playSound(); }, 4000); }
  function stopRepeat() { if (state.repeatTimer) clearInterval(state.repeatTimer); state.repeatTimer = null; }
  // 내가 보낸 호출: 소리·진동 없이 작은 네모 상자만 깜빡임. [확인]을 누르면 꺼짐
  function ackCount(c) { return c.acked && typeof c.acked === "object" ? Object.keys(c.acked).length : Number(c.ackedCount || 0); }
  function showSent(c) {
    state.sentId = c.id;
    $("sent-text").textContent = (c.drill ? "[훈련] " : "") + "호출 보냄 · 확인 " + ackCount(c) + "명";
    $("sent-box").classList.remove("hidden");
  }
  function hideSent() { state.sentId = null; $("sent-box").classList.add("hidden"); }
  function onCall(c) {
    if (!c || !c.id) return;
    if (state.myCalls.has(c.id)) {
      if (state.sentId === c.id || (c.id !== state.lastSeenCallId && !state.ackedIds.has(c.id))) { state.lastSeenCallId = c.id; showSent(c); }
      return;
    }
    if (state.ackedIds.has(c.id)) return;
    if (c.id === state.lastSeenCallId) return;
    state.lastSeenCallId = c.id;
    if (c.at && Date.now() - c.at > TTL) return;
    state.activeCallId = c.id;
    showAlarm(c.room + " 비상 호출", c.by + "(" + c.role + ") · " + new Date(c.at || Date.now()).toLocaleTimeString("ko-KR"), c.drill);
    log((c.drill ? "훈련 " : "") + c.room + " 호출 수신");
    playSound(); startRepeat(c.id);
  }
  function setPending(on) {
    $("pending-note").classList.toggle("hidden", !on);
    $("call-btn").disabled = on; $("drill-btn").disabled = on;
    if (on) setStatus("관리 컴퓨터 승인 대기");
  }
  function deviceKind() {
    const ua = navigator.userAgent;
    if (/iPad|Tablet|SM-T/.test(ua) || (/Android/.test(ua) && !/Mobile/.test(ua)) || (/Macintosh/.test(ua) && navigator.maxTouchPoints > 1)) return "태블릿";
    if (/Mobi|iPhone|Android/.test(ua)) return "휴대폰";
    return "컴퓨터";
  }
  function forget(msg) {
    try { localStorage.removeItem(KEY); } catch (e) {}
    state.stops.forEach((f) => f()); state.stops = [];
    if (state.pollTimer) clearInterval(state.pollTimer);
    if (state.beat) clearInterval(state.beat);
    state.session = null; setStatus(msg || "다시 입장해 주세요");
    setTimeout(() => location.reload(), 1500);
  }

  // ---------- 방식 1: 인터넷 중계 ----------
  const R = {
    async join(f) {
      const code = f.schoolCode.trim().toUpperCase();
      if (!/^[A-Z0-9]{6,12}$/.test(code)) throw new Error("학교 코드가 맞지 않습니다.");
      await Relay.token();
      const school = await Relay.req("GET", "scc/schools/" + code);
      if (!school) throw new Error("학교 코드가 맞지 않습니다.");
      const uid = Relay.uid();
      const approved = school.approval === false;
      await Relay.req("PUT", "scc/members/" + code + "/" + uid, { name: f.name, role: f.role, room: f.room, device: deviceKind(), approved, joinedAt: Relay.TS, lastSeen: Relay.TS });
      return { mode: "relay", schoolCode: code, schoolName: school.name, name: f.name, role: f.role, room: f.room, uid, approved };
    },
    start() {
      const s = state.session; const base = "scc/members/" + s.schoolCode + "/" + s.uid;
      let callsOn = false;
      state.stops.push(Relay.listen(base, (m, why) => {
        if (!m) { if (why !== "cancel") forget("관리 컴퓨터에서 내보냈습니다. 다시 입장해 주세요"); return; }
        setPending(m.approved !== true);
        if (m.approved === true && !callsOn) {
          callsOn = true;
          state.stops.push(Relay.listen("scc/calls/" + s.schoolCode, (c) => { if (c) onCall(c); }, (st) => setStatus(s.schoolName + " · " + st)));
        }
      }, (st) => { if (!callsOn) setStatus(st === "연결됨" ? "관리 컴퓨터 승인 대기" : st); }));
      const beat = () => Relay.req("PATCH", base, { lastSeen: Relay.TS }).catch(() => {});
      beat(); state.beat = setInterval(beat, 30000);
    },
    async call(drill) {
      const s = state.session; const id = Math.random().toString(36).slice(2, 14);
      state.myCalls.add(id);
      await Relay.req("PUT", "scc/calls/" + s.schoolCode, { id, room: s.room, by: s.name, role: s.role, at: Relay.TS, drill: !!drill });
      return id;
    },
    async ack(id) {
      const s = state.session;
      const c = await Relay.req("GET", "scc/calls/" + s.schoolCode);
      if (!c || c.id !== id) throw new Error("이미 끝난 호출입니다.");
      await Relay.req("PUT", "scc/calls/" + s.schoolCode + "/acked/" + s.uid, s.name + " / " + s.room);
      const c2 = await Relay.req("GET", "scc/calls/" + s.schoolCode + "/acked");
      return Object.keys(c2 || {}).length;
    }
  };

  // ---------- 방식 2: 학교망 직접(중계 컴퓨터) ----------
  async function post(path, body) {
    const r = await fetch(path, { method: "POST", headers: { "Content-Type": "application/json" }, body: JSON.stringify({ ...body, token: state.session && state.session.token }) });
    const data = await r.json().catch(() => ({}));
    return { ok: r.ok, status: r.status, data };
  }
  const L = {
    async join(f) {
      const r = await post("/api/join", { ...f, device: deviceKind() });
      if (!r.ok) throw new Error(r.data.error || "입장에 실패했습니다.");
      return { mode: "local", ...r.data };
    },
    start() {
      const poll = async () => {
        if (!state.session) return;
        try {
          const r = await fetch("/api/state?token=" + encodeURIComponent(state.session.token), { cache: "no-store" });
          if (r.status === 403) { const d = await r.json().catch(() => ({})); if (d.pending) { setPending(true); return; } }
          if (r.status === 401) return forget();
          const d = await r.json();
          setPending(false); setStatus(state.session.schoolName + " · 연결됨");
          if (d.call) onCall(d.call);
        } catch (e) { setStatus("연결 끊김, 다시 연결 중"); }
      };
      poll(); state.pollTimer = setInterval(poll, POLL_MS);
    },
    async call(drill) { const r = await post("/api/call", { drill: !!drill }); if (!r.ok) throw new Error(r.data.error || r.status); state.myCalls.add(r.data.id); return r.data.id; },
    async ack(id) { const r = await post("/api/ack", { callId: id }); if (!r.ok) throw new Error(r.data.error || r.status); return r.data.ackedCount; }
  };
  const T = RELAY ? R : L;

  function showMain() {
    $("join-panel").classList.add("hidden");
    $("call-panel").classList.remove("hidden");
    $("settings-panel").classList.remove("hidden");
    $("who").textContent = state.session.schoolName + " · " + state.session.room + " · " + state.session.name + " 님 (" + state.session.role + ")";
    keepAwake();
  }

  async function join() {
    $("join-error").classList.add("hidden");
    $("join-btn").disabled = true;
    try {
      const f = { schoolCode: $("school-code").value, name: $("user-name").value.trim(), role: $("user-role").value, room: $("room").value.trim() };
      if (!f.name || !f.room) throw new Error("이름과 교실을 입력하세요.");
      const s = await T.join(f);
      state.session = s;
      try { localStorage.setItem(KEY, JSON.stringify(s)); } catch (e) {}
      ctx(); showMain(); setPending(s.approved === false); T.start();
      log("입장: " + s.schoolName + " " + s.room);
    } catch (e) {
      $("join-error").textContent = e.message || "입장에 실패했습니다.";
      $("join-error").classList.remove("hidden");
    } finally { $("join-btn").disabled = false; }
  }
  async function sendCall(drill) {
    try { const id = await T.call(drill); state.myCalls.add(id); showSent({ id, drill, acked: {} }); state.lastSeenCallId = id; log((drill ? "모의 훈련 " : "") + "호출을 보냈습니다"); }
    catch (e) { log("호출 실패: " + e.message); }
  }
  async function ack() {
    if (!state.activeCallId) return hideAlarm();
    const id = state.activeCallId;
    try {
      const n = await T.ack(id);
      state.ackedIds.add(id); state.activeCallId = null; stopRepeat(); hideAlarm();
      log("확인 완료 (지금까지 " + n + "명)");
    } catch (e) { log("확인 실패: " + e.message); if (/끝난/.test(e.message)) { state.activeCallId = null; stopRepeat(); hideAlarm(); } }
  }

  $("join-btn").addEventListener("click", join);
  $("call-btn").addEventListener("click", () => sendCall(false));
  $("drill-btn").addEventListener("click", () => sendCall(true));
  $("ack-btn").addEventListener("click", ack);
  $("sent-ack").addEventListener("click", () => { if (state.sentId) state.ackedIds.add(state.sentId); hideSent(); log("보낸 호출 표시를 껐습니다"); });
  $("test-alarm").addEventListener("click", playSound);

  // ---------- 시작 ----------
  let saved = null;
  try { saved = JSON.parse(localStorage.getItem(KEY) || "null"); } catch (e) { saved = null; }
  if (saved) {
    state.session = saved; showMain(); setPending(saved.approved === false); T.start();
    $("sound-unlock").classList.remove("hidden");
    const unlock = () => { try { const c = ctx(); if (c.state === "suspended") c.resume(); } catch (e) {} $("sound-unlock").classList.add("hidden"); document.removeEventListener("pointerdown", unlock); };
    document.addEventListener("pointerdown", unlock);
  } else {
    setStatus("입장 전");
    const q = new URLSearchParams(location.search);
    const code = q.get("c") || q.get("code");
    if (code) $("school-code").value = code.toUpperCase();
  }
})();
