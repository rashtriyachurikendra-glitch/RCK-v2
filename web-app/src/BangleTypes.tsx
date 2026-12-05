import React from 'react';
import { Check, Gem, Plus, Trash2 } from 'lucide-react';

type BangleType = { name: string; can_buy_precolored: boolean; price_per_toda: number };

// Every bangle type works the same way: it can be renamed, priced, marked as
// available pre-colored, and deleted while nothing uses it yet.
const friendlyError = (error: any, fallback: string) => {
  if (error?.code === '23503') return 'This bangle type is used by a design, an order or stock, so it cannot be deleted.';
  if (error?.code === '23505') return 'A bangle type with this name already exists.';
  return error?.message || fallback;
};

export default function BangleTypes({ types, role, supabase, onSaved, notify }: any) {
  const [name, setName] = React.useState('');
  const [canBuyPrecolored, setCanBuyPrecolored] = React.useState(false);
  const [pricePerToda, setPricePerToda] = React.useState('');
  const [busy, setBusy] = React.useState(false);
  const owner = role === 'owner';

  const add = async () => {
    const trimmedName = name.trim();
    if (!trimmedName || Number(pricePerToda) < 0 || pricePerToda === '') return;
    setBusy(true);
    const { error } = await supabase.from('churi_bangle_types').insert({
      name: trimmedName,
      can_buy_precolored: canBuyPrecolored,
      price_per_toda: Number(pricePerToda),
    });
    setBusy(false);
    if (error) notify(friendlyError(error, 'Could not add the bangle type.'));
    else {
      notify('Bangle type added.');
      setName(''); setPricePerToda(''); setCanBuyPrecolored(false);
      await onSaved();
    }
  };

  const rename = async (type: BangleType, value: string, input: HTMLInputElement) => {
    const next = value.trim();
    if (next === type.name) return;
    if (!next) { input.value = type.name; notify('A bangle type needs a name.'); return; }
    if (!window.confirm(`Rename “${type.name}” to “${next}”? Designs, orders and stock using it will show the new name.`)) { input.value = type.name; return; }
    const { error } = await supabase.from('churi_bangle_types').update({ name: next }).eq('name', type.name);
    if (error) { input.value = type.name; notify(friendlyError(error, 'Could not rename the bangle type.')); }
    else { notify('Bangle type renamed.'); await onSaved(); }
  };

  const remove = async (type: BangleType) => {
    if (!window.confirm(`Delete the bangle type “${type.name}”?`)) return;
    const { error } = await supabase.from('churi_bangle_types').delete().eq('name', type.name);
    if (error) notify(friendlyError(error, 'Could not delete the bangle type.'));
    else { notify('Bangle type removed.'); await onSaved(); }
  };

  const setPrecolored = async (type: BangleType, value: boolean) => {
    const { error } = await supabase.from('churi_bangle_types').update({ can_buy_precolored: value }).eq('name', type.name);
    if (error) notify(friendlyError(error, 'Could not update the bangle type.'));
    else { notify('Bangle type updated.'); await onSaved(); }
  };

  const setTodaPrice = async (type: BangleType, value: string) => {
    const amount = Number(value);
    if (value === '' || !Number.isFinite(amount) || amount < 0 || amount === Number(type.price_per_toda)) return;
    const { error } = await supabase.from('churi_bangle_types').update({ price_per_toda: amount }).eq('name', type.name);
    if (error) notify(friendlyError(error, 'Could not update the Toda rate.'));
    else { notify('Toda rate updated.'); await onSaved(); }
  };

  return <>
    <div className="page-head"><div><span className="eyebrow">WORKSHOP SETTINGS</span><h1>Bangle types</h1><p>Manage the Toda types used in design costing, production and Katta stock.</p></div></div>
    {owner && <section className="panel prices-panel">
      <div className="section-title"><span className="step-number"><Plus size={15}/></span><div><h2>Add a bangle type</h2><p>Mark whether this Toda type can be bought pre-colored. The choice is made separately for each batch.</p></div></div>
      <div className="field-grid">
        <label className="field">Type name<input value={name} onChange={e=>setName(e.target.value)} placeholder="e.g. Lacquered Panali"/></label>
        <label className="field">Price per Toda (₹)<input type="number" min="0" step="0.01" value={pricePerToda} onChange={e=>setPricePerToda(e.target.value)} placeholder="0.00"/></label>
        <label className="field bangle-colored-toggle"><span>Pre-colored purchase available</span><span><input type="checkbox" checked={canBuyPrecolored} onChange={e=>setCanBuyPrecolored(e.target.checked)}/> Allow the pre-colored option</span></label>
      </div>
      <div className="form-actions"><span>The Toda rate is used in design costing and Katta cost. Order colors are entered separately.</span><button className="primary" disabled={busy||!name.trim()||pricePerToda===''||Number(pricePerToda)<0} onClick={add}>{busy?'Saving…':'Add type'} <Check size={15}/></button></div>
    </section>}
    <section className="panel table-panel bangle-type-list">
      <div className="table-toolbar"><div><b>{types.length} bangle types</b><small>{owner?'Change a name or rate and click outside the box to save. A type in use cannot be deleted.':'Only the owner can change bangle types.'}</small></div></div>
      {types.length ? <div className="history-list">{types.map((type:BangleType)=><div className="history-row" key={type.name}>
        <span className="history-icon"><Gem/></span>
        <div className="history-main">{owner?<input className="type-name-input" aria-label="Bangle type name" defaultValue={type.name} onBlur={e=>rename(type,e.target.value,e.target)} onKeyDown={e=>{if(e.key==='Enter')(e.target as HTMLInputElement).blur();}}/>:<b>{type.name}</b>}<small>{type.can_buy_precolored?'Pre-colored purchase allowed':'Coloring plant required'}</small></div>
        {owner ? <>
          <label className="type-capability"><input type="checkbox" checked={type.can_buy_precolored} onChange={e=>setPrecolored(type,e.target.checked)}/> Pre-colored</label>
          <label className="type-rate">₹ <input type="number" min="0" step="0.01" defaultValue={type.price_per_toda} onBlur={e=>setTodaPrice(type,e.target.value)} onKeyDown={e=>{if(e.key==='Enter')(e.target as HTMLInputElement).blur();}}/> / Toda</label>
          <button className="danger" onClick={()=>remove(type)} title="Delete type" aria-label={`Delete ${type.name}`}><Trash2 size={14}/></button>
        </> : <span className="type-rate">₹ {Number(type.price_per_toda||0)} / Toda</span>}
      </div>)}</div> : <div className="loading compact">No bangle types have been added.</div>}
    </section>
  </>;
}
