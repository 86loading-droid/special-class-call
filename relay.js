// 인터넷 중계(Firebase 익명 로그인 + Realtime Database REST/실시간 스트림). 외부 라이브러리 없이 동작.
(function () {
  "use strict";
  const C = window.SCC;
  const AKEY = "scc-auth";
  let auth = null;
  try { auth = JSON.parse(localStorage.getItem(AKEY) || "null"); } catch (e) { auth = null; }
  function save() { try { localStorage.setItem(AKEY, JSON.stringify(auth)); } catch (e) {} }

  async function signUp() {
    const r = await fetch("https://identitytoolkit.googleapis.com/v1/accounts:signUp?key=" + C.apiKey, {
      method: "POST", headers: { "Content-Type": "application/json" }, body: JSON.stringify({ returnSecureToken: true })
    });
    const d = await r.json();
    if (!r.ok) throw new Error("로그인 실패: " + ((d.error && d.error.message) || r.status));
    auth = { uid: d.localId, idToken: d.idToken, refreshToken: d.refreshToken, exp: Date.now() + Number(d.expiresIn) * 1000 };
    save();
  }
  async function refresh() {
    const r = await fetch("https://securetoken.googleapis.com/v1/token?key=" + C.apiKey, {
      method: "POST", headers: { "Content-Type": "application/x-www-form-urlencoded" },
      body: "grant_type=refresh_token&refresh_token=" + encodeURIComponent(auth.refreshToken)
    });
    const d = await r.json();
    if (!r.ok) { auth = null; save(); return signUp(); }
    auth.idToken = d.id_token; auth.refreshToken = d.refresh_token; auth.exp = Date.now() + Number(d.expires_in) * 1000;
    save();
  }
  async function token() {
    if (!auth) await signUp();
    else if (Date.now() > auth.exp - 120000) await refresh();
    return auth.idToken;
  }
  function url(path, t) { return C.dbUrl + "/" + path + ".json?auth=" + encodeURIComponent(t); }

  async function req(method, path, body) {
    let t = await token();
    let r = await fetch(url(path, t), { method, headers: { "Content-Type": "application/json" }, body: body === undefined ? undefined : JSON.stringify(body) });
    if (r.status === 401 && auth) { await refresh(); t = await token(); r = await fetch(url(path, t), { method, headers: { "Content-Type": "application/json" }, body: body === undefined ? undefined : JSON.stringify(body) }); }
    const d = await r.json().catch(() => null);
    if (!r.ok) { const e = new Error((d && d.error) || ("오류 " + r.status)); e.status = r.status; throw e; }
    return d;
  }

  // 실시간 듣기: 값이 바뀔 때마다 onValue(전체 값). 끊기면 스스로 다시 연결.
  function setAt(obj, path, val) {
    const s = path.split("/").filter(Boolean);
    if (!s.length) return val;
    obj = (obj && typeof obj === "object") ? obj : {};
    let cur = obj;
    for (let i = 0; i < s.length - 1; i++) { if (!cur[s[i]] || typeof cur[s[i]] !== "object") cur[s[i]] = {}; cur = cur[s[i]]; }
    if (val === null) delete cur[s[s.length - 1]]; else cur[s[s.length - 1]] = val;
    return obj;
  }
  function listen(path, onValue, onState) {
    let es = null, closed = false, value = null, timer = null;
    async function open() {
      if (closed) return;
      try {
        const t = await token();
        es = new EventSource(url(path, t));
        es.addEventListener("open", () => onState && onState("연결됨"));
        es.addEventListener("put", (e) => { const m = JSON.parse(e.data); value = setAt(value, m.path, m.data); onValue(value === undefined ? null : value); });
        es.addEventListener("patch", (e) => { const m = JSON.parse(e.data); for (const k in (m.data || {})) value = setAt(value, (m.path === "/" ? "" : m.path) + "/" + k, m.data[k]); onValue(value); });
        es.addEventListener("cancel", () => { onValue(null, "cancel"); retry(4000); });
        es.addEventListener("auth_revoked", () => retry(500));
        es.onerror = () => { onState && onState("연결 끊김, 다시 연결 중"); retry(3000); };
      } catch (e) { onState && onState("연결 끊김, 다시 연결 중"); retry(5000); }
    }
    function retry(ms) { if (es) { es.close(); es = null; } if (closed || timer) return; timer = setTimeout(() => { timer = null; open(); }, ms); }
    open();
    // 50분마다 새 출입증으로 다시 연결
    const re = setInterval(() => { if (!closed) retry(10); }, 50 * 60 * 1000);
    return () => { closed = true; clearInterval(re); if (timer) clearTimeout(timer); if (es) es.close(); };
  }
  const TS = { ".sv": "timestamp" };
  window.Relay = { token, req, listen, TS, uid: () => auth && auth.uid, reset: () => { auth = null; save(); } };
})();
