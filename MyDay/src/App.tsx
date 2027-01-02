import { FormEvent, useCallback, useEffect, useState, useRef } from "react";
import Accounts from "./components/Accounts";
import Connections from "./components/Connections";
import Habits from "./components/Habits";
import ProgressGrid from "./components/ProgressGrid";
import Hero from "./components/Hero";
import Water from "./components/Water";
import { useHabits } from "./habits";
import Finance from "./components/Finance";
import { HealthLine, ImportedItem, ImportedRow, importsFor, loadImports } from "./components/Imported";
import SignIn, { PasswordForm } from "./components/SignIn";
import EventsPanel, { EventRow } from "./components/EventsPanel";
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
  const [name, setName] = useState("");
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

  const habits = useHabits(signedIn, refreshKey);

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
      setName(session.username ?? "");
      setAuth(session.username ? "in" : session.setup_required ? "setup" : "out");
    } catch {
      setAuth("offline");
    }
  }, []);

  useEffect(() => {
    sessionStorage.removeItem("myday_token"); // Left over from before accounts existed.
    void checkSession();
    const signedOut = () => { setAuth("out"); setName(""); setLogging(null); stopEditing(); setEntries([]); setImports([]); setError(""); };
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

  const own = (entryKind: Kind) => entries.filter(e => e.kind === entryKind);
  const eventRows: EventRow[] = [
    ...own("event").map(e => ({ key: e.id, start: e.starts_at ? new Date(e.starts_at) : null, end: null, series: null, node: entryRow(e) })),
    ...importsFor("event", imports).map(i => ({ key: `${i.source}|${i.external_id}`, start: new Date(i.starts_at ?? `${i.day}T00:00:00`), end: i.ends_at ? new Date(i.ends_at) : null, series: `${i.source}|${i.external_id.split("|")[0]}`, node: <ImportedRow item={i} /> })),
  ];

  return (
    <main className="shell">
      <header className="topbar">
        <div className="brand"><span className="brand-mark">✳</span> MyDay <span className="tagline">your day, at a glance</span></div>
        {signedIn && <div className="row"><button className="plain-button" onClick={() => { void load(); setRefreshKey(k => k + 1); }}>Refresh</button><button className="plain-button" onClick={() => void signOut()}>Sign out</button></div>}
      </header>
      <Hero name={name} state={habits} />
      {!signedIn ? (
        auth === "checking" ? <p className="empty">Loading…</p>
          : auth === "offline" ? <div className="error" role="alert">Could not reach MyDay. <button className="plain-button" onClick={() => void checkSession()}>Try again</button></div>
          : <SignIn key={auth} setup={auth === "setup"} onDone={() => void checkSession()} />
      ) : (
        <>
          {error && <div className="error" role="alert">{error}</div>}
          <div className="today"><Habits state={habits} /><Water state={habits} /></div>
          <ProgressGrid state={habits} />
          <section className="grid" aria-label="Your day">
            {kinds.map(({ kind: entryKind, label, icon }) => (
              <article className={`card ${entryKind}`} key={entryKind}>
                <div className="card-head"><span className="icon" aria-hidden="true">{icon}</span><h2>{label}</h2>{entryKind !== "event" && <span className="count">{own(entryKind).length + importsFor(entryKind, imports).length}</span>}{entryKind === "workout" && <button className="plain-button push" onClick={() => setLogging("new")}>Log workout</button>}{entryKind === "workout" && <button className="plain-button" onClick={() => document.getElementById("max-lifts")?.scrollIntoView({ behavior: "smooth" })}>Set a max</button>}</div>
                <div className="card-body">
                  {entryKind === "workout" && <HealthLine items={imports} />}
                  {entryKind === "event" ? <EventsPanel rows={eventRows} /> : <>
                    {importsFor(entryKind, imports).length + own(entryKind).length === 0 && <p className="empty">Nothing here yet. {entryKind === "workout" ? "Log your first workout." : "Add your first journal note below."}</p>}
                    {importsFor(entryKind, imports).map(i => <ImportedRow item={i} key={`${i.source}|${i.external_id}`} />)}
                    {own(entryKind).map(entryRow)}
                  </>}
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
