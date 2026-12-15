(function () {
  "use strict";
  // 학교 와이파이(같은 학교망) 전용. 학교 중계 컴퓨터 주소(http://학교망IP:8080)로 열었을 때만 동작합니다.
  // 인터넷 중계(GitHub Pages·Firebase) 방식은 2026-12-13 교수님 지시로 쓰지 않습니다(5G·외부인 접속 차단).
  const $ = (id) => document.getElementById(id);
  const KEY = "scc-session";
  // 같은 학교망 주소인지: 사설 주소(10.x, 172.16~31.x, 192.168.x)나 이 컴퓨터(localhost)
  function isSchoolNet(h) {
    if (h === "localhost" || h === "127.0.0.1") return true;
    const m = /^(\d+)\.(\d+)\.\d+\.\d+$/.exec(h); if (!m) return false;
    const a = +m[1], b = +m[2];
    return a === 10 || (a === 172 && b >= 16 && b <= 31) || (a === 192 && b === 168);
  }
  const ALLOWED = location.protocol === "http:" && isSchoolNet(location.hostname);
  // 교실 이름 비교: 띄어쓰기·대소문자 차이는 같은 교실로 봄
  const sameRoom = (x, y) => String(x || "").replace(/\s+/g, "").toLowerCase() === String(y || "").replace(/\s+/g, "").toLowerCase();
  const POLL_MS = 1500;
  const TTL = (window.SCC && window.SCC.callTtlMs) || 600000;
  const state = { links: new Set(), members: [], myCalls: new Set(), sentId: null, session: null, activeCallId: null, lastSeenCallId: null, ackedIds: new Set(), repeatTimer: null, pollTimer: null, audioCtx: null, stops: [], beat: null };

  function setStatus(t) { $("status").textContent = t; }

  // ---------- v7.3 진단 기록(이 기기) ----------
  // A02 학교망 밖 주소로 거부 / A03 서버에 닿지 않음 / A04 학교 코드 틀림 / A05 입장 기록 없음 / A06 학교망 주소가 아닌 곳에서 엶
  const DIAG_KEY = "scc-diag";
  const DIAG_TEXT = { A08: "서버 응답을 8초 넘게 받지 못함", A02: "학교망 밖 주소(5G·LTE)로 접속해 거부됨", A03: "서버에 닿지 못함(다른 와이파이·기기끼리 차단·서버 꺼짐)", A04: "학교 코드가 맞지 않음", A05: "입장 기록이 없어 다시 입장", A06: "학교망 주소가 아닌 곳(인터넷 주소 등)에서 화면을 엶" };
  function diagLoad() { try { return JSON.parse(localStorage.getItem(DIAG_KEY) || "null") || { recent: [], pending: [] }; } catch (e) { return { recent: [], pending: [] }; } }
  function diagSave(d) { try { localStorage.setItem(DIAG_KEY, JSON.stringify(d)); } catch (e) {} }
  function addDiag(code, msg) {
    const d = diagLoad(), now = Date.now(), last = d.recent[d.recent.length - 1];
    if (last && last.code === code && now - last.t < 60000) { last.n = (last.n || 1) + 1; last.t2 = now; }
    else { d.recent.push({ t: now, code, msg: msg || DIAG_TEXT[code] || "", n: 1 }); d.pending.push({ t: now, code, msg: msg || DIAG_TEXT[code] || "" }); }
    d.recent = d.recent.slice(-50); d.pending = d.pending.slice(-50); diagSave(d);
  }
  let diagSending = false;
  async function diagUpload() {
    const d = diagLoad(); if (!d.pending.length || diagSending) return;
    diagSending = true;
    try {
      const r = await fetch("/api/clientlog", { method: "POST", headers: { "Content-Type": "application/json" }, body: JSON.stringify({ device: deviceKind(), events: d.pending }) });
      if (r.ok) { const d2 = diagLoad(); d2.pending = []; diagSave(d2); }
    } catch (e) {} finally { diagSending = false; }
  }
  function diagText() {
    const d = diagLoad(), pad = (n) => String(n).padStart(2, "0");
    const fmt = (t) => { const x = new Date(t); return x.getFullYear() + "-" + pad(x.getMonth() + 1) + "-" + pad(x.getDate()) + " " + pad(x.getHours()) + ":" + pad(x.getMinutes()) + ":" + pad(x.getSeconds()); };
    const codes = [...new Set(d.recent.map((e) => e.code))];
    const lines = ["===== 비상호출 휴대폰 진단 기록 (v7.5) =====", "만든 시각: " + fmt(Date.now()),
      "기기: " + deviceKind() + " · 연 주소: " + location.protocol + "//" + location.host + " · 학교망 주소 여부: " + (ALLOWED ? "예" : "아니오"),
      "입장: " + (state.session ? state.session.schoolName + " · " + state.session.room + " · " + state.session.role : "입장 전"),
      "진단 코드: SCC75-PH:" + (codes.length ? codes.join(".") : "0"),
      "  (A=접속 문제. 이 기기에서 본 문제만 적힙니다. 컴퓨터·전산망 문제는 서버 컴퓨터의 진단하기.bat으로 확인)", "",
      "--- 최근 기록 ---"];
    if (!d.recent.length) lines.push("  없음");
    d.recent.slice(-30).forEach((e) => lines.push("  " + fmt(e.t) + " | " + e.code + " | " + (DIAG_TEXT[e.code] || e.msg) + (e.n > 1 ? " | ×" + e.n + (e.t2 ? " (마지막 " + fmt(e.t2) + ")" : "") : "")));
    return lines.join("\n");
  }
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
    // [우리반 제외] 호출: 보낸 교실과 같은 교실로 입장한 기기는 소리·진동·깜빡임 없이 넘어감
    if (c.scope === "others" && state.session && (sameRoom(c.room, state.session.room) || state.links.has(c.byId))) { log("우리반 제외 호출이라 이 기기는 울리지 않았습니다"); return; }
    state.activeCallId = c.id;
    showAlarm(c.room + (c.scope === "others" ? " 비상 호출 (우리반 제외)" : " 비상 호출"), c.by + "(" + c.role + ") · " + new Date(c.at || Date.now()).toLocaleTimeString("ko-KR"), c.drill);
    log((c.drill ? "훈련 " : "") + c.room + " 호출 수신");
    playSound(); startRepeat(c.id);
  }
  // 관리자 승인 없이 입장 즉시 사용(2026-12-13 교수님 결정). 학교망 제한으로 외부인을 막음.
  function setPending() {}

  // ---------- 우리 반 연결: 각자 화면에서 체크, 한쪽이 체크하면 양쪽 연결 ----------
  const esc = (t) => String(t == null ? "" : t).replace(/[&<>"']/g, (ch) => ({ "&": "&amp;", "<": "&lt;", ">": "&gt;", '"': "&quot;", "'": "&#39;" }[ch]));
  let membersKey = "";
  function renderMembers(members, links) {
    state.members = members || []; state.links = new Set(links || []);
    const key = JSON.stringify([state.members.map((m) => [m.id, m.name, m.role, m.room, m.online]), [...state.links].sort()]);
    if (key === membersKey) return; membersKey = key;
    const box = $("member-list");
    if (!state.members.length) { box.innerHTML = '<p class="hint">지금 들어와 있는 다른 분이 없습니다.</p>'; return; }
    box.innerHTML = state.members.map((m) => {
      const room = sameRoom(m.room, state.session.room);
      const on = room || state.links.has(m.id);
      return '<label class="member' + (on ? " linked" : "") + '"><input type="checkbox" data-id="' + esc(m.id) + '"' + (on ? " checked" : "") + (room ? " disabled" : "") + '>' +
        '<span class="who">' + esc(m.name) + " (" + esc(m.role) + ") · " + esc(m.room) + (m.online ? "" : ' <span class="off">연결 끊김</span>') + "</span>" +
        (room ? '<span class="tag">같은 교실 이름</span>' : on ? '<span class="tag">우리 반</span>' : "") + "</label>";
    }).join("");
  }
  $("member-list").addEventListener("change", async (e) => {
    const t = e.target; if (!t.dataset || !t.dataset.id) return;
    try {
      const r = await post("/api/link", { target: t.dataset.id, on: t.checked });
      if (!r.ok) throw new Error(r.data.error || r.status);
      renderMembers(r.data.members || state.members, r.data.links || []);
      state.mv = "";
      log(t.checked ? "우리 반으로 연결했습니다" : "우리 반 연결을 풀었습니다");
    } catch (err) { t.checked = !t.checked; log("연결 실패: " + err.message); }
  });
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

  // ---------- 학교망 직접(중계 컴퓨터) ----------
  async function post(path, body) {
    const r = await fetch(path, { method: "POST", headers: { "Content-Type": "application/json" }, body: JSON.stringify({ ...body, token: state.session && state.session.token }) });
    const data = await r.json().catch(() => ({}));
    return { ok: r.ok, status: r.status, data };
  }
  const L = {
    async join(f) {
      let r;
      try { r = await post("/api/join", { ...f, device: deviceKind() }); }
      catch (e) { addDiag("A03"); throw new Error("서버에 닿지 않습니다 · A03 (같은 학교 와이파이인지 확인)"); }
      if (!r.ok) { if (r.data.code) addDiag(r.data.code); throw new Error((r.data.error || "입장에 실패했습니다.") + (r.data.code ? " · " + r.data.code : "")); }
      return { mode: "local", ...r.data };
    },
    start() {
      // v7.4: 앞 요청이 끝나기 전에는 새 요청을 보내지 않음(요청이 쌓여 서버가 느려지고 끊김이 늘어나는 것을 막음)
      let inFlight = false;
      const poll = async () => {
        if (!state.session || inFlight) return;
        inFlight = true;
        const ac = typeof AbortController !== "undefined" ? new AbortController() : null;
        const timer = ac ? setTimeout(() => ac.abort(), 8000) : null;
        try {
          const r = await fetch("/api/state?token=" + encodeURIComponent(state.session.token) + "&mv=" + encodeURIComponent(state.mv || ""), { cache: "no-store", signal: ac ? ac.signal : undefined });
          if (r.status === 401) { addDiag("A05"); return forget("다시 입장해 주세요 · A05"); }
          if (r.status === 403) { addDiag("A02"); setStatus("학교망 밖 · A02 (휴대폰 데이터를 끄고 학교 와이파이에 연결)"); return; }
          const d = await r.json();
          setPending(false); setStatus(state.session.schoolName + " · 연결됨");
          diagUpload();
          // v7.5: 목록은 바뀌었을 때만 받음(view). 내 항목은 빼고, 연결 짝(pairs)에서 나와 이어진 사람만 고름
          if (d.view) {
            const me = String(state.session.id || "");
            const members = (d.view.members || []).filter((m) => String(m.id) !== me);
            const links = (d.view.pairs || []).map((p) => String(p).split("|")).filter((a) => a.includes(me)).map((a) => (a[0] === me ? a[1] : a[0]));
            renderMembers(members, links);
          }
          if (d.mv) state.mv = d.mv;
          if (d.call) onCall(d.call);
        } catch (e) {
          if (e && e.name === "AbortError") { addDiag("A08"); setStatus("서버 응답이 늦음, 다시 시도 중 · A08"); }
          else { addDiag("A03"); setStatus("연결 끊김, 다시 연결 중 · A03"); }
        } finally { if (timer) clearTimeout(timer); inFlight = false; }
      };
      poll(); state.pollTimer = setInterval(poll, POLL_MS);
    },
    async call(drill, scope) { const r = await post("/api/call", { drill: !!drill, scope: scope === "others" ? "others" : "all" }); if (!r.ok) throw new Error(r.data.error || r.status); state.myCalls.add(r.data.id); return r.data.id; },
    async ack(id) { const r = await post("/api/ack", { callId: id }); if (!r.ok) throw new Error(r.data.error || r.status); return r.data.ackedCount; }
  };
  const T = L;

  // 링크 나누기: 이 학교 입장 링크를 QR로(학교 와이파이에서만 열림)
  function renderShare() {
    const link = location.origin + "/?code=" + encodeURIComponent(state.session.schoolCode || "");
    $("share-link").textContent = link;
    try { const q = qrcode(0, "M"); q.addData(link); q.make(); $("share-qr").src = q.createDataURL(5, 2); } catch (e) {}
  }
  function showMain() {
    $("join-panel").classList.add("hidden");
    $("call-panel").classList.remove("hidden");
    $("settings-panel").classList.remove("hidden");
    $("class-panel").classList.remove("hidden");
    $("share-panel").classList.remove("hidden");
    renderShare();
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
      ctx(); showMain(); T.start();
      log("입장: " + s.schoolName + " " + s.room);
    } catch (e) {
      $("join-error").textContent = e.message || "입장에 실패했습니다.";
      $("join-error").classList.remove("hidden");
    } finally { $("join-btn").disabled = false; }
  }
  async function sendCall(drill, scope) {
    try { const id = await T.call(drill, scope); state.myCalls.add(id); showSent({ id, drill, acked: {} }); state.lastSeenCallId = id; log((drill ? "모의 훈련 " : "") + (scope === "others" ? "우리반 제외 " : "모두에게 ") + "호출을 보냈습니다"); }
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
  $("call-all-btn").addEventListener("click", () => sendCall(false, "all"));
  $("call-others-btn").addEventListener("click", () => sendCall(false, "others"));
  $("drill-btn").addEventListener("click", () => sendCall(true, "all"));
  $("ack-btn").addEventListener("click", ack);
  $("sent-ack").addEventListener("click", () => { if (state.sentId) state.ackedIds.add(state.sentId); hideSent(); log("보낸 호출 표시를 껐습니다"); });
  $("test-alarm").addEventListener("click", playSound);
  $("diag-btn").addEventListener("click", () => { $("diag-text").textContent = diagText(); $("diag-box").classList.toggle("hidden"); });
  $("diag-copy").addEventListener("click", async () => { try { await navigator.clipboard.writeText(diagText()); log("진단 기록을 복사했습니다"); } catch (e) { log("복사가 안 되면 글자를 길게 눌러 복사하세요"); } });
  $("leave-btn").addEventListener("click", async () => {
    if (!confirm("이 기기를 비상호출에서 내보낼까요? 다시 쓰려면 링크로 다시 입장하면 됩니다.")) return;
    try { await post("/api/leave", {}); } catch (e) {}
    forget("나갔습니다");
  });
  $("copy-link").addEventListener("click", async () => {
    try { await navigator.clipboard.writeText($("share-link").textContent); log("링크를 복사했습니다"); } catch (e) { log("복사가 안 되면 링크를 길게 눌러 복사하세요"); }
  });

  // ---------- 시작 ----------
  if (!ALLOWED) {
    // 학교망 밖(인터넷 주소, 5G 등)에서 연 경우: 입장 자체를 막음
    $("join-panel").classList.add("blocked");
    $("join-panel").innerHTML = "<h2>학교 와이파이에서만 쓸 수 있습니다</h2><p class=\"hint\">이 호출은 외부인이 들어오지 못하게 학교 안 같은 망에서만 열립니다. 휴대폰의 5G·LTE를 끄고 학교 와이파이에 연결한 뒤, 관리 컴퓨터 화면의 QR이나 선생님께 받은 링크(http://학교망 주소:8080)로 다시 들어오세요.</p>";
    addDiag("A06");
    $("join-panel").innerHTML += "<p class=\"hint\">진단 코드 A06 — 열린 주소: " + esc(location.protocol + "//" + location.host) + "</p>";
    setStatus("학교망 밖 · A06");
    return;
  }
  let saved = null;
  try { saved = JSON.parse(localStorage.getItem(KEY) || "null"); } catch (e) { saved = null; }
  if (saved) {
    state.session = saved; showMain(); T.start();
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
