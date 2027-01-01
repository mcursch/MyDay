import { FormEvent, useCallback, useEffect, useState } from "react";

type Expense = {
  id: string;
  title: string;
  amount_cents: number;
  category: string;
  spent_on: string;
  notes: string;
};

const categories = ["Groceries", "Dining", "Housing", "Bills", "Transport", "Health", "Shopping", "Entertainment", "Other"];
const url = "/api/v1/expenses";
const money = (cents: number) => new Intl.NumberFormat(undefined, { style: "currency", currency: "USD" }).format(cents / 100);

// spent_on is a calendar date; building it from local parts avoids a UTC day shift.
function localToday() {
  const now = new Date();
  return `${now.getFullYear()}-${String(now.getMonth() + 1).padStart(2, "0")}-${String(now.getDate()).padStart(2, "0")}`;
}
const showDate = (day: string) => new Date(`${day}T00:00:00`).toLocaleDateString(undefined, { dateStyle: "medium" });
const emptyForm = () => ({ title: "", amount: "", category: "Other", spentOn: localToday(), notes: "" });

function Finance({ token, refreshKey }: { token: string; refreshKey: number }) {
  const [expenses, setExpenses] = useState<Expense[]>([]);
  const [form, setForm] = useState(emptyForm);
  const [editing, setEditing] = useState<string | null>(null);
  const [error, setError] = useState("");
  const [busy, setBusy] = useState(false);

  const load = useCallback(async () => {
    try {
      const all: Expense[] = [];
      let page: Expense[];
      do {
        const response = await fetch(`${url}?limit=200&offset=${all.length}`, { headers: { Authorization: `Bearer ${token}` } });
        if (!response.ok) throw new Error(response.status === 401 ? "Invalid access token" : "Could not load expenses");
        page = await response.json() as Expense[];
        all.push(...page);
      } while (page.length === 200);
      setExpenses(all);
      setError("");
    } catch (e) {
      setError(e instanceof Error ? e.message : "Could not load expenses");
    }
  }, [token]);

  useEffect(() => {
    void load();
    const refreshWhenVisible = () => { if (document.visibilityState === "visible") void load(); };
    document.addEventListener("visibilitychange", refreshWhenVisible);
    const interval = window.setInterval(refreshWhenVisible, 30_000);
    return () => {
      document.removeEventListener("visibilitychange", refreshWhenVisible);
      window.clearInterval(interval);
    };
  }, [load, refreshKey]);

  function reset() {
    setEditing(null);
    setForm(emptyForm());
  }

  async function write(path: string, method: string, body?: object) {
    setBusy(true);
    try {
      const response = await fetch(path, {
        method,
        headers: { "Content-Type": "application/json", Authorization: `Bearer ${token}` },
        body: body && JSON.stringify(body),
      });
      if (!response.ok) throw new Error(response.status === 401 ? "Changing expenses requires the write token" : "Could not save expense");
      await load();
      return true;
    } catch (e) {
      setError(e instanceof Error ? e.message : "Could not save expense");
      return false;
    } finally {
      setBusy(false);
    }
  }

  async function save(event: FormEvent) {
    event.preventDefault();
    const body = {
      title: form.title.trim(), amount_cents: Math.round(Number(form.amount) * 100),
      category: form.category, spent_on: form.spentOn, notes: form.notes.trim(),
    };
    if (await write(editing ? `${url}/${editing}` : url, editing ? "PATCH" : "POST", body)) reset();
  }

  function edit(expense: Expense) {
    setEditing(expense.id);
    setForm({ title: expense.title, amount: (expense.amount_cents / 100).toFixed(2), category: expense.category, spentOn: expense.spent_on, notes: expense.notes });
  }

  async function remove(expense: Expense) {
    if (!window.confirm(`Delete "${expense.title}"?`)) return;
    if (await write(`${url}/${expense.id}`, "DELETE") && editing === expense.id) reset();
  }

  const monthTotal = expenses.filter(e => e.spent_on.startsWith(localToday().slice(0, 7))).reduce((sum, e) => sum + e.amount_cents, 0);
  return (
    <section className="card finance" aria-label="Finance">
      <div className="card-head"><span className="icon" aria-hidden="true">$</span><h2>Finance</h2><span className="count">{money(monthTotal)} this month</span></div>
      {error && <div className="error" role="alert">{error}</div>}
      <div className="finance-body">
        <div className="card-body">
          {expenses.length === 0 ? <p className="empty">No expenses yet. Add your first one.</p> : expenses.map(e => (
            <div className="entry expense" key={e.id}>
              <div><strong>{e.title}</strong><time dateTime={e.spent_on}>{e.category} · {showDate(e.spent_on)}</time>{e.notes && <p>{e.notes}</p>}</div>
              <strong className="amount">{money(e.amount_cents)}</strong>
              <button className="plain-button" disabled={busy} onClick={() => edit(e)} aria-label={`Edit ${e.title}`}>Edit</button>
              <button className="plain-button" disabled={busy} onClick={() => void remove(e)} aria-label={`Delete ${e.title}`}>Delete</button>
            </div>
          ))}
        </div>
        <form onSubmit={save} className="add-form">
          <label>Expense<input maxLength={200} pattern=".*\S.*" value={form.title} onChange={e => setForm({ ...form, title: e.target.value })} placeholder="What did you buy?" required /></label>
          <label>Amount (USD)<input type="number" inputMode="decimal" min="0.01" max="99999999.99" step="0.01" value={form.amount} onChange={e => setForm({ ...form, amount: e.target.value })} placeholder="0.00" required /></label>
          <label>Category<select value={form.category} onChange={e => setForm({ ...form, category: e.target.value })}>
            {(categories.includes(form.category) ? categories : [...categories, form.category]).map(c => <option key={c}>{c}</option>)}
          </select></label>
          <label>Date<input type="date" value={form.spentOn} onChange={e => setForm({ ...form, spentOn: e.target.value })} required /></label>
          <label className="wide">Notes<textarea maxLength={10000} rows={2} value={form.notes} onChange={e => setForm({ ...form, notes: e.target.value })} placeholder="Optional" /></label>
          <div className="form-actions"><button type="submit" disabled={busy}>{busy ? "Saving…" : editing ? "Save changes" : "Add expense"}</button>
            {editing && <button type="button" className="plain-button" onClick={reset}>Cancel</button>}</div>
        </form>
      </div>
    </section>
  );
}

export default Finance;
