import React from 'react';
import { Check, Gem, Plus, Trash2 } from 'lucide-react';

type BangleType = { name: string; can_buy_precolored: boolean; price_per_toda: number };

export default function BangleTypes({ types, prices, role, supabase, onSaved, notify }: any) {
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
    if (error) notify(error.message);
    else {
      notify('Bangle type added.');
      setName(''); setPricePerToda(''); setCanBuyPrecolored(false);
      await onSaved();
    }
  };

  const remove = async (type: BangleType) => {
    const { error } = await supabase.from('churi_bangle_types').delete().eq('name', type.name);
    if (error) notify(error.message);
    else { notify('Bangle type removed.'); await onSaved(); }
  };

  const setPrecolored = async (type: BangleType, value: boolean) => {
    const { error } = await supabase.from('churi_bangle_types').update({ can_buy_precolored: value }).eq('name', type.name);
    if (error) notify(error.message);
    else { notify('Bangle type updated.'); await onSaved(); }
  };

  const setTodaPrice = async (type: BangleType, value: string) => {
    const amount = Number(value);
    if (!Number.isFinite(amount) || amount < 0 || amount === Number(type.price_per_toda)) return;
    const { error } = await supabase.from('churi_bangle_types').update({ price_per_toda: amount }).eq('name', type.name);
    if (error) notify(error.message);
    else { notify('Toda rate updated.'); await onSaved(); }
  };

  return <>
    <div className="page-head"><div><span className="eyebrow">WORKSHOP SETTINGS</span><h1>Bangle types</h1><p>Manage the Toda types used in design costing and production.</p></div></div>
    {owner && <section className="panel prices-panel">
      <div className="section-title"><span className="step-number"><Plus size={15}/></span><div><h2>Add a bangle type</h2><p>Mark whether this Toda type can be bought pre-colored. The choice is made separately for each order or batch.</p></div></div>
      <div className="field-grid">
        <label className="field">Type name<input value={name} onChange={e=>setName(e.target.value)} placeholder="e.g. Lacquered Panali"/></label>
        <label className="field">Price per Toda (₹)<input type="number" min="0" step="0.01" value={pricePerToda} onChange={e=>setPricePerToda(e.target.value)} placeholder="0.00"/></label>
        <label className="field bangle-colored-toggle"><span>Pre-colored purchase available</span><span><input type="checkbox" checked={canBuyPrecolored} onChange={e=>setCanBuyPrecolored(e.target.checked)}/> Allow the pre-colored option</span></label>
      </div>
      <div className="form-actions"><span>The Toda rate is used in design costing. Order colors are entered separately.</span><button className="primary" disabled={busy||!name.trim()||pricePerToda===''||Number(pricePerToda)<0} onClick={add}>{busy?'Saving…':'Add type'} <Check size={15}/></button></div>
    </section>}
    <section className="panel table-panel bangle-type-list">
      <div className="table-toolbar"><div><b>{types.length} bangle types</b><small>Used to estimate Toda requirements</small></div></div>
      {types.length ? <div className="history-list">{types.map((type:BangleType)=><div className="history-row" key={type.name}>
        <span className="history-icon"><Gem/></span><div className="history-main"><b>{type.name}</b><small>{type.can_buy_precolored?'Pre-colored purchase allowed':'Coloring plant required'}</small></div>
        {owner && <><label className="type-capability"><input type="checkbox" checked={type.can_buy_precolored} onChange={e=>setPrecolored(type,e.target.checked)}/> Pre-colored</label>{prices.some((price:any)=>price.key===`${type.name.toLowerCase()}_toda`)?<span className="type-rate">₹ {prices.find((price:any)=>price.key===`${type.name.toLowerCase()}_toda`)?.value} / Toda · Global prices</span>:<label className="type-rate">₹ <input type="number" min="0" step="0.01" defaultValue={type.price_per_toda} onBlur={e=>setTodaPrice(type,e.target.value)}/> / Toda</label>}</>}
        {owner && !['Panali','Chaupela'].includes(type.name) && <button className="danger" onClick={()=>remove(type)} title="Remove type"><Trash2 size={14}/></button>}
      </div>)}</div> : <div className="loading compact">No bangle types have been added.</div>}
    </section>
  </>;
}
