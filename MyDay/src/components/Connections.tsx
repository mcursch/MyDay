import { useCallback, useEffect, useState } from "react";

type Connection = { provider: string; title: string; configured: boolean; connected: boolean; last_sync: string | null; error: string | null };

function Connections({ token, refreshKey, onChange }: { token: string; refreshKey: number; onChange: () => void }) {
  const [items, setItems] = useState<Connection[]>([]);
  const [busy, setBusy] = useState("");
  const [error, setError] = useState("");

  const request = useCallback(async (path: string, method = "GET") => {
    const response = await fetch(`/api/v1/connections${path}`, { method, headers: { Authorization: `Bearer ${token}` } });
    if (response.status === 401) throw new Error("Changing connections requires the write token");
    const body = response.status === 204 ? null : await response.json();
    if (!response.ok) throw new Error(typeof body?.detail === "string" ? body.detail : "Request failed");
    return body;
  }, [token]);

  const load = useCallback(async () => {
    try { setItems(await request("")); } catch (e) { setError(e instanceof Error ? e.message : "Could not load connections"); }
  }, [request]);
  useEffect(() => { void load(); }, [load, refreshKey]);

  async function act(item: Connection, path: string, method: string) {
    // Opened before waiting, otherwise browsers block it as a pop-up.
    const page = path === "/start" ? window.open("", "_blank") : null;
    setBusy(item.provider);
    setError("");
    try {
      const body = await request(`/${item.provider}${path}`, method);
      if (path === "/start") {
        if (page) { page.opener = null; page.location.href = body.url; } else window.location.href = body.url;
      }
    } catch (e) {
      page?.close();
      setError(e instanceof Error ? e.message : "Request failed");
    } finally {
      setBusy("");
      await load();
      onChange();
    }
  }

  return (
    <section className="card finance" aria-label="Connected apps">
      <div className="card-head"><span className="icon" aria-hidden="true">⇄</span><h2>Connected apps</h2></div>
      {error && <div className="error" role="alert">{error}</div>}
      <div className="card-body">
        {items.map(i => (
          <div className="entry expense" key={i.provider}>
            <div><strong>{i.title}</strong><p>{!i.configured ? "Needs developer keys on the server" : !i.connected ? "Not connected"
              : i.error ?? (i.last_sync ? `Synced ${new Date(i.last_sync).toLocaleString()}` : "Finish signing in, then sync")}</p></div>
            {i.configured && <button className="plain-button" disabled={busy !== ""} onClick={() => void act(i, "/start", "POST")}>{!i.connected ? "Connect" : i.provider === "oura" ? "Reconnect" : "Add account"}</button>}
            {i.connected && <button className="plain-button" disabled={busy !== ""} onClick={() => void act(i, "/sync", "POST")}>{busy === i.provider ? "Working…" : "Sync"}</button>}
            {i.connected && <button className="plain-button" disabled={busy !== ""} onClick={() => { if (window.confirm(`Disconnect ${i.title} and delete its data from MyDay?`)) void act(i, "", "DELETE"); }}>Disconnect</button>}
          </div>
        ))}
        <p className="empty">Apple Health and Calendar are turned on in the iPhone app. Imported data is not shared with Claude.</p>
      </div>
    </section>
  );
}

export default Connections;
