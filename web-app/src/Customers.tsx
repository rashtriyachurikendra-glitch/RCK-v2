import React from 'react';
import { ArrowDownLeft, ArrowUpRight, Check, Plus, UserRound, X } from 'lucide-react';
import { NewOrderModal, OrderDetail, OrdersTable } from './CustomerOrders';

const today = () => new Date().toLocaleDateString('en-CA');
const fmt = (value: number) => new Intl.NumberFormat('en-IN', { maximumFractionDigits: 2 }).format(value || 0);
const money = (value: number) => `₹${fmt(value)}`;
const displayDate = (value: string) => new Date(`${value}T00:00:00`).toLocaleDateString('en-IN');

// Customers and their orders. Every customer order is created, tracked,
// delivered and paid from here.
export default function Customers({ data, designs, defaultSelectedId, onSaved, notify, rpc }: any) {
  const [selectedId, setSelectedId] = React.useState<number | null>(defaultSelectedId || null);
  const [openOrderId, setOpenOrderId] = React.useState<number | null>(null);
  const [showNewOrder, setShowNewOrder] = React.useState(false);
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
  const orders = (data.orderSummaries || []).filter((row: any) => Number(row.customer_id) === Number(selected?.id)).sort((a: any, b: any) => String(b.order_date).localeCompare(String(a.order_date)) || Number(b.order_id) - Number(a.order_id));
  const openOrder = orders.find((row: any) => Number(row.order_id) === Number(openOrderId)) || null;
  const entries = (data.customerAccount || []).filter((row: any) => Number(row.customer_id) === Number(selected?.id)).sort((a: any, b: any) => String(b.occurred_at).localeCompare(String(a.occurred_at)) || Number(b.id) - Number(a.id));
  const totals = orders.reduce((acc: any, o: any) => ({
    quoted: acc.quoted + Number(o.quoted_amount || 0), delivered: acc.delivered + Number(o.delivered_value || 0),
    cost: acc.cost + Number(o.cost_so_far || 0), paid: acc.paid + Number(o.paid_amount || 0), due: acc.due + Number(o.pending_amount || 0),
  }), { quoted: 0, delivered: 0, cost: 0, paid: 0, due: 0 });
  const paymentOrder = orders.find((row: any) => Number(row.order_id) === Number(paymentOrderId));
  const colorSuggestions = [...new Set<string>((data.lines || []).map((line: any) => String(line.color || '').trim()).concat((data.kattaStock || []).map((s: any) => String(s.color || '').trim())).filter(Boolean))].sort();

  const selectCustomer = (id: number) => { setSelectedId(id); setOpenOrderId(null); };
  const createCustomer = async () => {
    if (!name.trim()) { notify('Enter the customer name.'); return; }
    setBusy(true);
    const { data: id, error } = await rpc('create_churi_customer', { p_name: name.trim(), p_phone: phone.trim(), p_note: note.trim() });
    setBusy(false);
    if (error) { notify(error.message); return; }
    setName(''); setPhone(''); setNote(''); selectCustomer(Number(id));
    notify('Customer added.');
    await onSaved();
  };
  const openPayment = (order: any) => {
    setPaymentOrderId(Number(order.order_id)); setPaymentAmount(''); setPaymentDate(today()); setPaymentNote('');
  };
  const savePayment = async () => {
    const amount = Number(paymentAmount);
    if (!paymentOrder || !Number.isFinite(amount) || amount <= 0) { notify('Enter a positive payment amount.'); return; }
    if (amount > Number(paymentOrder.pending_amount) + 0.000001) { notify('Payment cannot be greater than the amount due.'); return; }
    setBusy(true);
    const { error } = await rpc('record_churi_customer_payment', {
      p_order_id: Number(paymentOrder.order_id), p_amount: amount, p_paid_at: paymentDate, p_note: paymentNote.trim(),
    });
    setBusy(false);
    if (error) { notify(error.message); return; }
    setPaymentOrderId(null); notify('Customer payment recorded.'); await onSaved();
  };

  return <>
    <div className="customers-page-head"><div><span className="eyebrow">CUSTOMERS & ORDERS</span><h1>{openOrder ? `Order #${openOrder.order_id}` : 'Customers'}</h1><p>Take orders, follow each one through the karigar to delivery, and keep payments and dues together.</p></div></div>
    <div className="customers-layout">
      <aside className="customers-sidebar">
        <section className="panel customer-roster-panel"><div className="customer-roster-heading"><b>Customer list</b><span>{customers.length}</span></div>
          {customers.length ? customers.map((customer: any) => {
            const due = (data.orderSummaries || []).filter((row: any) => Number(row.customer_id) === Number(customer.id)).reduce((s: number, row: any) => s + Number(row.pending_amount || 0), 0);
            return <button className={`customer-roster-item ${Number(selected?.id) === Number(customer.id) ? 'selected' : ''}`} key={customer.id} onClick={() => selectCustomer(Number(customer.id))}>
              <span className="customer-avatar"><UserRound size={16} /></span><span className="customer-roster-name"><b>{customer.name}</b><small>{customer.phone || 'No phone number'}</small></span><strong>{money(due)}<small>due</small></strong>
            </button>;
          }) : <div className="customer-empty"><UserRound /><b>No customers yet</b><span>Add a customer below to take an order.</span></div>}
        </section>
        <section className="panel customer-create-panel">
          <div className="section-title"><span className="step-number"><Plus size={15} /></span><div><h2>Add a customer</h2><p>Name, phone and an optional note.</p></div></div>
          <div className="field-grid"><label className="field wide">Customer name<input value={name} onChange={event => setName(event.target.value)} placeholder="Customer or party name" /></label><label className="field wide">Phone (optional)<input value={phone} onChange={event => setPhone(event.target.value)} placeholder="Phone number" /></label><label className="field wide">Note (optional)<input value={note} onChange={event => setNote(event.target.value)} placeholder="Address or account note" /></label></div>
          <button className="primary customer-create-button" disabled={busy || !name.trim()} onClick={createCustomer}>{busy ? 'Saving…' : 'Add customer'} <Plus size={15} /></button>
        </section>
      </aside>

      {selected ? <main className="customer-detail">
        {openOrder ? <OrderDetail summary={openOrder} data={data} designs={designs} onBack={() => setOpenOrderId(null)} onPayment={openPayment} onSaved={onSaved} notify={notify} rpc={rpc} /> : <>
          <section className="panel customer-summary co-customer-summary"><div><span className="eyebrow">CUSTOMER</span><h2>{selected.name}</h2><p>{selected.phone || 'No phone number'}{selected.note ? ` · ${selected.note}` : ''}</p></div>
            <div className="customer-balance-stats co-balance-stats"><span><small>Quoted</small><b>{money(totals.quoted)}</b></span><span><small>Delivered</small><b>{money(totals.delivered)}</b></span><span><small>Cost so far</small><b>{money(totals.cost)}</b></span><span><small>Paid</small><b>{money(totals.paid)}</b></span><span><small>Due</small><b className={totals.due > 0.000001 ? 'customer-due' : ''}>{money(totals.due)}</b></span></div></section>

          <section className="panel customer-orders-panel"><div className="table-toolbar"><div><b>Orders</b><small>Prices are fixed when the order is saved. Payments can be recorded in parts.</small></div><button className="primary" onClick={() => setShowNewOrder(true)}><Plus size={15} /> New order</button></div>
            <OrdersTable orders={orders} onOpen={(o: any) => setOpenOrderId(Number(o.order_id))} onPayment={openPayment} />
          </section>

          <section className="panel customer-ledger-panel"><div className="table-toolbar"><div><b>Account activity</b><small>Order amounts and each payment received.</small></div></div>{entries.length ? <div className="customer-ledger-list">{entries.map((entry: any) => <div className="customer-ledger-row" key={entry.id}><span className={`customer-ledger-icon ${entry.entry_type === 'payment' ? 'payment' : 'charge'}`}>{entry.entry_type === 'payment' ? <ArrowDownLeft /> : <ArrowUpRight />}</span><span><b>{entry.entry_type === 'payment' ? 'Payment received' : 'Order amount'} · Order #{entry.order_id}</b><small>{displayDate(entry.occurred_at)}{entry.note ? ` · ${entry.note}` : ''}</small></span><strong className={entry.entry_type === 'payment' ? 'positive-text' : 'negative-text'}>{entry.entry_type === 'payment' ? '+' : ''}{money(Number(entry.amount))}</strong></div>)}</div> : <div className="customer-empty compact">No account activity yet.</div>}</section>
        </>}
      </main> : <section className="panel customer-no-selection"><UserRound /><b>Select a customer</b><span>Add a customer to start taking orders.</span></section>}
    </div>

    {showNewOrder && selected && <NewOrderModal customer={selected} designs={designs} kattaStock={data.kattaStock} colorSuggestions={colorSuggestions} onClose={() => setShowNewOrder(false)} onSaved={async (id: number) => { setShowNewOrder(false); await onSaved(); setOpenOrderId(id); }} notify={notify} rpc={rpc} />}

    {paymentOrder && <div className="modal-backdrop" onMouseDown={event => { if (event.target === event.currentTarget) setPaymentOrderId(null); }}><section className="modal customer-payment-modal"><button className="modal-close" onClick={() => setPaymentOrderId(null)} aria-label="Close"><X /></button><span className="eyebrow">PAYMENT</span><h2>Record payment for order #{paymentOrder.order_id}</h2><p>Due: <b>{money(Number(paymentOrder.pending_amount || 0))}</b></p><div className="field-grid"><label className="field">Amount received<input type="number" min="0.01" max={paymentOrder.pending_amount} step="0.01" value={paymentAmount} onChange={event => setPaymentAmount(event.target.value)} /></label><label className="field">Payment date<input type="date" value={paymentDate} onChange={event => setPaymentDate(event.target.value)} /></label><label className="field wide">Note (optional)<input value={paymentNote} onChange={event => setPaymentNote(event.target.value)} placeholder="Payment reference" /></label></div><div className="form-actions"><span>Anything not paid stays due on this order.</span><button className="primary" disabled={busy || Number(paymentAmount) <= 0} onClick={savePayment}>{busy ? 'Saving…' : 'Save payment'} <Check size={15} /></button></div></section></div>}
  </>;
}

