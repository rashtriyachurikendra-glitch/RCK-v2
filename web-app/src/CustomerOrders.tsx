import React from 'react';
import { ArrowDownLeft, ArrowLeft, ArrowRight, ArrowUpRight, Check, Package, Plus, RotateCcw, Truck, Wallet, X } from 'lucide-react';

// ---------------------------------------------------------------------------
// Units and helpers
// ---------------------------------------------------------------------------
// 1 Katta = 41 Ganda = 164 bangles. 1 Dibbi = 12. 1 Lunchbox = 72. 1 Set = 12.
// A karigar may break 4 of every 164, so 1 Katta is planned to give 160 bangles.
const KATTA = 164;
const GANDA_PER_KATTA = 41;
const PLANNED_PER_KATTA = 160;
const STANDARD_SIZES = ['2-8', '2-6', '2-4', '2-2'];
const today = () => new Date().toLocaleDateString('en-CA');
const fmt = (n: number, digits = 2) => new Intl.NumberFormat('en-IN', { maximumFractionDigits: digits }).format(Number(n) || 0);
const money = (n: number) => `₹${fmt(n)}`;
const displayDate = (value: string) => value ? new Date(`${String(value).slice(0, 10)}T00:00:00`).toLocaleDateString('en-IN') : '';
const key = (...parts: any[]) => parts.map(part => String(part ?? '').trim().toLowerCase()).join('|');
const sortSizes = (values: string[]) => [...values].sort((a, b) => {
  const pa = a.match(/^(\d+)\s*-\s*(\d+)$/), pb = b.match(/^(\d+)\s*-\s*(\d+)$/);
  if (pa && pb) return Number(pb[1]) - Number(pa[1]) || Number(pb[2]) - Number(pa[2]);
  if (pa) return -1; if (pb) return 1;
  return a.localeCompare(b, undefined, { numeric: true });
});

export function formatKatta(katta: number) {
  const value = Math.max(0, Number(katta) || 0);
  let whole = Math.floor(value + 1e-9);
  let ganda = (value - whole) * GANDA_PER_KATTA;
  if (ganda >= GANDA_PER_KATTA - 0.005) { whole += 1; ganda = 0; }
  if (ganda < 0.005) return `${whole} Katta`;
  return whole ? `${whole} Katta + ${fmt(ganda)} Ganda` : `${fmt(ganda)} Ganda`;
}
const kattaFromParts = (katta: any, ganda: any) => Math.max(0, Number(katta) || 0) + Math.max(0, Number(ganda) || 0) / GANDA_PER_KATTA;
const splitKatta = (value: number) => { const whole = Math.floor(value + 1e-9); return { katta: whole, ganda: Math.round((value - whole) * GANDA_PER_KATTA * 100) / 100 }; };
// Round up to the next whole Ganda.
const ceilToGanda = (katta: number) => Math.ceil(katta * GANDA_PER_KATTA - 1e-6) / GANDA_PER_KATTA;

const designPrice = (design: any, kind: 'dibbi' | 'lunchbox' | 'bangle') => {
  const model = design?.model || {};
  if (kind === 'lunchbox') return Number(model.lunchbox_selling_price || 0);
  if (kind === 'dibbi') return Number(model.churi_selling_price || 0);
  return Number(model.churi_selling_price || 0) / 12;
};

function KattaInput({ value, onChange, max }: { value: number; onChange: (v: number) => void; max?: number }) {
  const parts = splitKatta(value);
  return <span className="co-katta-input">
    <label><input type="number" min="0" step="1" value={parts.katta} onChange={e => onChange(kattaFromParts(e.target.value, parts.ganda))} /><small>Katta</small></label>
    <label><input type="number" min="0" max={GANDA_PER_KATTA - 1} step="1" value={parts.ganda} onChange={e => onChange(kattaFromParts(parts.katta, e.target.value))} /><small>Ganda</small></label>
    {max !== undefined && <button type="button" className="text-link" onClick={() => onChange(Math.max(0, max))}>All</button>}
  </span>;
}

// ---------------------------------------------------------------------------
// New order
// ---------------------------------------------------------------------------
type MatrixRow = { color: string; quantities: Record<string, number> };
type Item =
  | { kind: 'dibbi'; id: number; designId: string; rows: MatrixRow[] }
  | { kind: 'lunchbox'; id: number; designId: string; boxCount: number; rows: MatrixRow[] }
  | { kind: 'set'; id: number; size: string; setCount: number; rows: { designId: string; color: string; bangles: number }[] };

let itemCounter = 1;
const freshMatrixRow = (sizes: string[]): MatrixRow => ({ color: '', quantities: Object.fromEntries(sizes.map(size => [size, 0])) });
const newItem = (kind: Item['kind'], sizes: string[]): Item => {
  const id = itemCounter++;
  if (kind === 'dibbi') return { kind, id, designId: '', rows: [freshMatrixRow(sizes)] };
  if (kind === 'lunchbox') return { kind, id, designId: '', boxCount: 1, rows: [freshMatrixRow(sizes)] };
  return { kind, id, size: sizes[1] || sizes[0] || '', setCount: 1, rows: [{ designId: '', color: '', bangles: 6 }, { designId: '', color: '', bangles: 6 }] };
};
const matrixTotal = (rows: MatrixRow[], sizes: string[]) => rows.reduce((sum, row) => sum + sizes.reduce((inner, size) => inner + (Number(row.quantities[size]) || 0), 0), 0);

// Turn the order form into order lines (always in bangles) and package recipes
// for create_churi_work_order_matrix. Kept separate from the component so it can be tested.
export function buildOrderPayload(items: Item[], sizes: string[], designById: (id: any) => any) {
  const errors: string[] = [];
  const dibbiLines: Record<string, any> = {};
  const lines: any[] = [];
  const packages: any[] = [];
  let quote = 0;
  items.forEach((item, index) => {
    const label = `${item.kind === 'dibbi' ? 'Dibbi' : item.kind === 'lunchbox' ? 'Lunchbox' : 'Set'} item ${index + 1}`;
    if (item.kind === 'dibbi') {
      const design = designById(item.designId);
      if (!design) { errors.push(`${label}: choose a design.`); return; }
      let any = false;
      item.rows.forEach(row => sizes.forEach(size => {
        const dibbis = Math.floor(Number(row.quantities[size]) || 0);
        if (dibbis <= 0) return;
        any = true;
        if (!row.color.trim()) { errors.push(`${label}: enter a color for every row with quantities.`); return; }
        const k = key(design.id, size, row.color);
        dibbiLines[k] ??= { design_id: Number(design.id), size, color: row.color.trim(), quantity: 0, package_type: '12-Churi Dibbi', component_bangles_per_package: 12 };
        dibbiLines[k].quantity += dibbis * 12;
        quote += dibbis * designPrice(design, 'dibbi');
      }));
      if (!any) errors.push(`${label}: enter at least one dibbi.`);
    } else if (item.kind === 'lunchbox') {
      const design = designById(item.designId);
      if (!design) { errors.push(`${label}: choose a design.`); return; }
      const perBox = matrixTotal(item.rows, sizes);
      if (perBox !== 6) errors.push(`${label}: one Lunchbox holds exactly 6 dibbis (72 bangles); this has ${perBox}.`);
      const boxes = Math.floor(Number(item.boxCount) || 0);
      if (boxes < 1) errors.push(`${label}: enter how many Lunchboxes.`);
      const recipeKey = `lunchbox-${index + 1}`;
      const merged: Record<string, any> = {};
      item.rows.forEach(row => sizes.forEach(size => {
        const dibbis = Number(row.quantities[size]) || 0;
        if (dibbis <= 0) return;
        if (!row.color.trim()) { errors.push(`${label}: enter a color for every row with quantities.`); return; }
        const k = key(size, row.color);
        merged[k] ??= { design_id: Number(design.id), size, color: row.color.trim(), package_type: 'Lunchbox', package_key: recipeKey, component_bangles_per_package: 0, quantity: 0 };
        merged[k].component_bangles_per_package += dibbis * 12;
      }));
      Object.values(merged).forEach((line: any) => lines.push({ ...line, quantity: line.component_bangles_per_package * boxes }));
      packages.push({ recipe_key: recipeKey, package_type: 'Lunchbox', size: '', quantity: boxes, design_id: Number(design.id), bangles_per_package: 72 });
      quote += boxes * designPrice(design, 'lunchbox');
    } else {
      const total = item.rows.reduce((sum, row) => sum + (Number(row.bangles) || 0), 0);
      if (total !== 12) errors.push(`${label}: one Set holds exactly 12 bangles; this has ${total}.`);
      if (!item.size.trim()) errors.push(`${label}: choose the Set size.`);
      const sets = Math.floor(Number(item.setCount) || 0);
      if (sets < 1) errors.push(`${label}: enter how many Sets.`);
      const recipeKey = `set-${index + 1}`;
      const merged: Record<string, any> = {};
      item.rows.forEach(row => {
        const bangles = Math.floor(Number(row.bangles) || 0);
        if (bangles <= 0) return;
        const design = designById(row.designId);
        if (!design) { errors.push(`${label}: choose a design for every row.`); return; }
        if (!row.color.trim()) { errors.push(`${label}: enter a color for every row.`); return; }
        const k = key(design.id, row.color);
        merged[k] ??= { design_id: Number(design.id), size: item.size.trim(), color: row.color.trim(), package_type: 'Set', package_key: recipeKey, component_bangles_per_package: 0, quantity: 0 };
        merged[k].component_bangles_per_package += bangles;
        quote += bangles * sets * designPrice(design, 'bangle');
      });
      Object.values(merged).forEach((line: any) => lines.push({ ...line, quantity: line.component_bangles_per_package * sets }));
      packages.push({ recipe_key: recipeKey, package_type: 'Set', size: item.size.trim(), quantity: sets, design_id: null, bangles_per_package: 12 });
    }
  });
  lines.unshift(...Object.values(dibbiLines));
  if (!lines.length && !errors.length) errors.push('Add at least one Dibbi, Lunchbox or Set.');
  return { lines, packages, quote, errors: [...new Set(errors)] };
}

export function NewOrderModal({ customer, designs, kattaStock, colorSuggestions, onClose, onSaved, notify, rpc }: any) {
  const [orderDate, setOrderDate] = React.useState(today());
  const [description, setDescription] = React.useState('');
  const [sizes, setSizes] = React.useState<string[]>(STANDARD_SIZES);
  const [customSize, setCustomSize] = React.useState('');
  const [items, setItems] = React.useState<Item[]>(() => [newItem('dibbi', STANDARD_SIZES)]);
  const [busy, setBusy] = React.useState(false);
  const designById = (id: any) => designs.find((d: any) => Number(d.id) === Number(id));

  const updateItem = (id: number, change: any) => setItems(items.map(item => item.id === id ? { ...item, ...change } as Item : item));
  const addSize = () => {
    const value = customSize.trim();
    if (!value || sizes.some(size => size.toLowerCase() === value.toLowerCase())) return;
    const next = sortSizes([...sizes, value]);
    setSizes(next);
    setItems(items.map(item => item.kind === 'set' ? item : { ...item, rows: item.rows.map(row => ({ ...row, quantities: { ...row.quantities, [value]: 0 } })) } as Item));
    setCustomSize('');
  };

  const built = buildOrderPayload(items, sizes, designById);

  // Katta needed per bangle type + size + color, planned at 160 bangles per Katta.
  const stockCheck = (() => {
    const need: Record<string, any> = {};
    built.lines.forEach((line: any) => {
      const design = designById(line.design_id);
      const type = design?.bangle_type || '';
      const k = key(type, line.size, line.color);
      need[k] ??= { type, size: line.size, color: line.color, bangles: 0 };
      need[k].bangles += Number(line.quantity) || 0;
    });
    return Object.entries(need).map(([k, row]: any) => {
      const stock = (kattaStock || []).find((s: any) => key(s.bangle_type, s.size_key, s.color_key) === k);
      const needed = ceilToGanda(row.bangles / PLANNED_PER_KATTA);
      const available = Number(stock?.available_katta || 0);
      return { ...row, needed, available, short: Math.max(0, needed - available) };
    }).sort((a, b) => a.type.localeCompare(b.type) || a.color.localeCompare(b.color) || (sortSizes([a.size, b.size])[0] === a.size ? -1 : 1));
  })();

  const save = async () => {
    if (built.errors.length) { notify(built.errors[0]); return; }
    setBusy(true);
    const { data: orderId, error } = await rpc('create_churi_work_order_matrix', {
      p_customer_id: Number(customer.id), p_order_description: description.trim(), p_order_date: orderDate,
      p_lines: built.lines, p_packages: built.packages, p_bangle_precolored: false,
    });
    setBusy(false);
    if (error) { notify(error.message); return; }
    notify(`Order #${orderId} saved for ${customer.name}.`);
    await onSaved(Number(orderId));
  };

  const designOptions = <>{designs.map((d: any) => <option key={d.id} value={d.id}>{d.name} · {d.design_type === 'Hand Made Design' ? 'Hand made' : 'Sheet'} · {d.bangle_type}</option>)}</>;
  const matrix = (item: any, unitLabel: string, maxPerCell?: number) => <div className="order-matrix-wrap"><table className="order-matrix"><thead><tr><th>Color</th>{sizes.map(size => <th key={size}>{size}<small>{unitLabel}</small></th>)}<th /></tr></thead><tbody>
    {item.rows.map((row: MatrixRow, rowIndex: number) => <tr key={rowIndex}>
      <td><input list="co-colors" value={row.color} placeholder="Color" onChange={e => updateItem(item.id, { rows: item.rows.map((r: MatrixRow, i: number) => i === rowIndex ? { ...r, color: e.target.value } : r) })} /></td>
      {sizes.map(size => <td key={size}><input type="number" min="0" max={maxPerCell} step="1" value={row.quantities[size] ?? 0} onChange={e => updateItem(item.id, { rows: item.rows.map((r: MatrixRow, i: number) => i === rowIndex ? { ...r, quantities: { ...r.quantities, [size]: Number(e.target.value) } } : r) })} /></td>)}
      <td><button className="icon-button" aria-label="Remove color row" disabled={item.rows.length === 1} onClick={() => updateItem(item.id, { rows: item.rows.filter((_: any, i: number) => i !== rowIndex) })}><X size={14} /></button></td>
    </tr>)}
  </tbody></table></div>;

  return <div className="modal-backdrop" onMouseDown={e => { if (e.target === e.currentTarget) onClose(); }}>
    <section className="modal co-modal co-modal-wide">
      <button className="modal-close" aria-label="Close" onClick={onClose}><X /></button>
      <div className="section-title"><span className="step-number"><Plus size={15} /></span><div><h2>New order · {customer.name}</h2><p>Add Dibbis, Lunchboxes and Sets. One order can mix designs.</p></div></div>
      <div className="field-grid"><label className="field">Order date<input type="date" value={orderDate} onChange={e => setOrderDate(e.target.value)} /></label><label className="field">Note (optional)<input value={description} onChange={e => setDescription(e.target.value)} placeholder="Delivery details or reference" /></label></div>
      <div className="matrix-size-tools co-size-tools"><b>Sizes</b><span className="matrix-size-chips">{sizes.map(size => <span key={size}>{size}</span>)}</span><label className="field">Custom size<input value={customSize} onChange={e => setCustomSize(e.target.value)} onKeyDown={e => e.key === 'Enter' && (e.preventDefault(), addSize())} placeholder="e.g. 3-0" /></label><button className="secondary" onClick={addSize}><Plus size={13} /> Add size</button></div>

      <div className="co-items">{items.map((item, index) => {
        const design = item.kind !== 'set' ? designById(item.designId) : null;
        return <section className="panel co-item" key={item.id}>
          <header className="co-item-head">
            <div><span className={`co-kind co-kind-${item.kind}`}>{item.kind === 'dibbi' ? '12-Churi Dibbi' : item.kind === 'lunchbox' ? 'Lunchbox' : 'Set'}</span>
              <small>{item.kind === 'dibbi' ? '12 bangles of one design, size and color' : item.kind === 'lunchbox' ? '6 dibbis (72 bangles) of one design; colors and sizes can mix' : '12 bangles of one size; designs and colors can mix'}</small></div>
            <button className="icon-button" aria-label="Remove item" disabled={items.length === 1} onClick={() => setItems(items.filter(x => x.id !== item.id))}><X size={14} /></button>
          </header>
          {item.kind === 'dibbi' && <>
            <label className="field">Design<select value={item.designId} onChange={e => updateItem(item.id, { designId: e.target.value })}><option value="">Choose a design</option>{designOptions}</select></label>
            {matrix(item, 'Dibbis')}
            <div className="co-item-foot"><button className="secondary" onClick={() => updateItem(item.id, { rows: [...item.rows, freshMatrixRow(sizes)] })}><Plus size={13} /> Add color</button><span>{matrixTotal(item.rows, sizes)} dibbis · {money(matrixTotal(item.rows, sizes) * designPrice(design, 'dibbi'))}</span></div>
          </>}
          {item.kind === 'lunchbox' && <>
            <div className="field-grid"><label className="field">Design<select value={item.designId} onChange={e => updateItem(item.id, { designId: e.target.value })}><option value="">Choose a design</option>{designOptions}</select></label><label className="field">Number of identical Lunchboxes<input type="number" min="1" step="1" value={item.boxCount} onChange={e => updateItem(item.id, { boxCount: Number(e.target.value) })} /></label></div>
            {matrix(item, 'Dibbis per box', 6)}
            <div className="co-item-foot"><button className="secondary" onClick={() => updateItem(item.id, { rows: [...item.rows, freshMatrixRow(sizes)] })}><Plus size={13} /> Add color</button><span className={matrixTotal(item.rows, sizes) === 6 ? '' : 'co-warn'}>{matrixTotal(item.rows, sizes)} / 6 dibbis per box · {money((Number(item.boxCount) || 0) * designPrice(design, 'lunchbox'))}</span></div>
          </>}
          {item.kind === 'set' && <>
            <div className="field-grid"><label className="field">Set size<select value={item.size} onChange={e => updateItem(item.id, { size: e.target.value })}>{sizes.map(size => <option key={size}>{size}</option>)}</select></label><label className="field">Number of identical Sets<input type="number" min="1" step="1" value={item.setCount} onChange={e => updateItem(item.id, { setCount: Number(e.target.value) })} /></label></div>
            <div className="order-matrix-wrap"><table className="order-matrix co-set-table"><thead><tr><th>Design</th><th>Color</th><th>Bangles in one Set</th><th /></tr></thead><tbody>{item.rows.map((row, rowIndex) => <tr key={rowIndex}>
              <td><select value={row.designId} onChange={e => updateItem(item.id, { rows: item.rows.map((r, i) => i === rowIndex ? { ...r, designId: e.target.value } : r) })}><option value="">Choose a design</option>{designOptions}</select></td>
              <td><input list="co-colors" value={row.color} placeholder="Color" onChange={e => updateItem(item.id, { rows: item.rows.map((r, i) => i === rowIndex ? { ...r, color: e.target.value } : r) })} /></td>
              <td><input type="number" min="1" max="12" step="1" value={row.bangles} onChange={e => updateItem(item.id, { rows: item.rows.map((r, i) => i === rowIndex ? { ...r, bangles: Number(e.target.value) } : r) })} /></td>
              <td><button className="icon-button" aria-label="Remove row" disabled={item.rows.length === 1} onClick={() => updateItem(item.id, { rows: item.rows.filter((_, i) => i !== rowIndex) })}><X size={14} /></button></td>
            </tr>)}</tbody></table></div>
            <div className="co-item-foot"><button className="secondary" onClick={() => updateItem(item.id, { rows: [...item.rows, { designId: '', color: '', bangles: 1 }] })}><Plus size={13} /> Add design / color</button><span className={item.rows.reduce((s, r) => s + (Number(r.bangles) || 0), 0) === 12 ? '' : 'co-warn'}>{item.rows.reduce((s, r) => s + (Number(r.bangles) || 0), 0)} / 12 bangles per Set · {money((Number(item.setCount) || 0) * item.rows.reduce((s, r) => s + (Number(r.bangles) || 0) * designPrice(designById(r.designId), 'bangle'), 0))}</span></div>
          </>}
          <small className="co-item-index">Item {index + 1}</small>
        </section>;
      })}</div>
      <div className="co-add-items"><span>Add</span><button className="secondary" onClick={() => setItems([...items, newItem('dibbi', sizes)])}><Plus size={13} /> Dibbi</button><button className="secondary" onClick={() => setItems([...items, newItem('lunchbox', sizes)])}><Plus size={13} /> Lunchbox</button><button className="secondary" onClick={() => setItems([...items, newItem('set', sizes)])}><Plus size={13} /> Set</button></div>

      {stockCheck.length > 0 && <section className="co-stock-check"><div><b>Katta needed from stock</b><small>Planned at 160 designed bangles per Katta (4 allowed breakage).</small></div>
        <div className="co-table-wrap"><table className="co-table"><thead><tr><th>Bangle type · color · size</th><th>Needed</th><th>In stock</th><th>Short</th></tr></thead><tbody>{stockCheck.map(row => <tr key={key(row.type, row.size, row.color)}><td><b>{row.type} · {row.color}</b><small>Size {row.size} · {fmt(row.bangles, 0)} bangles</small></td><td>{formatKatta(row.needed)}</td><td>{formatKatta(row.available)}</td><td className={row.short > 0 ? 'co-warn' : 'co-ok'}>{row.short > 0 ? formatKatta(row.short) : 'Enough'}</td></tr>)}</tbody></table></div>
      </section>}

      <datalist id="co-colors">{(colorSuggestions || []).map((color: string) => <option key={color} value={color} />)}</datalist>
      {built.errors.length > 0 && <p className="co-error">{built.errors[0]}</p>}
      <div className="form-actions"><span>Order amount <b className="co-quote">{money(built.quote)}</b> · saved as the customer's pending balance</span><button className="primary" disabled={busy || built.errors.length > 0} onClick={save}>{busy ? 'Saving…' : 'Save order'} <ArrowUpRight size={15} /></button></div>
    </section>
  </div>;
}

// ---------------------------------------------------------------------------
// Order detail
// ---------------------------------------------------------------------------
const STAGES = [
  { id: 'order_received', label: 'Needs Katta', hint: 'Not yet given Katta' },
  { id: 'received_in_godown', label: 'Katta ready', hint: 'Taken from stock' },
  { id: 'sent_for_designing', label: 'With karigar', hint: 'Being designed' },
  { id: 'finished_received', label: 'Finished', hint: 'Designed, not delivered' },
  { id: 'out_for_delivery', label: 'Delivered', hint: 'Sent to customer' },
];
const stageLabel = (id: string) => STAGES.find(stage => stage.id === id)?.label || id;

export function OrderDetail({ summary, data, designs, onBack, onPayment, onSaved, notify, rpc }: any) {
  const [modal, setModal] = React.useState<null | 'allocate' | 'send' | 'receive' | 'deliver'>(null);
  const [busy, setBusy] = React.useState(false);
  const orderId = Number(summary.order_id);
  const order = (data.orders || []).find((o: any) => Number(o.id) === orderId) || {};
  const lines = (data.lines || []).filter((l: any) => Number(l.order_id) === orderId).sort((a: any, b: any) => Number(a.id) - Number(b.id));
  const packages = (data.packages || []).filter((p: any) => Number(p.order_id) === orderId).sort((a: any, b: any) => Number(a.id) - Number(b.id));
  const packageBalances = (data.packageBalances || []).filter((p: any) => Number(p.order_id) === orderId);
  const stageRows = (data.stageInventory || []).filter((r: any) => Number(r.order_id) === orderId);
  const lineIds = new Set(lines.map((l: any) => Number(l.id)));
  const movements = (data.movements || []).filter((m: any) => lineIds.has(Number(m.order_line_id)));
  const packageDeliveries = (data.packageDeliveries || []).filter((d: any) => packages.some((p: any) => Number(p.id) === Number(d.package_id)));
  const assignments = (data.karigarAssignments || []).filter((a: any) => Number(a.order_id) === orderId);
  const designOf = (line: any) => designs.find((d: any) => Number(d.id) === Number(line.design_id));
  const packageOf = (line: any) => packages.find((p: any) => Number(p.id) === Number(line.package_id));
  const packageIndex = (pkg: any) => packages.filter((p: any) => p.package_type === pkg.package_type).findIndex((p: any) => Number(p.id) === Number(pkg.id)) + 1;

  const bangles = (line: any, stage: string) => stageRows.filter((r: any) => Number(r.order_line_id) === Number(line.id) && r.stage === stage).reduce((sum: number, r: any) => sum + Number(r.quantity_bangles || 0), 0);
  const kattaAt = (line: any, stage: string) => bangles(line, stage) / KATTA;
  const orderedBangles = (line: any) => line.package_type === '12-Churi Dibbi' ? Number(line.ordered_quantity) * 12 : Number(line.ordered_quantity);
  const lineLabel = (line: any) => {
    const pkg = packageOf(line);
    const kind = line.package_type === '12-Churi Dibbi' ? 'Dibbi' : `${line.package_type} ${pkg ? packageIndex(pkg) : ''}`.trim();
    return { title: `${line.design_name_snapshot || designOf(line)?.name || 'Design'}`, sub: `${kind} · ${line.size} · ${line.color}` };
  };
  const stockFor = (line: any) => (data.kattaStock || []).find((s: any) => s.bangle_type === line.bangle_type && s.size_key === String(line.size).trim().toLowerCase() && s.color_key === String(line.color).trim().toLowerCase());
  const assignmentProcessed = (a: any) => (data.karigarDeliveries || []).filter((d: any) => Number(d.assignment_id) === Number(a.id)).reduce((s: number, d: any) => s + Number(d.source_katta || 0), 0);
  const openAssignments = assignments.filter((a: any) => Number(a.assigned_katta) - assignmentProcessed(a) > 0.000001);
  const karigarName = (id: any) => (data.karigars || []).find((k: any) => Number(k.id) === Number(id))?.name || 'Karigar';

  const stageTotal = (stage: string) => {
    if (stage === 'order_received') { const total = lines.reduce((s: number, l: any) => s + bangles(l, stage), 0); return `${fmt(total, 0)} bangles`; }
    if (stage === 'out_for_delivery') {
      const parts = [];
      if (Number(summary.dibbis_ordered) > 0) parts.push(`${fmt(summary.dibbis_delivered)} / ${fmt(summary.dibbis_ordered)} Dibbi`);
      if (Number(summary.lunchboxes_ordered) > 0) parts.push(`${fmt(summary.lunchboxes_delivered)} / ${fmt(summary.lunchboxes_ordered)} Lunchbox`);
      if (Number(summary.sets_ordered) > 0) parts.push(`${fmt(summary.sets_delivered)} / ${fmt(summary.sets_ordered)} Set`);
      return parts.join(' · ') || '—';
    }
    return formatKatta(lines.reduce((s: number, l: any) => s + kattaAt(l, stage), 0));
  };
  const cell = (line: any, stage: string) => {
    const value = bangles(line, stage);
    if (value <= 0.000001) return <span className="co-zero">—</span>;
    if (stage === 'order_received') return line.package_type === '12-Churi Dibbi' ? `${fmt(value / 12)} Dibbi` : `${fmt(value, 0)} bangles`;
    if (stage === 'out_for_delivery') return line.package_type === '12-Churi Dibbi' ? `${fmt(value / 12)} Dibbi` : 'In package';
    return formatKatta(value / KATTA);
  };

  const canAllocate = lines.some((l: any) => bangles(l, 'order_received') > 0.000001);
  const canSend = lines.some((l: any) => bangles(l, 'received_in_godown') > 0.000001);
  const canReceive = openAssignments.length > 0;
  const canDeliver = lines.some((l: any) => !l.package_id && bangles(l, 'finished_received') >= 12 - 0.000001) || packageBalances.some((p: any) => Number(p.ready_quantity) >= 1 - 0.000001 && Number(p.delivered_quantity) < Number(p.ordered_quantity));

  // History: movement batches (by color, latest can be undone) and package deliveries.
  const packageBatchIds = new Set(packageDeliveries.map((d: any) => String(d.batch_id)));
  const history = (() => {
    const batches: Record<string, any> = {};
    movements.filter((m: any) => !packageBatchIds.has(String(m.batch_id))).forEach((m: any) => {
      const line = lines.find((l: any) => Number(l.id) === Number(m.order_line_id));
      const color = String(line?.color || '').trim() || 'Color not assigned';
      const id = `${m.batch_id || m.id}|${color.toLowerCase()}`;
      batches[id] ??= { id, batchId: m.batch_id, color, moves: [], createdAt: m.created_at, date: m.moved_at, maxId: 0 };
      batches[id].moves.push(m);
      batches[id].maxId = Math.max(batches[id].maxId, Number(m.id));
      if (String(m.created_at).localeCompare(String(batches[id].createdAt)) > 0) batches[id].createdAt = m.created_at;
    });
    const list = Object.values(batches);
    const latestByColor: Record<string, any> = {};
    list.forEach((b: any) => { const k = b.color.toLowerCase(); const cur = latestByColor[k]; if (!cur || String(b.createdAt).localeCompare(String(cur.createdAt)) > 0 || (b.createdAt === cur.createdAt && b.maxId > cur.maxId)) latestByColor[k] = b; });
    const describe = (b: any) => {
      const first = b.moves[0];
      const kind = first.from_stage === 'order_received' && first.to_stage === 'received_in_godown' ? 'Katta taken from stock'
        : first.from_stage === 'sent_for_designing' && first.to_stage === 'received_in_godown' ? `Unworked Katta returned by ${karigarName(first.karigar_id)}`
        : first.to_stage === 'sent_for_designing' ? `Sent to ${karigarName(first.karigar_id)}`
        : first.to_stage === 'finished_received' ? `Received from ${karigarName(first.karigar_id)}`
        : first.to_stage === 'out_for_delivery' ? 'Dibbis delivered' : `${stageLabel(first.from_stage)} → ${stageLabel(first.to_stage)}`;
      const detail = b.moves.map((m: any) => {
        const line = lines.find((l: any) => Number(l.id) === Number(m.order_line_id));
        const lab = line ? lineLabel(line) : { title: '', sub: '' };
        const qty = m.to_stage === 'out_for_delivery' ? `${fmt(m.to_quantity)} ${m.to_unit}` : m.to_stage === 'finished_received' ? `${fmt(Number(m.to_quantity) * KATTA, 0)} designed${Number(m.wear_bangles) > 0 ? `, ${fmt(m.wear_bangles, 0)} broken` : ''}` : formatKatta(Number(m.to_quantity));
        return `${lab.title} ${lab.sub.split(' · ').slice(1).join(' ')}: ${qty}`;
      });
      return { kind, detail };
    };
    const rows: any[] = list.map((b: any) => ({ type: 'move', ...b, ...describe(b), canUndo: latestByColor[b.color.toLowerCase()] === b }));
    const latestDelivery: Record<string, number> = {};
    packageDeliveries.forEach((d: any) => { latestDelivery[d.package_id] = Math.max(latestDelivery[d.package_id] || 0, Number(d.id)); });
    packageDeliveries.forEach((d: any) => {
      const pkg = packages.find((p: any) => Number(p.id) === Number(d.package_id));
      rows.push({ type: 'package', id: `pkg-${d.id}`, deliveryId: d.id, createdAt: d.created_at, date: d.delivered_at, kind: `${pkg?.package_type || 'Package'} ${pkg ? packageIndex(pkg) : ''} delivered`, detail: [`${fmt(d.quantity)} ${pkg?.package_type || 'package'}${Number(d.quantity) === 1 ? '' : 's'}`], canUndo: latestDelivery[d.package_id] === Number(d.id) });
    });
    return rows.sort((a: any, b: any) => String(b.createdAt).localeCompare(String(a.createdAt)));
  })();

  const undo = async (row: any) => {
    setBusy(true);
    const result = row.type === 'package'
      ? await rpc('edit_latest_churi_work_order_package_delivery', { p_delivery_id: Number(row.deliveryId), p_quantity: 0, p_delivered_at: today(), p_undo: true })
      : await rpc('edit_latest_churi_workflow_color_batch', { p_batch_id: row.batchId, p_color: row.color, p_moved_at: today(), p_moves: [], p_undo: true });
    setBusy(false);
    if (result.error) { notify(result.error.message); return; }
    notify('Last step undone.'); await onSaved();
  };

  const money3 = [
    { label: 'Quoted', value: Number(summary.quoted_amount), note: 'Order amount' },
    { label: 'Delivered', value: Number(summary.delivered_value), note: 'Value sent so far' },
    { label: 'Cost so far', value: Number(summary.cost_so_far), note: `Estimate ${money(Number(summary.estimated_cost))}` },
    { label: 'Paid', value: Number(summary.paid_amount), note: 'Received' },
    { label: 'Due', value: Number(summary.pending_amount), note: 'Still to collect', tone: Number(summary.pending_amount) > 0.000001 ? 'due' : 'ok' },
  ];

  return <div className="co-detail">
    <div className="co-detail-head">
      <button className="secondary" onClick={onBack}><ArrowLeft size={14} /> All orders</button>
      <div><span className="eyebrow">ORDER #{orderId} · {displayDate(summary.order_date)}</span><h2>{summary.party_name}</h2><p>{summary.order_description || (Number(summary.design_count) > 1 ? `${summary.design_count} designs` : summary.design)}</p></div>
      <span className={`co-status ${summary.fully_delivered ? 'done' : ''}`}>{summary.fully_delivered ? 'Delivered' : 'In progress'}</span>
    </div>

    <section className="co-money">{money3.map(item => <article key={item.label} className={item.tone ? `co-${item.tone}` : ''}><small>{item.label}</small><b>{money(item.value)}</b><span>{item.note}</span></article>)}
      {Number(summary.pending_amount) > 0.000001 && <button className="secondary" onClick={() => onPayment(summary)}><Wallet size={14} /> Record payment</button>}
    </section>
    <details className="co-cost-breakdown"><summary>Cost breakdown</summary><div>
      <span>Katta from stock ({formatKatta(Number(summary.katta_taken))})</span><b>{money(Number(summary.katta_cost))}</b>
      <span>Karigar labour + thekedari</span><b>{money(Number(summary.labour_cost))}</b>
      <span>Deducted from karigar</span><b>{money(Number(summary.karigar_deductions))}</b>
      <span>Design material (issued + bought − returned)</span><b>{money(Number(summary.material_cost))}</b>
      <span>Packing for delivered items</span><b>{money(Number(summary.packing_cost))}</b>
    </div></details>

    <section className="co-actions">
      <button className="primary" disabled={busy || !canAllocate} onClick={() => setModal('allocate')}><Package size={14} /> Take Katta from stock</button>
      <button className="secondary" disabled={busy || !canSend} onClick={() => setModal('send')}><ArrowRight size={14} /> Send to karigar</button>
      <button className="secondary" disabled={busy || !canReceive} onClick={() => setModal('receive')}><ArrowDownLeft size={14} /> Receive from karigar</button>
      <button className="secondary" disabled={busy || !canDeliver} onClick={() => setModal('deliver')}><Truck size={14} /> Deliver</button>
    </section>

    <section className="panel co-board">
      <div className="co-table-wrap"><table className="co-table co-stage-table"><thead><tr><th>Item</th><th>Ordered</th>{STAGES.map(stage => <th key={stage.id}>{stage.label}<small>{stage.hint}</small></th>)}</tr></thead>
        <tbody>
          {lines.map((line: any) => { const lab = lineLabel(line); return <tr key={line.id}><td><b>{lab.title}</b><small>{lab.sub}</small></td><td>{line.package_type === '12-Churi Dibbi' ? `${fmt(line.ordered_quantity)} Dibbi` : `${fmt(orderedBangles(line), 0)} bangles`}</td>{STAGES.map(stage => <td key={stage.id}>{cell(line, stage.id)}</td>)}</tr>; })}
          <tr className="co-total-row"><td><b>Total</b></td><td>{fmt(Number(summary.ordered_bangles), 0)} bangles</td>{STAGES.map(stage => <td key={stage.id}>{stageTotal(stage.id)}</td>)}</tr>
        </tbody></table></div>
      {packageBalances.length > 0 && <div className="co-packages">{packageBalances.sort((a: any, b: any) => Number(a.package_id) - Number(b.package_id)).map((p: any) => {
        const pkg = packages.find((x: any) => Number(x.id) === Number(p.package_id));
        const comps = lines.filter((l: any) => Number(l.package_id) === Number(p.package_id));
        return <article key={p.package_id}><div><b>{p.package_type} {pkg ? packageIndex(pkg) : ''}</b><small>{p.package_type === 'Set' ? `Size ${p.size}` : designs.find((d: any) => Number(d.id) === Number(p.design_id))?.name || ''} · {money(Number(p.unit_price_snapshot))} each</small></div>
          <span>{comps.map((c: any) => `${c.package_type === 'Set' ? `${c.design_name_snapshot} ` : ''}${c.color} ${c.package_type === 'Lunchbox' ? c.size + ' ' : ''}× ${fmt(c.component_bangles_per_package, 0)}`).join(' · ')}</span>
          <strong>{fmt(p.delivered_quantity)} / {fmt(p.ordered_quantity)} delivered<small>{fmt(Math.floor(Number(p.ready_quantity) + 1e-6))} ready to pack</small></strong></article>;
      })}</div>}
    </section>

    <section className="panel co-history"><div className="table-toolbar"><div><b>Order history</b><small>The latest step for each color, and the latest delivery of each package, can be undone.</small></div></div>
      {history.length ? history.map((row: any) => <div className="co-history-row" key={row.id}><span><b>{row.kind}</b><small>{displayDate(row.date)} · {row.detail.join(' · ')}</small></span>{row.canUndo && <button className="secondary" disabled={busy} onClick={() => undo(row)}><RotateCcw size={13} /> Undo</button>}</div>) : <p className="co-empty-text">Nothing recorded yet. Start with “Take Katta from stock”.</p>}
    </section>

    {modal === 'allocate' && <AllocateModal order={order} lines={lines} lineLabel={lineLabel} bangles={bangles} stockFor={stockFor} onClose={() => setModal(null)} onSaved={async () => { setModal(null); await onSaved(); }} notify={notify} rpc={rpc} />}
    {modal === 'send' && <SendModal lines={lines} lineLabel={lineLabel} kattaAt={kattaAt} designOf={designOf} data={data} onClose={() => setModal(null)} onSaved={async () => { setModal(null); await onSaved(); }} notify={notify} rpc={rpc} />}
    {modal === 'receive' && <ReceiveModal assignments={openAssignments} lines={lines} lineLabel={lineLabel} processed={assignmentProcessed} karigarName={karigarName} data={data} onClose={() => setModal(null)} onSaved={async () => { setModal(null); await onSaved(); }} notify={notify} rpc={rpc} />}
    {modal === 'deliver' && <DeliverModal lines={lines} lineLabel={lineLabel} bangles={bangles} packageBalances={packageBalances} packages={packages} packageIndex={packageIndex} onClose={() => setModal(null)} onSaved={async () => { setModal(null); await onSaved(); }} notify={notify} rpc={rpc} />}
  </div>;
}

function ModalShell({ title, desc, icon, children, onClose, wide = true }: any) {
  return <div className="modal-backdrop" onMouseDown={e => { if (e.target === e.currentTarget) onClose(); }}>
    <section className={`modal co-modal ${wide ? 'co-modal-wide' : ''}`}><button className="modal-close" aria-label="Close" onClick={onClose}><X /></button>
      <div className="section-title"><span className="step-number">{icon}</span><div><h2>{title}</h2><p>{desc}</p></div></div>{children}</section></div>;
}

// Take Katta from stock ----------------------------------------------------
function AllocateModal({ order, lines, lineLabel, bangles, stockFor, onClose, onSaved, notify, rpc }: any) {
  const candidates = lines.filter((l: any) => bangles(l, 'order_received') > 0.000001);
  const suggested = (line: any) => ceilToGanda(bangles(line, 'order_received') / PLANNED_PER_KATTA);
  const [date, setDate] = React.useState(today());
  const [values, setValues] = React.useState<Record<number, number>>(() => {
    const used: Record<string, number> = {};
    return Object.fromEntries(candidates.map((line: any) => {
      const stock = stockFor(line); const k = key(line.bangle_type, line.size, line.color);
      const left = Math.max(0, Number(stock?.available_katta || 0) - (used[k] || 0));
      const take = Math.min(suggested(line), Math.floor(left * GANDA_PER_KATTA + 1e-6) / GANDA_PER_KATTA);
      used[k] = (used[k] || 0) + take;
      return [line.id, take];
    }));
  });
  const [busy, setBusy] = React.useState(false);
  const usedByKey: Record<string, number> = {};
  candidates.forEach((line: any) => { const k = key(line.bangle_type, line.size, line.color); usedByKey[k] = (usedByKey[k] || 0) + (values[line.id] || 0); });
  const overStock = candidates.some((line: any) => usedByKey[key(line.bangle_type, line.size, line.color)] > Number(stockFor(line)?.available_katta || 0) + 0.000001);
  const save = async () => {
    const allocations = candidates.filter((l: any) => (values[l.id] || 0) > 0.000001).map((l: any) => ({ order_line_id: Number(l.id), katta: values[l.id] }));
    if (!allocations.length) { notify('Enter Katta for at least one row.'); return; }
    setBusy(true);
    const { error } = await rpc('allocate_churi_katta_to_order', { p_order_id: Number(order.id), p_moved_at: date, p_allocations: allocations, p_note: '' });
    setBusy(false);
    if (error) { notify(error.message); return; }
    notify('Katta taken from stock for this order.'); await onSaved();
  };
  return <ModalShell title="Take Katta from stock" desc="Katta comes out of stock for the same bangle type, size and color. 1 Katta is planned to give 160 designed bangles." icon={<Package size={15} />} onClose={onClose}>
    <label className="field co-date">Date<input type="date" value={date} onChange={e => setDate(e.target.value)} /></label>
    <div className="co-table-wrap"><table className="co-table"><thead><tr><th>Item</th><th>Still needs</th><th>Suggested</th><th>In stock</th><th>Take</th></tr></thead><tbody>
      {candidates.map((line: any) => { const lab = lineLabel(line); const stock = stockFor(line); return <tr key={line.id}><td><b>{lab.title}</b><small>{lab.sub} · {line.bangle_type}</small></td><td>{fmt(bangles(line, 'order_received'), 0)} bangles</td><td>{formatKatta(suggested(line))}</td><td className={Number(stock?.available_katta || 0) > 0 ? '' : 'co-warn'}>{formatKatta(Number(stock?.available_katta || 0))}</td><td><KattaInput value={values[line.id] || 0} onChange={v => setValues({ ...values, [line.id]: v })} /></td></tr>; })}
    </tbody></table></div>
    {overStock && <p className="co-error">Rows sharing the same type, size and color take more than the stock.</p>}
    <div className="form-actions"><span>Short on stock? Convert more Toda to Katta on the Production page.</span><button className="primary" disabled={busy || overStock} onClick={save}>{busy ? 'Saving…' : 'Take Katta'} <Check size={15} /></button></div>
  </ModalShell>;
}

// Send to karigar ----------------------------------------------------------
function SendModal({ lines, lineLabel, kattaAt, designOf, data, onClose, onSaved, notify, rpc }: any) {
  const candidates = lines.filter((l: any) => kattaAt(l, 'received_in_godown') > 0.000001);
  const [date, setDate] = React.useState(today());
  const [karigarId, setKarigarId] = React.useState('');
  const materialStock = (id: any) => Number((data.materialBalances || []).find((r: any) => Number(r.material_catalog_id) === Number(id))?.available_quantity || 0);
  const materialRows = (line: any, katta: number, previous: any[] = []) => (designOf(line)?.model?.materials || []).filter((m: any) => m.material_catalog_id).map((m: any) => {
    const old = previous.find((p: any) => Number(p.material_catalog_id) === Number(m.material_catalog_id));
    const estimate = Number(m.quantity_per_bangle || 0) * katta * KATTA / Math.max(0.000001, Number(m.pieces_per_unit || 1));
    return { material_catalog_id: Number(m.material_catalog_id), material_name: m.material_name || 'Material', unit: m.purchase_unit, purchase_unit: m.purchase_unit, unit_price: Number(m.unit_price || 0), pieces_per_unit: Number(m.pieces_per_unit || 0), quantity_per_bangle: Number(m.quantity_per_bangle || 0), estimated_quantity: estimate, quantity: old ? old.quantity : Math.round(Math.min(estimate, materialStock(m.material_catalog_id)) * 1000) / 1000 };
  });
  const [rows, setRows] = React.useState<Record<number, any>>(() => Object.fromEntries(candidates.map((l: any) => { const k = kattaAt(l, 'received_in_godown'); return [l.id, { katta: k, materials: materialRows(l, k) }]; })));
  const [busy, setBusy] = React.useState(false);
  const setKatta = (line: any, katta: number) => setRows({ ...rows, [line.id]: { katta, materials: materialRows(line, katta, rows[line.id].materials) } });
  const setMaterial = (line: any, index: number, quantity: any) => setRows({ ...rows, [line.id]: { ...rows[line.id], materials: rows[line.id].materials.map((m: any, i: number) => i === index ? { ...m, quantity } : m) } });
  const save = async () => {
    if (!karigarId) { notify('Choose the karigar.'); return; }
    const moves = candidates.filter((l: any) => rows[l.id].katta > 0.000001).map((l: any) => ({
      order_line_id: Number(l.id), from_quantity: rows[l.id].katta, to_quantity: rows[l.id].katta, wear_quantity: 0, to_unit: 'Katta', karigar_id: Number(karigarId),
      materials: rows[l.id].materials.map((m: any) => ({ ...m, quantity: Number(m.quantity) || 0 })),
    }));
    if (!moves.length) { notify('Enter the Katta to send.'); return; }
    if (candidates.some((l: any) => rows[l.id].katta > kattaAt(l, 'received_in_godown') + 0.000001)) { notify('A row sends more Katta than is ready.'); return; }
    setBusy(true);
    const { error } = await rpc('move_churi_work_order_karigar_stage_batch', { p_to_stage: 'sent_for_designing', p_moved_at: date, p_moves: moves });
    setBusy(false);
    if (error) { notify(error.message); return; }
    notify('Sent to karigar.'); await onSaved();
  };
  return <ModalShell title="Send to karigar" desc="Hand over Katta and the design material. Hand-made material the karigar buys in the market is recorded on the Karigars page." icon={<ArrowRight size={15} />} onClose={onClose}>
    <div className="field-grid"><label className="field">Karigar<select value={karigarId} onChange={e => setKarigarId(e.target.value)}><option value="">Choose karigar</option>{(data.karigars || []).filter((k: any) => k.is_active).map((k: any) => <option key={k.id} value={k.id}>{k.name}</option>)}</select></label><label className="field">Date<input type="date" value={date} onChange={e => setDate(e.target.value)} /></label></div>
    <div className="co-send-rows">{candidates.map((line: any) => {
      const lab = lineLabel(line); const row = rows[line.id]; const design = designOf(line);
      return <section key={line.id} className="co-send-row"><div><b>{lab.title}</b><small>{lab.sub} · {design?.design_type === 'Hand Made Design' ? 'Hand made' : 'Sheet design'} · {formatKatta(kattaAt(line, 'received_in_godown'))} ready</small></div>
        <KattaInput value={row.katta} max={kattaAt(line, 'received_in_godown')} onChange={v => setKatta(line, v)} />
        {row.materials.length > 0 ? <div className="co-material-list">{row.materials.map((m: any, i: number) => <label key={m.material_catalog_id} className="field"><span>{m.material_name}<small>Estimate {fmt(m.estimated_quantity, 3)} {m.unit} · stock {fmt(materialStock(m.material_catalog_id), 3)}</small></span><input type="number" min="0" step="any" value={m.quantity} onChange={e => setMaterial(line, i, e.target.value)} /></label>)}</div> : <small className="co-muted">No tracked material on this design.</small>}
      </section>;
    })}</div>
    <div className="form-actions"><span>Rates for this karigar are fixed when the Katta is sent.</span><button className="primary" disabled={busy || !karigarId} onClick={save}>{busy ? 'Saving…' : 'Send'} <ArrowUpRight size={15} /></button></div>
  </ModalShell>;
}

// Receive from karigar -----------------------------------------------------
function ReceiveModal({ assignments, lines, lineLabel, processed, karigarName, data, onClose, onSaved, notify, rpc }: any) {
  const [date, setDate] = React.useState(today());
  const [busy, setBusy] = React.useState(false);
  const held = (a: any) => {
    const events = (data.materialEvents || []).filter((e: any) => Number(e.assignment_id) === Number(a.id));
    const ids = [...new Set<number>(events.map((e: any) => Number(e.material_catalog_id)))];
    return ids.map(id => {
      const rows = events.filter((e: any) => Number(e.material_catalog_id) === id);
      const qty = rows.reduce((s: number, e: any) => s + Number(e.custody_quantity_delta || 0), 0);
      const value = rows.reduce((s: number, e: any) => s + Number(e.custody_value_delta || 0), 0);
      const cat = (data.materialCatalog || []).find((c: any) => Number(c.id) === id);
      return { material_catalog_id: id, name: cat?.name || 'Material', unit: cat?.purchase_unit || '', held: qty, unitPrice: qty > 0 ? value / qty : 0 };
    }).filter(m => m.held > 0.000001);
  };
  const [forms, setForms] = React.useState<Record<number, any>>(() => Object.fromEntries(assignments.map((a: any) => [a.id, { designed: 0, broken: 0, plain: 0, returns: {} }])));
  const update = (a: any, change: any) => setForms({ ...forms, [a.id]: { ...forms[a.id], ...change } });

  const preview = (a: any) => {
    const f = forms[a.id];
    const remaining = Number(a.assigned_katta) - processed(a);
    const designed = Math.max(0, Number(f.designed) || 0), broken = Math.max(0, Number(f.broken) || 0), plain = Math.max(0, Number(f.plain) || 0);
    const used = (designed + broken) / KATTA + plain;
    const settle = (data.assignmentSettlement || []).find((s: any) => Number(s.assignment_id) === Number(a.id)) || {};
    const handmade = a.design_type_snapshot === 'Hand Made Design';
    const labour = handmade ? designed * Number(a.articles_per_bangle) * Number(a.karigari_per_article) + designed / KATTA * Number(a.labour_rate_per_katta) : designed / KATTA * Number(a.labour_rate_per_katta);
    const totalDesigned = Number(settle.designed_bangles || 0) + designed, totalBroken = Number(settle.broken_bangles || 0) + broken;
    const allowed = (totalDesigned + totalBroken) * Number(a.breakage_allowance_per_katta || 4) / KATTA;
    const excess = Math.max(0, totalBroken - allowed);
    const priorExcess = Math.max(0, Number(settle.broken_bangles || 0) - (Number(settle.designed_bangles || 0) + Number(settle.broken_bangles || 0)) * Number(a.breakage_allowance_per_katta || 4) / KATTA);
    const breakage = (excess - priorExcess) * Number(a.colored_bangle_cost || 0);
    const completes = used >= remaining - 0.000001;
    return { remaining, used, over: used > remaining + 0.000001, labour, allowed, totalBroken, breakage, completes, handmade };
  };

  const save = async () => {
    const active = assignments.filter((a: any) => { const f = forms[a.id]; return Number(f.designed) > 0 || Number(f.broken) > 0 || Number(f.plain) > 0; });
    if (!active.length) { notify('Enter what came back for at least one karigar row.'); return; }
    const bad = active.find((a: any) => preview(a).over);
    if (bad) { notify('Designed, broken and unworked Katta add up to more than the karigar has.'); return; }
    setBusy(true);
    for (const a of active) {
      const f = forms[a.id];
      const returns = held(a).map(m => ({ material_catalog_id: m.material_catalog_id, material_name: m.name, unit: m.unit, returned_quantity: Number(f.returns[m.material_catalog_id] || 0), broken_quantity: 0 })).filter(m => m.returned_quantity > 0);
      const designed = Math.max(0, Number(f.designed) || 0), broken = Math.max(0, Number(f.broken) || 0), plain = Math.max(0, Number(f.plain) || 0);
      if (designed > 0 || broken > 0) {
        const { error } = await rpc('move_churi_work_order_karigar_stage_batch', { p_to_stage: 'finished_received', p_moved_at: date, p_moves: [{
          order_line_id: Number(a.order_line_id), from_quantity: (designed + broken) / KATTA, to_quantity: designed / KATTA, wear_quantity: broken, to_unit: 'Katta', assignment_id: Number(a.id), material_returns: returns,
        }] });
        if (error) { setBusy(false); notify(error.message); return; }
      }
      if (plain > 0) {
        const { error } = await rpc('return_churi_karigar_plain_katta', { p_assignment_id: Number(a.id), p_katta: plain, p_returned_at: date, p_material_returns: designed > 0 || broken > 0 ? [] : returns, p_note: '' });
        if (error) { setBusy(false); notify(error.message); return; }
      }
    }
    setBusy(false); notify('Karigar return recorded and settled.'); await onSaved();
  };

  return <ModalShell title="Receive from karigar" desc="Count designed and broken bangles. Unworked Katta goes back to Katta ready. Labour and deductions are added to the karigar's account." icon={<ArrowDownLeft size={15} />} onClose={onClose}>
    <label className="field co-date">Date<input type="date" value={date} onChange={e => setDate(e.target.value)} /></label>
    <div className="co-send-rows">{assignments.map((a: any) => {
      const line = lines.find((l: any) => Number(l.id) === Number(a.order_line_id)); const lab = line ? lineLabel(line) : { title: '', sub: '' };
      const f = forms[a.id]; const p = preview(a); const materials = held(a);
      return <section key={a.id} className="co-send-row co-receive-row"><div><b>{karigarName(a.karigar_id)} · {lab.title}</b><small>{lab.sub} · {formatKatta(p.remaining)} with karigar ({fmt(p.remaining * KATTA, 0)} bangles)</small></div>
        <div className="co-receive-fields">
          <label className="field">Designed bangles<input type="number" min="0" step="1" value={f.designed} onChange={e => update(a, { designed: e.target.value })} /></label>
          <label className="field">Broken bangles<input type="number" min="0" step="1" value={f.broken} onChange={e => update(a, { broken: e.target.value })} /></label>
          <label className="field">Unworked Katta returned<KattaInput value={Number(f.plain) || 0} max={Math.max(0, p.remaining - ((Number(f.designed) || 0) + (Number(f.broken) || 0)) / KATTA)} onChange={v => update(a, { plain: v })} /></label>
        </div>
        {materials.length > 0 && <div className="co-material-list">{materials.map(m => <label key={m.material_catalog_id} className="field"><span>{m.name} returned unused<small>With karigar {fmt(m.held, 3)} {m.unit}</small></span><input type="number" min="0" max={m.held} step="any" value={f.returns[m.material_catalog_id] ?? ''} onChange={e => update(a, { returns: { ...f.returns, [m.material_catalog_id]: e.target.value } })} /></label>)}</div>}
        <div className={`co-settle-preview ${p.over ? 'bad' : ''}`}>
          <span>Labour <b>{money(p.labour)}</b></span>
          <span>Broken {fmt(p.totalBroken)} · allowed {fmt(p.allowed)} <b>{p.breakage > 0.004 ? `−${money(p.breakage)}` : '₹0'}</b></span>
          {p.completes && !p.handmade && materials.length > 0 && <span>Completes the assignment: sheet material not returned or used is deducted.</span>}
          {p.over && <span>More than the karigar has.</span>}
        </div>
      </section>;
    })}</div>
    <div className="form-actions"><span>Undo from Order history if something was entered wrongly.</span><button className="primary" disabled={busy} onClick={save}>{busy ? 'Saving…' : 'Record return'} <Check size={15} /></button></div>
  </ModalShell>;
}

// Deliver --------------------------------------------------------------------
function DeliverModal({ lines, lineLabel, bangles, packageBalances, packages, packageIndex, onClose, onSaved, notify, rpc }: any) {
  const [date, setDate] = React.useState(today());
  const [busy, setBusy] = React.useState(false);
  const dibbiLines = lines.filter((l: any) => !l.package_id && bangles(l, 'finished_received') >= 12 - 0.000001);
  const readyPackages = packageBalances.filter((p: any) => Number(p.ready_quantity) >= 1 - 0.000001 && Number(p.delivered_quantity) < Number(p.ordered_quantity));
  const deliveredDibbi = (l: any) => bangles(l, 'out_for_delivery') / 12;
  const [dibbis, setDibbis] = React.useState<Record<number, number>>(() => Object.fromEntries(dibbiLines.map((l: any) => [l.id, Math.max(0, Math.min(Math.floor(bangles(l, 'finished_received') / 12 + 1e-6), Number(l.ordered_quantity) - deliveredDibbi(l)))])));
  const [pkgs, setPkgs] = React.useState<Record<number, number>>(() => Object.fromEntries(readyPackages.map((p: any) => [p.package_id, Math.min(Math.floor(Number(p.ready_quantity) + 1e-6), Number(p.ordered_quantity) - Number(p.delivered_quantity))])));
  const save = async () => {
    const moves = dibbiLines.filter((l: any) => (dibbis[l.id] || 0) > 0).map((l: any) => ({ order_line_id: Number(l.id), from_quantity: Math.floor(dibbis[l.id]) * 12 / KATTA, to_quantity: Math.floor(dibbis[l.id]), wear_quantity: 0, to_unit: '12-Churi Dibbi' }));
    const packageMoves = readyPackages.filter((p: any) => (pkgs[p.package_id] || 0) > 0);
    if (!moves.length && !packageMoves.length) { notify('Enter what is being delivered.'); return; }
    if (dibbiLines.some((l: any) => (dibbis[l.id] || 0) * 12 > bangles(l, 'finished_received') + 0.000001)) { notify('A row delivers more dibbis than are finished.'); return; }
    setBusy(true);
    if (moves.length) {
      const { error } = await rpc('move_churi_work_order_stage_batch', { p_to_stage: 'out_for_delivery', p_moved_at: date, p_moves: moves });
      if (error) { setBusy(false); notify(error.message); return; }
    }
    for (const p of packageMoves) {
      const { error } = await rpc('record_churi_work_order_package_delivery', { p_package_id: Number(p.package_id), p_quantity: Math.floor(pkgs[p.package_id]), p_delivered_at: date, p_note: '' });
      if (error) { setBusy(false); notify(error.message); return; }
    }
    setBusy(false); notify('Delivery recorded.'); await onSaved();
  };
  return <ModalShell title="Deliver to customer" desc="Dibbis are delivered by row. A Lunchbox or Set is delivered only when all of its bangles are finished." icon={<Truck size={15} />} onClose={onClose}>
    <label className="field co-date">Date<input type="date" value={date} onChange={e => setDate(e.target.value)} /></label>
    <div className="co-table-wrap"><table className="co-table"><thead><tr><th>Item</th><th>Finished</th><th>Delivered</th><th>Deliver now</th></tr></thead><tbody>
      {dibbiLines.map((l: any) => { const lab = lineLabel(l); return <tr key={l.id}><td><b>{lab.title}</b><small>{lab.sub}</small></td><td>{fmt(bangles(l, 'finished_received') / 12)} Dibbi</td><td>{fmt(deliveredDibbi(l))} / {fmt(l.ordered_quantity)}</td><td><input className="co-num" type="number" min="0" step="1" value={dibbis[l.id] ?? 0} onChange={e => setDibbis({ ...dibbis, [l.id]: Number(e.target.value) })} /> Dibbi</td></tr>; })}
      {readyPackages.map((p: any) => { const pkg = packages.find((x: any) => Number(x.id) === Number(p.package_id)); return <tr key={`p${p.package_id}`}><td><b>{p.package_type} {pkg ? packageIndex(pkg) : ''}</b><small>{p.package_type === 'Set' ? `Size ${p.size}` : 'Complete box'}</small></td><td>{fmt(Math.floor(Number(p.ready_quantity) + 1e-6))} ready</td><td>{fmt(p.delivered_quantity)} / {fmt(p.ordered_quantity)}</td><td><input className="co-num" type="number" min="0" step="1" value={pkgs[p.package_id] ?? 0} onChange={e => setPkgs({ ...pkgs, [p.package_id]: Number(e.target.value) })} /> {p.package_type}</td></tr>; })}
    </tbody></table></div>
    <div className="form-actions"><span>Undo from Order history if needed.</span><button className="primary" disabled={busy} onClick={save}>{busy ? 'Saving…' : 'Record delivery'} <Truck size={15} /></button></div>
  </ModalShell>;
}

// ---------------------------------------------------------------------------
// Orders table for a customer
// ---------------------------------------------------------------------------
export function OrdersTable({ orders, onOpen, onPayment }: any) {
  if (!orders.length) return <div className="customer-empty"><Package /><b>No orders yet</b><span>Use “New order” to add Dibbis, Lunchboxes and Sets.</span></div>;
  const items = (o: any) => [Number(o.dibbis_ordered) > 0 && `${fmt(o.dibbis_ordered)} Dibbi`, Number(o.lunchboxes_ordered) > 0 && `${fmt(o.lunchboxes_ordered)} Lunchbox`, Number(o.sets_ordered) > 0 && `${fmt(o.sets_ordered)} Set`].filter(Boolean).join(' · ');
  return <div className="customer-table-wrap"><table className="customer-orders-table co-orders-table"><thead><tr><th>Order</th><th>Items</th><th>Quoted</th><th>Delivered</th><th>Cost so far</th><th>Paid</th><th>Due</th><th /></tr></thead><tbody>
    {orders.map((o: any) => <tr key={o.order_id}>
      <td><b>#{o.order_id}</b><small>{displayDate(o.order_date)}</small></td>
      <td><b>{items(o) || '—'}</b><small>{Number(o.design_count) > 1 ? `${o.design_count} designs` : o.design}{o.order_description ? ` · ${o.order_description}` : ''}</small></td>
      <td>{money(Number(o.quoted_amount))}</td>
      <td>{money(Number(o.delivered_value))}<small>{o.fully_delivered ? 'All delivered' : `${Math.round(Number(o.delivered_value) / Math.max(1, Number(o.quoted_amount)) * 100)}%`}</small></td>
      <td>{money(Number(o.cost_so_far))}<small>est. {money(Number(o.estimated_cost))}</small></td>
      <td>{money(Number(o.paid_amount))}</td>
      <td><b className={Number(o.pending_amount) > 0.000001 ? 'customer-due' : 'customer-paid'}>{money(Number(o.pending_amount))}</b></td>
      <td className="co-row-actions"><button className="secondary customer-payment-button" onClick={() => onOpen(o)}>Open <ArrowUpRight size={13} /></button>{Number(o.pending_amount) > 0.000001 && <button className="secondary customer-payment-button" onClick={() => onPayment(o)}><Wallet size={13} /> Payment</button>}</td>
    </tr>)}
  </tbody></table></div>;
}

