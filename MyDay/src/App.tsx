import { FormEvent, useCallback, useEffect, useState } from "react";
import Accounts from "./components/Accounts";
import Connections from "./components/Connections";
import Finance from "./components/Finance";
import { HealthLine, ImportedItem, ImportedRow, importsFor, loadImports } from "./components/Imported";
import "./App.css";

type Kind = "event" | "workout" | "journal";
type Entry = {
  id: string;
  kind: Kind;
  title: string;
  details: string;
  starts_at: string | null;
  completed: boolean;
  created_at: string;
};
const kinds: { kind: Kind; label: string; icon: string }[] = [
  { kind: "event", label: "Events", icon: "◷" },
  { kind: "workout", label: "Workouts", icon: "↗" },
  { kind: "journal", label: "Journal", icon: "✎" },
];

function App() {
  const [token, setToken] = useState(() => sessionStorage.getItem("myday_token") ?? "");
  const [entryInput, setEntryInput] = useState("");
  const [entries, setEntries] = useState<Entry[]>([]);
  const [kind, setKind] = useState<Kind>("event");
  const [title, setTitle] = useState("");
  const [details, setDetails] = useState("");
  const [startsAt, setStartsAt] = useState("");
  const [error, setError] = useState("");
  const [busy, setBusy] = useState(false);
  const [imports, setImports] = useState<ImportedItem[]>([]);
  const [refreshKey, setRefreshKey] = useState(0);

  const load = useCallback(async () => {
    if (!token) return;
    try {
      const response = await fetch("/api/v1/entries", { headers: { Authorization: `Bearer ${token}` } });
      if (!response.ok) throw new Error(response.status === 401 ? "Invalid access token" : "Could not load entries");
      const first = await response.json() as Entry[];
      const all = [...first];
      let page = first;
      while (page.length === 100) {
        const next = await fetch(`/api/v1/entries?limit=100&offset=${all.length}`, { headers: { Authorization: `Bearer ${token}` } });
        if (!next.ok) throw new Error("Could not load more entries");
        page = await next.json() as Entry[];
        all.push(...page);
      }
      setEntries(all);
      setError("");
      setImports(await loadImports(token));
    } catch (e) {
      setError(e instanceof Error ? e.message : "Could not load entries");
    }
  }, [token]);

  useEffect(() => {
    void load();
    if (!token) return;
    const refreshWhenVisible = () => { if (document.visibilityState === "visible") void load(); };
    document.addEventListener("visibilitychange", refreshWhenVisible);
    const interval = window.setInterval(refreshWhenVisible, 30_000);
    return () => {
      document.removeEventListener("visibilitychange", refreshWhenVisible);
      window.clearInterval(interval);
    };
  }, [load, token]);

  function unlock(event: FormEvent) {
    event.preventDefault();
    const value = entryInput.trim();
    if (!value) return;
    sessionStorage.setItem("myday_token", value);
    setToken(value);
    setEntryInput("");
  }

  async function addEntry(event: FormEvent) {
    event.preventDefault();
    setBusy(true);
    try {
      const response = await fetch("/api/v1/entries", {
        method: "POST",
        headers: { "Content-Type": "application/json", Authorization: `Bearer ${token}` },
        body: JSON.stringify({ kind, title: title.trim(), details: details.trim(), starts_at: startsAt ? new Date(startsAt).toISOString() : null }),
      });
      if (!response.ok) throw new Error(response.status === 401 ? "Adding entries requires the write token" : "Could not save entry");
      setTitle(""); setDetails(""); setStartsAt("");
      await load();
    } catch (e) {
      setError(e instanceof Error ? e.message : "Could not save entry");
    } finally {
      setBusy(false);
    }
  }

  const today = new Intl.DateTimeFormat(undefined, { weekday: "long", month: "long", day: "numeric" }).format(new Date());
  return (
    <main className="shell">
      <header className="topbar">
        <div className="brand"><span className="brand-mark">✳</span> MyDay <span className="tagline">your day, at a glance</span></div>
        {token && <div className="row"><button className="plain-button" onClick={() => { void load(); setRefreshKey(k => k + 1); }}>Refresh</button><button className="plain-button" onClick={() => { sessionStorage.removeItem("myday_token"); setToken(""); setEntries([]); setImports([]); setError(""); }}>Lock</button></div>}
      </header>
      <section className="hero"><div className="eyebrow">PERSONAL DASHBOARD</div><h1>Make today count<span className="accent">.</span></h1><p>{today}</p></section>
      {!token ? (
        <section className="unlock card"><h2>Welcome to MyDay</h2><p>Enter your access token to view your private day.</p>
          <form onSubmit={unlock} className="row"><input type="password" autoComplete="off" value={entryInput} onChange={e => setEntryInput(e.target.value)} placeholder="Access token" aria-label="Access token" required /><button type="submit">Open MyDay</button></form>
          <small>Your token stays in this browser tab/session. Never put it in a URL.</small>
        </section>
      ) : (
        <>
          {error && <div className="error" role="alert">{error}</div>}
          <section className="grid" aria-label="Your day">
            {kinds.map(({ kind: entryKind, label, icon }) => (
              <article className={`card ${entryKind}`} key={entryKind}>
                <div className="card-head"><span className="icon" aria-hidden="true">{icon}</span><h2>{label}</h2><span className="count">{entries.filter(e => e.kind === entryKind).length + importsFor(entryKind, imports).length}</span></div>
                <div className="card-body">
                  {entryKind === "workout" && <HealthLine items={imports} />}
                  {importsFor(entryKind, imports).map(i => <ImportedRow item={i} key={`${i.source}|${i.external_id}`} />)}
                  {entries.filter(e => e.kind === entryKind).length === 0 ? importsFor(entryKind, imports).length > 0 ? null : <p className="empty">Nothing here yet. Add your first {entryKind} below.</p> :
                    entries.filter(e => e.kind === entryKind).map(e => <div className="entry" key={e.id}>
                      <strong>{e.title}</strong>{e.starts_at && <time dateTime={e.starts_at}>{new Date(e.starts_at).toLocaleString()}</time>}
                      {e.details && <p>{e.details}</p>}{e.completed && <span className="done">Completed</span>}
                    </div>)}
                </div>
              </article>
            ))}
          </section>
          <Finance token={token} refreshKey={refreshKey} />
          <Accounts token={token} refreshKey={refreshKey} />
          <section className="card add-card"><div><div className="eyebrow">CAPTURE THE MOMENT</div><h2>Add to your day</h2><p>Events, workouts, and notes—all in one place.</p></div>
            <form onSubmit={addEntry} className="add-form">
              <label>Type<select value={kind} onChange={e => setKind(e.target.value as Kind)}><option value="event">Event</option><option value="workout">Workout</option><option value="journal">Journal</option></select></label>
              <label>Title<input maxLength={200} value={title} onChange={e => setTitle(e.target.value)} placeholder="What’s on your mind?" required /></label>
              {kind !== "journal" && <label>When<input type="datetime-local" value={startsAt} onChange={e => setStartsAt(e.target.value)} /></label>}
              <label className="wide">Details<textarea maxLength={10000} value={details} onChange={e => setDetails(e.target.value)} placeholder="A little more context…" rows={3} /></label>
              <button type="submit" disabled={busy}>{busy ? "Saving…" : "Add entry"}</button>
            </form>
          </section>
        </>
      )}
      {token && <Connections token={token} refreshKey={refreshKey} onChange={() => { void load(); setRefreshKey(k => k + 1); }} />}
      <footer>MyDay · Your private space</footer>
    </main>
  );
}

export default App;
