import { FormEvent, useState } from "react";
import { attempt } from "../api";

function SignIn({ setup, onDone }: { setup: boolean; onDone: () => void }) {
  const [username, setUsername] = useState("");
  const [password, setPassword] = useState("");
  const [repeat, setRepeat] = useState("");
  const [code, setCode] = useState("");
  const [error, setError] = useState("");
  const [busy, setBusy] = useState(false);

  async function submit(event: FormEvent) {
    event.preventDefault();
    if (setup && password !== repeat) { setError("The passwords do not match"); return; }
    setBusy(true);
    const problem = setup
      ? await attempt("/api/v1/auth/setup", { username, password, setup_code: code })
      : await attempt("/api/v1/auth/login", { username, password });
    setBusy(false);
    if (problem) setError(problem); else onDone();
  }

  return (
    <section className="unlock card"><h2>{setup ? "Create your account" : "Sign in"}</h2>
      <p>{setup ? "Everything already in MyDay will belong to this account." : "Welcome back to MyDay."}</p>
      {error && <div className="error" role="alert">{error}</div>}
      <form onSubmit={submit} className="add-form">
        <label className="wide">Username<input value={username} onChange={e => setUsername(e.target.value)} autoComplete="username" autoCapitalize="none" spellCheck={false} minLength={setup ? 3 : 1} maxLength={100} required /></label>
        <label className="wide">Password{setup && " (12 characters or more)"}<input type="password" value={password} onChange={e => setPassword(e.target.value)} autoComplete={setup ? "new-password" : "current-password"} minLength={setup ? 12 : 1} maxLength={200} required /></label>
        {setup && <label className="wide">Repeat password<input type="password" value={repeat} onChange={e => setRepeat(e.target.value)} autoComplete="new-password" required /></label>}
        {setup && <label className="wide">Setup code: your current MyDay write token<input type="password" value={code} onChange={e => setCode(e.target.value)} autoComplete="off" required /></label>}
        <button type="submit" disabled={busy}>{busy ? "One moment…" : setup ? "Create account" : "Sign in"}</button>
      </form>
      {setup && <small>After this, the old token stops working on the website and iPhone. Update the iPhone app first, then sign in there.</small>}
    </section>
  );
}

export function PasswordForm() {
  const [current, setCurrent] = useState("");
  const [next, setNext] = useState("");
  const [message, setMessage] = useState("");
  const [busy, setBusy] = useState(false);

  async function submit(event: FormEvent) {
    event.preventDefault();
    setBusy(true);
    const problem = await attempt("/api/v1/auth/password", { current, new: next });
    setBusy(false);
    setMessage(problem ?? "Password changed. Other devices have been signed out.");
    if (!problem) { setCurrent(""); setNext(""); }
  }

  return (
    <details className="card finance account"><summary>Change password</summary>
      <form onSubmit={submit} className="add-form">
        <label>Current password<input type="password" value={current} onChange={e => setCurrent(e.target.value)} autoComplete="current-password" required /></label>
        <label>New password (12 characters or more)<input type="password" value={next} onChange={e => setNext(e.target.value)} autoComplete="new-password" minLength={12} maxLength={200} required /></label>
        <button type="submit" disabled={busy}>Change password</button>
        {message && <p className="wide" role="status">{message}</p>}
      </form>
    </details>
  );
}

export default SignIn;
