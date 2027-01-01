import { FormEvent, useCallback, useEffect, useState, useRef } from "react";
import Accounts from "./components/Accounts";
import Connections from "./components/Connections";
import Finance from "./components/Finance";
import { HealthLine, ImportedItem, ImportedRow, importsFor, loadImports } from "./components/Imported";
import SignIn, { PasswordForm } from "./components/SignIn";
import ThemePicker from "./components/ThemePicker";
import MuscleMap from "./components/MuscleMap";
import WorkoutForm from "./components/WorkoutForm";
import { Exercise, summary } from "./workouts";
import { send, SIGNED_OUT } from "./api";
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
  exercises?: Exercise[];
};
const kinds: { kind: Kind; label: string; icon: string }[] = [
  { kind: "event", label: "Events", icon: "◷" },
  { kind: "workout", label: "Workouts", icon: "↗" },
  { kind: "journal", label: "Journal", icon: "✎" },
];

function App() {
  const [auth, setAuth] = useState<"checking" | "setup" | "out" | "in" | "offline">("checking");
  const signedIn = auth === "in";
  const [entries, setEntries] = useState<Entry[]>([]);
  const [kind, setKind] = useState<Kind>("event");
  const [title, setTitle] = useState("");
  const [details, setDetails] = useState("");
  const [startsAt, setStartsAt] = useState("");
  const [error, setError] = useState("");
  const [busy, setBusy] = useState(false);
  const [imports, setImports] = useState<ImportedItem[]>([]);
  const [editing, setEditing] = useState<Entry | null>(null);
  const addCard = useRef<HTMLElement>(null);
  const [logging, setLogging] = useState<Entry | "new" | null>(null);
  const [refreshKey, setRefreshKey] = useState(0);

  const load = useCallback(async () => {
    if (!signedIn) return;
    try {
      const response = await send("/api/v1/entries");
      if (!response.ok) throw new Error("Could not load entries");
      const first = await response.json() as Entry[];
      const all = [...first];
      let page = first;
      while (page.length === 100) {
        const next = await send(`/api/v1/entries?limit=100&offset=${all.length}`);
        if (!next.ok) throw new Error("Could not load more entries");
        page = await next.json() as Entry[];
        all.push(...page);
      }
      setEntries(all);
      setError("");
      setImports(await loadImports());
    } catch (e) {
      setError(e instanceof Error ? e.message : "Could not load entries");
    }
  }, [signedIn]);

  const checkSession = useCallback(async () => {
    try {
      const response = await fetch("/api/v1/auth/session");
      if (!response.ok) throw new Error();
      const session = await response.json() as { username: string | null; setup_required: boolean };
      setAuth(session.username ? "in" : session.setup_required ? "setup" : "out");
    } catch {
      setAuth("offline");
    }
  }, []);

  useEffect(() => {
    sessionStorage.removeItem("myday_token"); // Left over from before accounts existed.
    void checkSession();
    const signedOut = () => { setAuth("out"); setLogging(null); stopEditing(); setEntries([]); setImports([]); setError(""); };
    window.addEventListener(SIGNED_OUT, signedOut);
    return () => window.removeEventListener(SIGNED_OUT, signedOut);
  }, [checkSession]);

  function stopEditing() {
    setEditing(null); setTitle(""); setDetails(""); setStartsAt("");
  }

  function editEntry(entry: Entry) {
    if (entry.kind === "workout") { setLogging(entry); return; }
    setEditing(entry); setKind(entry.kind); setTitle(entry.title); setDetails(entry.details);
    const date = entry.starts_at && new Date(entry.starts_at);
    setStartsAt(date ? new Date(date.getTime() - date.getTimezoneOffset() * 60_000).toISOString().slice(0, 16) : "");
    addCard.current?.scrollIntoView({ behavior: "smooth", block: "center" });
  }

  async function removeEntry(entry: Entry) {
    if (!window.confirm(`Delete "${entry.title}"?`)) return;
    try {
      const response = await send(`/api/v1/entries/${entry.id}`, "DELETE");
      if (!response.ok && response.status !== 404) throw new Error();
      if (logging !== "new" && logging?.id === entry.id) setLogging(null);
      if (editing?.id === entry.id) stopEditing();
      await load();
    } catch {
      setError(`Could not delete "${entry.title}"`);
    }
  }

  async function signOut() {
    try {
      const response = await send("/api/v1/auth/logout", "POST");
      if (!response.ok && response.status !== 401) throw new Error();
      window.dispatchEvent(new Event(SIGNED_OUT));
    } catch {
      setError("Could not sign out. Check your connection and try again.");
    }
  }

  useEffect(() => {
    void load();
    if (!signedIn) return;
    const refreshWhenVisible = () => { if (document.visibilityState === "visible") void load(); };
    document.addEventListener("visibilitychange", refreshWhenVisible);
    const interval = window.setInterval(refreshWhenVisible, 30_000);
    return () => {
      document.removeEventListener("visibilitychange", refreshWhenVisible);
      window.clearInterval(interval);
    };
  }, [load, signedIn]);

  async function addEntry(event: FormEvent) {
    event.preventDefault();
    setBusy(true);
    try {
      const body = { title: title.trim(), details: details.trim(), starts_at: startsAt ? new Date(startsAt).toISOString() : null };
      const response = editing ? await send(`/api/v1/entries/${editing.id}`, "PATCH", body) : await send("/api/v1/entries", "POST", { ...body, kind });
      if (!response.ok) throw new Error("Could not save entry");
      stopEditing();
      await load();
    } catch (e) {
      setError(e instanceof Error ? e.message : "Could not save entry");
    } finally {
      setBusy(false);
    }
  }

  const entryRow = (e: Entry) => (
    <div className="entry" key={e.id}>
      <strong>{e.title}</strong>{e.starts_at && <time dateTime={e.starts_at}>{new Date(e.starts_at).toLocaleString()}</time>}
      {e.details && <p>{e.details}</p>}{e.completed && <span className="done">Completed</span>}
      {e.exercises && e.exercises.length > 0 && <ul className="sets">{e.exercises.map((x, n) => <li key={n}><b>{x.name}</b> {summary(x)}</li>)}</ul>}
      <div className="entry-actions"><button className="plain-button" aria-label={`Edit ${e.title}`} onClick={() => editEntry(e)}>Edit</button><button className="plain-button" aria-label={`Delete ${e.title}`} onClick={() => void removeEntry(e)}>Delete</button></div>
    </div>
  );

  /** Calendar and MyDay events share one list: upcoming soonest first, then undated, then past. */
  function rowsFor(entryKind: Kind) {
    const own = entries.filter(e => e.kind === entryKind).map(e => ({ at: e.starts_at, node: entryRow(e) }));
    const imported = importsFor(entryKind, imports).map(i => ({ at: i.starts_at ?? `${i.day}T00:00:00`, node: <ImportedRow item={i} key={`${i.source}|${i.external_id}`} /> }));
    if (entryKind !== "event") return [...imported, ...own].map(r => r.node);
    const midnight = new Date().setHours(0, 0, 0, 0);
    const time = (r: { at: string | null }) => r.at ? new Date(r.at).getTime() : null;
    const all = [...own, ...imported].sort((a, b) => (time(a) ?? 0) - (time(b) ?? 0));
    const upcoming = all.filter(r => (time(r) ?? -1) >= midnight), undated = all.filter(r => time(r) === null);
    const past = all.filter(r => { const t = time(r); return t !== null && t < midnight; }).reverse();
    return [...upcoming, ...undated, ...past].map(r => r.node);
  }

  const today = new Intl.DateTimeFormat(undefined, { weekday: "long", month: "long", day: "numeric" }).format(new Date());
  return (
    <main className="shell">
      <header className="topbar">
        <div className="brand"><span className="brand-mark">✳</span> MyDay <span className="tagline">your day, at a glance</span></div>
        {signedIn && <div className="row"><button className="plain-button" onClick={() => { void load(); setRefreshKey(k => k + 1); }}>Refresh</button><button className="plain-button" onClick={() => void signOut()}>Sign out</button></div>}
      </header>
      <section className="hero"><div className="eyebrow">PERSONAL DASHBOARD</div><h1>Make today count<span className="accent">.</span></h1><p>{today}</p></section>
      {!signedIn ? (
        auth === "checking" ? <p className="empty">Loading…</p>
          : auth === "offline" ? <div className="error" role="alert">Could not reach MyDay. <button className="plain-button" onClick={() => void checkSession()}>Try again</button></div>
          : <SignIn key={auth} setup={auth === "setup"} onDone={() => void checkSession()} />
      ) : (
        <>
          {error && <div className="error" role="alert">{error}</div>}
          <section className="grid" aria-label="Your day">
            {kinds.map(({ kind: entryKind, label, icon }) => (
              <article className={`card ${entryKind}`} key={entryKind}>
                <div className="card-head"><span className="icon" aria-hidden="true">{icon}</span><h2>{label}</h2><span className="count">{entries.filter(e => e.kind === entryKind).length + importsFor(entryKind, imports).length}</span>{entryKind === "workout" && <button className="plain-button push" onClick={() => setLogging("new")}>Log workout</button>}</div>
                <div className="card-body">
                  {entryKind === "workout" && <HealthLine items={imports} />}
                  {importsFor(entryKind, imports).length + entries.filter(e => e.kind === entryKind).length === 0
                    && <p className="empty">Nothing here yet. {entryKind === "workout" ? "Log your first workout." : `Add your first ${entryKind} below.`}</p>}
                  {rowsFor(entryKind)}
                </div>
              </article>
            ))}
          </section>
          {logging && <WorkoutForm key={logging === "new" ? "new" : logging.id} workout={logging === "new" ? null : logging} history={entries.filter(e => e.kind === "workout")} onClose={() => setLogging(null)} onSaved={() => { setLogging(null); void load(); }} />}
          <MuscleMap changed={entries} refreshKey={refreshKey} />
          <Finance refreshKey={refreshKey} />
          <Accounts refreshKey={refreshKey} />
          <section className="card add-card" ref={addCard}><div><div className="eyebrow">CAPTURE THE MOMENT</div><h2>{editing ? `Edit ${editing.kind}` : "Add to your day"}</h2><p>Events and journal notes, all in one place.</p></div>
            <form onSubmit={addEntry} className="add-form">
              <label>Type<select value={kind} disabled={editing !== null} onChange={e => setKind(e.target.value as Kind)}><option value="event">Event</option><option value="journal">Journal</option></select></label>
              <label>Title<input maxLength={200} value={title} onChange={e => setTitle(e.target.value)} placeholder="What’s on your mind?" required /></label>
              {kind !== "journal" && <label>When (needed to reach your calendar)<input type="datetime-local" value={startsAt} onChange={e => setStartsAt(e.target.value)} /></label>}
              <label className="wide">Details<textarea maxLength={10000} value={details} onChange={e => setDetails(e.target.value)} placeholder="A little more context…" rows={3} /></label>
              <button type="submit" disabled={busy}>{busy ? "Saving…" : editing ? "Save changes" : "Add entry"}</button>
              {editing && <button type="button" className="plain-button" onClick={stopEditing}>Cancel</button>}
            </form>
          </section>
        </>
      )}
      {signedIn && <Connections refreshKey={refreshKey} onChange={() => { void load(); setRefreshKey(k => k + 1); }} />}
      {signedIn && <ThemePicker />}
      {signedIn && <PasswordForm />}
      <footer>MyDay · Your private space</footer>
    </main>
  );
}

export default App;
