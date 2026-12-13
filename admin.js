(function () {
  "use strict";
  // 관리 화면. 인터넷 중계(https, 주소 끝 #c=학교코드&k=관리열쇠) 또는 학교망 직접(중계 컴퓨터 localhost) 두 방식.
  const $ = (id) => document.getElementById(id);
  const esc = (t) => String(t == null ? "" : t).replace(/[&<>"']/g, (c) => ({ "&": "&amp;", "<": "&lt;", ">": "&gt;", '"': "&quot;", "'": "&#39;" }[c]));
  const RELAY = location.protocol === "https:" && !!window.Relay;
  let lastLinksKey = "", lastCallId = "", audioCtx = null, ringTimer = null;

  async function post(path, body) {
    const r = await fetch(path, { method: "POST", headers: { "Content-Type": "application/json" }, body: JSON.stringify(body || {}) });
    return r.json().catch(() => ({}));
  }
  function ago(now, t) { const s = Math.max(0, Math.round((now - t) / 1000)); return s < 60 ? s + "초 전" : s < 3600 ? Math.round(s / 60) + "분 전" : Math.round(s / 3600) + "시간 전"; }
  function qrImg(text) { try { const q = qrcode(0, "M"); q.addData(text); q.make(); return q.createDataURL(6, 2); } catch (e) { return ""; } }
  function beep() {
    try {
      if (!audioCtx) audioCtx = new (window.AudioContext || window.webkitAudioContext)();
      const c = audioCtx, t = c.currentTime;
      for (let i = 0; i < 3; i++) {
        const o = c.createOscillator(), g = c.createGain(); o.type = "square"; o.frequency.value = 880;
        g.gain.setValueAtTime(0, t + i * 0.5); g.gain.linearRampToValueAtTime(0.25, t + i * 0.5 + 0.01); g.gain.linearRampToValueAtTime(0, t + i * 0.5 + 0.35);
        o.connect(g).connect(c.destination); o.start(t + i * 0.5); o.stop(t + i * 0.5 + 0.4);
      }
    } catch (e) {}
  }
  document.addEventListener("pointerdown", () => { try { if (!audioCtx) audioCtx = new (window.AudioContext || window.webkitAudioContext)(); audioCtx.resume(); } catch (e) {} }, { once: true });

  // ---------- 자료 가져오기와 동작: 두 방식 ----------
  let A; // { live: 연결됨으로 보는 시간(ms), act(name, arg) }
  let render = () => {};
  if (RELAY) {
    const h = new URLSearchParams(location.hash.slice(1));
    let code = (h.get("c") || "").toUpperCase(), key = h.get("k") || "";
    try { if (!code) { const s = JSON.parse(localStorage.getItem("scc-admin") || "{}"); code = s.c || ""; key = s.k || ""; } else localStorage.setItem("scc-admin", JSON.stringify({ c: code, k: key })); } catch (e) {}
    const D = { school: null, members: {}, call: null };
    const build = () => ({
      now: Date.now(), approval: !D.school || D.school.approval !== false,
      schools: D.school ? [{ name: D.school.name, code }] : [],
      links: [{ kind: "인터넷", url: window.SCC.siteUrl + "?c=" + code }],
      devices: Object.entries(D.members || {}).map(([uid, m]) => ({ token: uid, name: m.name, role: m.role, room: m.room, device: m.device, ip: "인터넷", schoolCode: code, schoolName: D.school ? D.school.name : "", approved: m.approved === true, joinedAt: m.joinedAt || 0, lastSeen: m.lastSeen || 0 })),
      calls: D.call && D.call.id && Date.now() - (D.call.at || 0) < window.SCC.callTtlMs ? [{ schoolCode: code, ...D.call, acked: Object.values(D.call.acked || {}) }] : []
    });
    A = {
      live: 75000,
      act: async (name, arg) => {
        const m = "scc/members/" + code + "/";
        if (name === "approve") await Relay.req("PATCH", m + arg.token, { approved: true });
        if (name === "remove") await Relay.req("DELETE", m + arg.token);
        if (name === "approval") await Relay.req("PATCH", "scc/schools/" + code, { approval: !!arg.on });
        if (name === "call") await Relay.req("PUT", "scc/calls/" + code, { id: Math.random().toString(36).slice(2, 14), room: arg.room, by: "관리 컴퓨터", role: "관리", at: Relay.TS, drill: !!arg.drill });
        if (name === "end") await Relay.req("DELETE", "scc/calls/" + code);
      }
    };
    (async () => {
      if (!code || !key) { $("status").textContent = "관리 주소가 올바르지 않습니다. 바탕화면의 [비상호출 관리 화면]으로 여세요."; return; }
      try {
        await Relay.token();
        await Relay.req("PUT", "scc/admins/" + code + "/" + Relay.uid(), key);
      } catch (e) { $("status").textContent = "관리 권한 확인 실패 — 인터넷 연결을 확인하세요 (" + e.message + ")"; return; }
      const st = (t) => { $("status").textContent = "인터넷 중계 · " + t; };
      Relay.listen("scc/schools/" + code, (v) => { D.school = v; render(build()); }, st);
      Relay.listen("scc/members/" + code, (v) => { D.members = v || {}; render(build()); });
      Relay.listen("scc/calls/" + code, (v) => { D.call = v; render(build()); });
      setInterval(() => render(build()), 5000);
    })();
  } else {
    A = {
      live: 10000,
      act: async (name, arg) => {
        const map = { approve: "/api/admin/approve", remove: "/api/admin/remove", approval: "/api/admin/approval", call: "/api/admin/call", end: "/api/admin/end" };
        await post(map[name], arg);
      }
    };
    const load = async () => {
      try {
        const r = await fetch("/api/admin/state", { cache: "no-store" });
        if (!r.ok) { $("status").textContent = "관리 화면은 중계 컴퓨터에서만 열립니다"; return; }
        const d = await r.json();
        d.links = d.links.map((l) => d.schools.map((s) => ({ kind: l.kind, url: "http://" + l.ip + ":" + d.port + "/?code=" + encodeURIComponent(s.code), school: s.name }))).flat();
        $("status").textContent = "학교망 직접 · 서버 켜짐 · " + new Date(d.now).toLocaleTimeString("ko-KR");
        render(d);
      } catch (e) { $("status").textContent = "서버 꺼짐 — 바탕화면의 [비상호출 서버 시작]을 실행하세요"; }
    };
    load(); setInterval(load, 2000);
  }
  const act = (n, a) => A.act(n, a).catch((e) => alert("처리하지 못했습니다: " + e.message));

  // ---------- 그리기 ----------
  function renderLinks(d) {
    const key = JSON.stringify([d.schools, d.links]);
    if (key === lastLinksKey) return; lastLinksKey = key;
    const box = $("links"); box.innerHTML = "";
    if (!d.schools.length) { box.innerHTML = '<p class="small">학교 정보를 불러오는 중이거나 등록된 학교가 없습니다.</p>'; return; }
    const links = d.links.slice().sort((a, b) => (a.kind === "유선" ? 1 : 0) - (b.kind === "유선" ? 1 : 0));
    links.forEach((l) => {
      const name = l.school || d.schools[0].name;
      const forWhat = l.kind === "인터넷" ? "휴대폰·태블릿·컴퓨터 모두(어느 와이파이·데이터든)" : l.kind === "와이파이" ? "휴대폰·태블릿·컴퓨터(같은 와이파이)" : "컴퓨터(유선)";
      const div = document.createElement("div"); div.className = "qr-box";
      div.innerHTML = '<div><b>' + esc(name) + '</b> <span class="tag ' + (l.kind === "유선" ? "" : "wifi") + '">' + esc(forWhat) + '</span></div>' +
        '<img alt="접속 QR" src="' + qrImg(l.url) + '"><div class="url">' + esc(l.url) + '</div><button class="secondary" type="button">주소 복사</button>';
      div.querySelector("button").addEventListener("click", () => {
        (navigator.clipboard ? navigator.clipboard.writeText(l.url) : Promise.reject()).then(() => { div.querySelector("button").textContent = "복사됨"; }, () => { prompt("이 주소를 복사하세요", l.url); });
      });
      box.appendChild(div);
    });
  }
  function renderCalls(d) {
    const box = $("calls");
    if (!d.calls.length) {
      box.innerHTML = '<p class="small">진행 중인 호출이 없습니다.</p>';
      document.body.classList.remove("flash-bg"); if (ringTimer) { clearInterval(ringTimer); ringTimer = null; } lastCallId = "";
    } else {
      box.innerHTML = "";
      d.calls.forEach((c) => {
        const sname = (d.schools.find((s) => s.code === c.schoolCode) || {}).name || c.schoolCode;
        const div = document.createElement("div"); div.className = "call-live";
        div.innerHTML = '<b>' + (c.drill ? "[훈련] " : "") + esc(c.room) + ' 호출</b> · ' + esc(sname) + ' · ' + esc(c.by) + '(' + esc(c.role) + ') · ' + new Date(c.at).toLocaleTimeString("ko-KR") +
          '<br>확인한 사람 ' + c.acked.length + '명' + (c.acked.length ? ': ' + c.acked.map(esc).join(", ") : '') +
          '<div class="row-btns" style="margin-top:8px"><button class="secondary" type="button">호출 끝내기</button></div>';
        div.querySelector("button").addEventListener("click", () => act("end", { schoolCode: c.schoolCode }));
        box.appendChild(div);
      });
      const top = d.calls[0];
      if (top.id !== lastCallId) { lastCallId = top.id; beep(); if (!ringTimer) ringTimer = setInterval(beep, 4000); }
      document.body.classList.toggle("flash-bg", d.calls.some((c) => !c.drill));
    }
    const btns = $("call-btns"); btns.innerHTML = "";
    d.schools.forEach((s) => {
      const b = document.createElement("button"); b.type = "button"; b.className = "secondary"; b.textContent = s.name + " 모의 훈련 호출 보내기";
      b.addEventListener("click", () => act("call", { schoolCode: s.code, drill: true, room: "관리 컴퓨터(훈련)" }));
      btns.appendChild(b);
    });
  }
  function deviceRow(d, x, withApprove) {
    const live = d.now - x.lastSeen < A.live;
    const tr = document.createElement("tr");
    tr.innerHTML = "<td>" + esc(x.name) + "</td><td>" + esc(x.role) + "</td><td>" + esc(x.room) + "</td><td>" + esc(x.device) + "</td><td>" + esc(x.schoolName) + "</td><td>" + esc(x.ip) +
      "</td><td class='" + (live ? "on" : "off") + "'>" + (live ? "연결됨" : "끊김 · " + ago(d.now, x.lastSeen)) + "</td><td class='row-btns'></td>";
    const cell = tr.lastChild;
    if (withApprove) { const ok = document.createElement("button"); ok.type = "button"; ok.className = "primary"; ok.textContent = "승인"; ok.addEventListener("click", () => act("approve", { token: x.token })); cell.appendChild(ok); }
    const rm = document.createElement("button"); rm.type = "button"; rm.className = "secondary"; rm.textContent = withApprove ? "거절" : "내보내기";
    rm.addEventListener("click", () => { if (withApprove || confirm(x.name + " (" + x.device + ") 기기를 내보낼까요? 다시 쓰려면 새로 입장해야 합니다.")) act("remove", { token: x.token }); });
    cell.appendChild(rm);
    return tr;
  }
  function table(d, rows, withApprove) {
    const t = document.createElement("table");
    t.innerHTML = "<thead><tr><th>이름</th><th>역할</th><th>교실</th><th>기기</th><th>학교</th><th>주소</th><th>상태</th><th></th></tr></thead>";
    const tb = document.createElement("tbody"); rows.forEach((x) => tb.appendChild(deviceRow(d, x, withApprove))); t.appendChild(tb); return t;
  }
  let lastDevKey = "";
  function renderDevices(d) {
    // 같은 내용이면 다시 그리지 않음(누르려던 단추가 바뀌어 클릭이 사라지는 것 방지). 연결 상태 글자는 15초마다 갱신
    const k = JSON.stringify([d.approval, d.devices.map((x) => [x.token, x.name, x.role, x.room, x.device, x.approved, d.now - x.lastSeen < A.live])]) + Math.floor(d.now / 15000);
    if (k === lastDevKey) return; lastDevKey = k;
    $("approval").checked = d.approval;
    const pend = d.devices.filter((x) => !x.approved).sort((a, b) => b.joinedAt - a.joinedAt);
    const ok = d.devices.filter((x) => x.approved).sort((a, b) => b.lastSeen - a.lastSeen);
    const pb = $("pending"); pb.innerHTML = "";
    if (pend.length) pb.appendChild(table(d, pend, true)); else pb.innerHTML = '<p class="small">승인을 기다리는 기기가 없습니다.</p>';
    const db = $("devices"); db.innerHTML = "";
    if (ok.length) {
      const live = ok.filter((x) => d.now - x.lastSeen < A.live).length;
      const p = document.createElement("p"); p.className = "small"; p.textContent = "모두 " + ok.length + "대 · 지금 연결됨 " + live + "대"; db.appendChild(p);
      db.appendChild(table(d, ok, false));
    } else db.innerHTML = '<p class="small">아직 입장한 기기가 없습니다.</p>';
  }
  render = (d) => { renderLinks(d); renderCalls(d); renderDevices(d); };
  $("approval").addEventListener("change", (e) => act("approval", { on: e.target.checked }));
})();
