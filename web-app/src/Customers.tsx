import React from 'react';
import { ArrowDownLeft, ArrowUpRight, Check, Plus, UserRound, Wallet, X } from 'lucide-react';

const today = () => new Date().toLocaleDateString('en-CA');
const fmt = (value: number) => new Intl.NumberFormat('en-IN', { maximumFractionDigits: 2 }).format(value || 0);
const money = (value: number) => `₹${fmt(value)}`;
const displayDate = (value: string) => new Date(`${value}T00:00:00`).toLocaleDateString('en-IN');

export default function Customers({ data, defaultSelectedId, onSaved, notify, rpc }: any) {
  const [selectedId, setSelectedId] = React.useState<number | null>(defaultSelectedId || null);
  const [name, setName] = React.useState('');
  const [phone, setPhone] = React.useState('');
  const [note, setNote] = React.useState('');
  const [busy, setBusy] = React.useState(false);
  const [paymentOrderId, setPaymentOrderId] = React.useState<number | null>(null);
  const [paymentAmount, setPaymentAmount] = React.useState('');
  const [paymentDate, setPaymentDate] = React.useState(today());
  const [paymentNote, setPaymentNote] = React.useState('');

  React.useEffect(() => {
    if (defaultSelectedId) setSelectedId(Number(defaultSelectedId));
  }, [defaultSelectedId]);

  const customers = (data.customers || []).filter((row: any) => row.is_active).sort((a: any, b: any) => a.name.localeCompare(b.name));
  const selected = customers.find((row: any) => Number(row.id) === Number(selectedId)) || customers[0] || null;
  const orderBalances = (data.customerOrderBalances || []).filter((row: any) => Number(row.customer_id) === Number(selected?.id)).sort((a: any, b: any) => String(b.order_date).localeCompare(String(a.order_date)));
  const entries = (data.customerAccount || []).filter((row: any) => Number(row.customer_id) === Number(selected?.id)).sort((a: any, b: any) => String(b.occurred_at).localeCompare(String(a.occurred_at)) || Number(b.id) - Number(a.id));
  const summary = (data.customerBalances || []).find((row: any) => Number(row.customer_id) === Number(selected?.id)) || {};
  const paymentOrder = orderBalances.find((row: any) => Number(row.order_id) === Number(paymentOrderId));

  const createCustomer = async () => {
    if (!name.trim()) { notify('Enter the customer name.'); return; }
    setBusy(true);
    const { data: id, error } = await rpc('create_churi_customer', { p_name: name.trim(), p_phone: phone.trim(), p_note: note.trim() });
    setBusy(false);
    if (error) { notify(error.message); return; }
    setName(''); setPhone(''); setNote(''); setSelectedId(Number(id));
    notify('Customer added.');
    await onSaved();
  };

  const openPayment = (order: any) => {
    setPaymentOrderId(Number(order.order_id)); setPaymentAmount(''); setPaymentDate(today()); setPaymentNote('');
  };

  const savePayment = async () => {
    const amount = Number(paymentAmount);
    if (!paymentOrder || !Number.isFinite(amount) || amount <= 0) { notify('Enter a positive payment amount.'); return; }
    if (amount > Number(paymentOrder.pending_amount) + 0.000001) { notify('Payment cannot be greater than the pending amount.'); return; }
    setBusy(true);
    const { error } = await rpc('record_churi_customer_payment', {
      p_order_id: Number(paymentOrder.order_id), p_amount: amount, p_paid_at: paymentDate, p_note: paymentNote.trim(),
    });
    setBusy(false);
    if (error) { notify(error.message); return; }
    setPaymentOrderId(null); notify('Customer payment recorded.'); await onSaved();
  };

  return <>
    <div className="customers-page-head"><div><span className="eyebrow">CUSTOMER ACCOUNTS</span><h1>Customers</h1><p>Keep customer details, order charges, partial payments and pending balances together.</p></div></div>
    <div className="customers-layout">
      <aside className="customers-sidebar">
        <section className="panel customer-create-panel">
          <div className="section-title"><span className="step-number"><Plus size={15}/></span><div><h2>Add a customer</h2><p>Customers appear in the Party Name list when creating an order.</p></div></div>
          <div className="field-grid"><label className="field wide">Customer name<input value={name} onChange={event => setName(event.target.value)} placeholder="Customer or party name"/></label><label className="field wide">Phone (optional)<input value={phone} onChange={event => setPhone(event.target.value)} placeholder="Phone number"/></label><label className="field wide">Note (optional)<input value={note} onChange={event => setNote(event.target.value)} placeholder="Address or account note"/></label></div>
          <button className="primary customer-create-button" disabled={busy || !name.trim()} onClick={createCustomer}>{busy ? 'Saving…' : 'Add customer'} <Plus size={15}/></button>
        </section>
        <section className="panel customer-roster-panel"><div className="customer-roster-heading"><b>Customer list</b><span>{customers.length}</span></div>
          {customers.length ? customers.map((customer: any) => {
            const balance = (data.customerBalances || []).find((row: any) => Number(row.customer_id) === Number(customer.id)) || {};
            return <button className={`customer-roster-item ${Number(selected?.id) === Number(customer.id) ? 'selected' : ''}`} key={customer.id} onClick={() => setSelectedId(Number(customer.id))}>
              <span className="customer-avatar"><UserRound size={16}/></span><span className="customer-roster-name"><b>{customer.name}</b><small>{customer.phone || 'No phone number'}</small></span><strong>{money(Number(balance.pending_amount || 0))}<small>pending</small></strong>
            </button>;
          }) : <div className="customer-empty"><UserRound/><b>No customers yet</b><span>Add a customer to link a party order.</span></div>}
        </section>
      </aside>

      {selected ? <main className="customer-detail">
        <section className="panel customer-summary"><div><span className="eyebrow">CUSTOMER</span><h2>{selected.name}</h2><p>{selected.phone || 'No phone number'}{selected.note ? ` · ${selected.note}` : ''}</p></div><div className="customer-balance-stats"><span><small>Order total</small><b>{money(Number(summary.charged_amount || 0))}</b></span><span><small>Received</small><b>{money(Number(summary.paid_amount || 0))}</b></span><span><small>Pending</small><b>{money(Number(summary.pending_amount || 0))}</b></span></div></section>

        <section className="panel customer-orders-panel"><div className="table-toolbar"><div><b>Orders and balances</b><small>Prices are saved when each order is created. Payments can be recorded in parts.</small></div></div>
          {orderBalances.length ? <div className="customer-table-wrap"><table className="customer-orders-table"><thead><tr><th>Order</th><th>Design</th><th>Order amount</th><th>Paid</th><th>Pending</th><th/></tr></thead><tbody>{orderBalances.map((order: any) => <tr key={order.order_id}>
            <td><b>#{order.order_id}</b><small>{displayDate(order.order_date)}</small></td><td><b>{order.design || 'Design'}</b><small>{order.order_description || 'Party order'}</small></td><td>{money(Number(order.charged_amount || 0))}</td><td>{money(Number(order.paid_amount || 0))}</td><td><b className={Number(order.pending_amount) > 0.000001 ? 'customer-due' : 'customer-paid'}>{money(Number(order.pending_amount || 0))}</b></td><td>{Number(order.pending_amount) > 0.000001 && <button className="secondary customer-payment-button" onClick={() => openPayment(order)}><Wallet size={14}/> Record payment</button>}</td>
          </tr>)}</tbody></table></div> : <div className="customer-empty"><Wallet/><b>No party orders yet</b><span>Orders for {selected.name} will appear here with their pending amount.</span></div>}
        </section>

        <section className="panel customer-ledger-panel"><div className="table-toolbar"><div><b>Account activity</b><small>Order charges and each partial payment are recorded here.</small></div></div>{entries.length ? <div className="customer-ledger-list">{entries.map((entry: any) => <div className="customer-ledger-row" key={entry.id}><span className={`customer-ledger-icon ${entry.entry_type === 'payment' ? 'payment' : 'charge'}`}>{entry.entry_type === 'payment' ? <ArrowDownLeft/> : <ArrowUpRight/>}</span><span><b>{entry.entry_type === 'payment' ? 'Payment received' : 'Order charge'} · Order #{entry.order_id}</b><small>{displayDate(entry.occurred_at)}{entry.note ? ` · ${entry.note}` : ''}</small></span><strong className={entry.entry_type === 'payment' ? 'positive-text' : 'negative-text'}>{entry.entry_type === 'payment' ? '+' : ''}{money(Number(entry.amount))}</strong></div>)}</div> : <div className="customer-empty compact">No account activity yet.</div>}</section>
      </main> : <section className="panel customer-no-selection"><UserRound/><b>Select a customer</b><span>Add a customer to start tracking orders and payments.</span></section>}
    </div>

    {paymentOrder && <div className="modal-backdrop" onMouseDown={event => { if (event.target === event.currentTarget) setPaymentOrderId(null); }}><section className="modal customer-payment-modal"><button className="modal-close" onClick={() => setPaymentOrderId(null)} aria-label="Close"><X/></button><span className="eyebrow">PARTIAL PAYMENT</span><h2>Record payment for order #{paymentOrder.order_id}</h2><p>Pending amount: <b>{money(Number(paymentOrder.pending_amount || 0))}</b></p><div className="field-grid"><label className="field">Amount received<input type="number" min="0.01" max={paymentOrder.pending_amount} step="0.01" value={paymentAmount} onChange={event => setPaymentAmount(event.target.value)}/></label><label className="field">Payment date<input type="date" value={paymentDate} onChange={event => setPaymentDate(event.target.value)}/></label><label className="field wide">Note (optional)<input value={paymentNote} onChange={event => setPaymentNote(event.target.value)} placeholder="Payment reference"/></label></div><div className="form-actions"><span>Remaining balance stays pending on the customer account.</span><button className="primary" disabled={busy || Number(paymentAmount) <= 0} onClick={savePayment}>{busy ? 'Saving…' : 'Save payment'} <Check size={15}/></button></div></section></div>}
  </>;
}
