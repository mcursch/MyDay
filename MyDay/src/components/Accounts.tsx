import { useEffect, useState } from "react";
import { send } from "../api";
import { dayOffset, ImportedItem } from "./Imported";
import Portfolio, { PortfolioData } from "./Portfolio";

type Summary = { portfolio: PortfolioData | null; accounts: ImportedItem[]; holdings: ImportedItem[]; transactions: ImportedItem[] };

function money(amount: number, currency = "USD") {
  try { return new Intl.NumberFormat(undefined, { style: "currency", currency }).format(amount); } catch { return amount.toFixed(2); }
}

/** Read-only balances, holdings and bank activity. Kept apart from typed expenses so nothing is counted twice. */
function Accounts({ refreshKey }: { refreshKey: number }) {
  const [data, setData] = useState<Summary | null>(null);
  const [error, setError] = useState("");
  useEffect(() => {
    let current = true;
    send(`/api/v1/finance?first_day=${dayOffset(-30)}&last_day=${dayOffset(1)}`)
      .then(r => { if (!r.ok) throw new Error(); return r.json() as Promise<Summary>; })
      .then(d => { if (current) { setData(d); setError(""); } }, () => { if (current) setError("Could not load accounts"); });
    return () => { current = false; };
  }, [refreshKey]);

  if (error) return <div className="error" role="alert">{error}</div>;
  if (!data || data.accounts.length + data.holdings.length + data.transactions.length === 0) return null;
  const row = (i: ImportedItem, value: string) => (
    <div className="entry expense" key={i.external_id}><div><strong>{i.title}</strong>{i.detail && <p>{i.detail}</p>}</div><strong className="amount">{value}</strong></div>
  );
  return (
    <section className="card finance" aria-label="Accounts">
      <div className="card-head"><span className="icon" aria-hidden="true">◫</span><h2>Accounts</h2></div>
      {data.portfolio && data.portfolio.points.length > 0 && <Portfolio data={data.portfolio} />}
      <div className="card-body">
        {data.accounts.map(i => row({ ...i, detail: "" }, i.data.value === undefined ? "—" : money(i.data.value, i.detail || "USD")))}
        {data.holdings.map(i => row(i, `${(i.data.units ?? 0).toLocaleString(undefined, { maximumFractionDigits: 6 })}${i.data.price === undefined ? "" : ` @ ${i.data.price.toLocaleString(undefined, { maximumFractionDigits: 4 })}`}`))}
        {data.transactions.length > 0 && <div className="eyebrow">LAST 30 DAYS</div>}
        {data.transactions.map(i => row({ ...i, detail: `${i.day} · ${i.detail}` }, money(-i.data.amount)))}
      </div>
    </section>
  );
}

export default Accounts;
