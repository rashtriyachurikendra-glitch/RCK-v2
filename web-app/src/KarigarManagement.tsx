import React from 'react';
import { ArrowDownLeft, ArrowUpRight, Check, Package, Plus, UserRound, Wallet, X } from 'lucide-react';

const money=(value:number)=>`₹${new Intl.NumberFormat('en-IN',{maximumFractionDigits:2}).format(value||0)}`;
const qty=(value:number)=>new Intl.NumberFormat('en-IN',{maximumFractionDigits:3}).format(value||0);
const today=()=>new Date().toLocaleDateString('en-CA');
const ENTRY_LABELS:Record<string,string>={labour:'Karigari (labour)',thekedari:'Thekedari',material_purchase:'Market purchase',bangle_breakage:'Bangle breakage beyond allowance',material_wastage:'Sheet material wasted',material_breakage:'Broken material',payment:'Payment made',adjustment:'Adjustment'};
function PageHead({kicker,title,desc,action}:any){return <div className="page-head"><div><span className="eyebrow">{kicker}</span><h1>{title}</h1><p>{desc}</p></div>{action}</div>;}

export default function KarigarManagement({data,designs,materialCatalog,onSaved,notify,rpc}:any){
  const [selectedId,setSelectedId]=React.useState<number|null>(null);
  const [name,setName]=React.useState('');
  const [phone,setPhone]=React.useState('');
  const [note,setNote]=React.useState('');
  const [creating,setCreating]=React.useState(false);
  const [purchaseAssignmentId,setPurchaseAssignmentId]=React.useState<number|null>(null);
  const [purchaseMaterialId,setPurchaseMaterialId]=React.useState('');
  const [purchaseQuantity,setPurchaseQuantity]=React.useState('');
  const [purchasePrice,setPurchasePrice]=React.useState('');
  const [purchaseDate,setPurchaseDate]=React.useState(today());
  const [purchaseNote,setPurchaseNote]=React.useState('');
  const [paymentAmount,setPaymentAmount]=React.useState('');
  const [paymentDate,setPaymentDate]=React.useState(today());
  const [paymentNote,setPaymentNote]=React.useState('');
  const [showPayment,setShowPayment]=React.useState(false);
  const [paying,setPaying]=React.useState(false);
  const [busy,setBusy]=React.useState(false);
  const karigars=(data.karigars||[]).filter((row:any)=>row.is_active);
  const selected=karigars.find((row:any)=>row.id===selectedId)||null;
  const account=(data.karigarAccount||[]).filter((row:any)=>row.karigar_id===selectedId);
  const balance=account.reduce((sum:number,row:any)=>sum+Number(row.amount||0),0);
  const assignments=(data.karigarAssignments||[]).filter((row:any)=>row.karigar_id===selectedId).map((assignment:any)=>{
    const order=data.orders.find((row:any)=>row.id===assignment.order_id);
    const line=data.lines.find((row:any)=>row.id===assignment.order_line_id);
    const design=designs.find((row:any)=>row.id===assignment.design_id);
    const deliveries=(data.karigarDeliveries||[]).filter((row:any)=>row.assignment_id===assignment.id);
    const sourceReturned=deliveries.reduce((sum:number,row:any)=>sum+Number(row.source_katta||0),0);
    const finished=deliveries.reduce((sum:number,row:any)=>sum+Number(row.finished_katta||0),0);
    const materials=(data.materialEvents||[]).filter((row:any)=>row.assignment_id===assignment.id);
    const materialIds=[...new Set<number>(materials.map((row:any)=>Number(row.material_catalog_id)).concat((assignment.material_estimates||[]).map((row:any)=>Number(row.material_catalog_id))).filter((id:number)=>id>0))];
    const materialRows=materialIds.map(id=>{
      const events=materials.filter((row:any)=>Number(row.material_catalog_id)===id);
      const estimate=(assignment.material_estimates||[]).find((row:any)=>Number(row.material_catalog_id)===id);
      const latest=events[0];
      const issued=events.filter((row:any)=>row.event_type==='issued').reduce((sum:number,row:any)=>sum+Number(row.quantity),0);
      const purchased=events.filter((row:any)=>row.event_type==='market_purchase').reduce((sum:number,row:any)=>sum+Number(row.quantity),0);
      const returned=events.filter((row:any)=>row.event_type==='returned').reduce((sum:number,row:any)=>sum+Number(row.quantity),0);
      const broken=events.filter((row:any)=>row.event_type==='broken').reduce((sum:number,row:any)=>sum+Number(row.quantity),0);
      const used=events.filter((row:any)=>row.event_type==='consumed').reduce((sum:number,row:any)=>sum+Number(row.quantity),0);
      const held=events.reduce((sum:number,row:any)=>sum+Number(row.custody_quantity_delta||0),0);
      const catalog=(materialCatalog||[]).find((row:any)=>row.id===id);
      return {id,name:latest?.material_name||estimate?.material_name||catalog?.name||'Material',unit:latest?.purchase_unit||estimate?.unit||estimate?.purchase_unit||catalog?.purchase_unit||'',estimate:Number(estimate?.estimated_quantity||0),issued,purchased,returned,broken,used,held,designMaterial:design?.model?.materials?.find((row:any)=>Number(row.material_catalog_id)===id)};
    });
    const settlement=(data.assignmentSettlement||[]).find((row:any)=>Number(row.assignment_id)===Number(assignment.id))||{};
    return {...assignment,order,line,design,deliveries,sourceReturned,finished,settlement,remaining:Math.max(0,Number(assignment.assigned_katta)-sourceReturned),materials:materialRows};
  }).sort((a:any,b:any)=>String(b.created_at).localeCompare(String(a.created_at)));
  const purchaseAssignment=assignments.find((row:any)=>row.id===purchaseAssignmentId)||null;
  const purchaseMaterials=(purchaseAssignment?.material_estimates?.length?purchaseAssignment.material_estimates:purchaseAssignment?.design?.model?.materials||[]).filter((row:any)=>row.material_catalog_id);
  const selectedPurchaseMaterial=purchaseMaterials.find((row:any)=>String(row.material_catalog_id)===purchaseMaterialId);
  const suggestedPurchaseQuantity=(assignment:any,material:any)=>{
    if(!assignment||!material)return 0;
    const current=assignment.materials.find((row:any)=>Number(row.id)===Number(material.material_catalog_id));
    const remainingEstimate=Number(material.estimated_quantity||0)*Number(assignment.remaining||0)/Math.max(0.000001,Number(assignment.assigned_katta||0));
    return Math.max(0,remainingEstimate-Number(current?.held||0));
  };

  const create=async()=>{
    if(!name.trim()){notify('Enter the karigar name.');return;}
    setCreating(true);
    const {data:created,error}=await rpc('create_churi_karigar',{p_name:name.trim(),p_phone:phone.trim(),p_note:note.trim()});
    setCreating(false);
    if(error){notify(error.message);return;}
    setName('');setPhone('');setNote('');setSelectedId(Number(created));notify('Karigar added.');await onSaved();
  };
  const savePurchase=async()=>{
    if(!purchaseAssignment||!purchaseMaterialId||Number(purchaseQuantity)<=0||purchasePrice===''||Number(purchasePrice)<0){notify('Choose a design material and enter the purchased quantity and price.');return;}
    setBusy(true);
    const {error}=await rpc('record_churi_karigar_market_purchase',{p_assignment_id:purchaseAssignment.id,p_material_catalog_id:Number(purchaseMaterialId),p_quantity:Number(purchaseQuantity),p_unit_price:Number(purchasePrice),p_purchased_at:purchaseDate,p_note:purchaseNote});
    setBusy(false);
    if(error){notify(error.message);return;}
    setPurchaseAssignmentId(null);setPurchaseMaterialId('');setPurchaseQuantity('');setPurchasePrice('');setPurchaseNote('');notify('Market purchase added to the karigar account and material custody.');await onSaved();
  };
  const savePayment=async()=>{
    if(!selected||Number(paymentAmount)<=0){notify('Enter a positive payment amount.');return;}
    setPaying(true);
    const {error}=await rpc('record_churi_karigar_payment',{p_karigar_id:selected.id,p_amount:Number(paymentAmount),p_paid_at:paymentDate,p_note:paymentNote});
    setPaying(false);
    if(error){notify(error.message);return;}
    setPaymentAmount('');setPaymentNote('');setShowPayment(false);notify('Karigar payment recorded.');await onSaved();
  };
  const startPurchase=(assignment:any)=>{
    const materials=(assignment.material_estimates||[]).filter((row:any)=>row.material_catalog_id);
    const first=materials[0];
    setPurchaseAssignmentId(assignment.id);setPurchaseMaterialId(first?String(first.material_catalog_id):'');
    setPurchaseQuantity(first?String(suggestedPurchaseQuantity(assignment,first)):'');
    setPurchasePrice(first?String(first.unit_price):'');setPurchaseDate(today());setPurchaseNote('');
  };
  const selectPurchaseMaterial=(assignment:any,id:string)=>{
    setPurchaseMaterialId(id);
    const row=purchaseMaterials.find((item:any)=>String(item.material_catalog_id)===id);
    setPurchasePrice(row?String(row.unit_price):'');
    setPurchaseQuantity(row?String(suggestedPurchaseQuantity(assignment,row)):'');
  };

  return <>
    {purchaseAssignment&&<div className="modal-backdrop" onMouseDown={event=>{if(event.target===event.currentTarget)setPurchaseAssignmentId(null)}}><section className="modal karigar-entry-modal"><button className="modal-close" onClick={()=>setPurchaseAssignmentId(null)} aria-label="Close"><X/></button><span className="eyebrow">HAND MADE MATERIAL</span><h2>Record market purchase</h2><p>Record what {selected?.name} bought for {purchaseAssignment.design?.name||'this order'}. The full amount goes on their account and the quantity stays in their custody until it is returned or used. The suggested quantity is the material estimate for pending Katta, less what is still with the karigar.</p><label className="field">Design material<select value={purchaseMaterialId} onChange={event=>selectPurchaseMaterial(purchaseAssignment,event.target.value)}><option value="">Choose material</option>{purchaseMaterials.map((row:any)=><option key={row.material_catalog_id} value={row.material_catalog_id}>{row.material_name} · {row.purchase_unit}</option>)}</select></label><div className="field-grid"><label className="field">Purchased quantity {selectedPurchaseMaterial&&`(${selectedPurchaseMaterial.purchase_unit})`}<input type="number" min="0.000001" step="any" value={purchaseQuantity} onChange={event=>setPurchaseQuantity(event.target.value)}/></label><label className="field">Actual price per {selectedPurchaseMaterial?.purchase_unit||'unit'}<div className="karigar-money-input"><span>₹</span><input type="number" min="0" step="0.01" value={purchasePrice} onChange={event=>setPurchasePrice(event.target.value)}/></div></label><label className="field">Purchase date<input type="date" value={purchaseDate} onChange={event=>setPurchaseDate(event.target.value)}/></label><label className="field">Total amount<input value={money(Number(purchaseQuantity||0)*Number(purchasePrice||0))} readOnly/></label><label className="field wide">Note<input value={purchaseNote} onChange={event=>setPurchaseNote(event.target.value)} placeholder="Bill or purchase note"/></label></div><div className="form-actions"><span>Returned usable material becomes workshop stock.</span><button className="primary" disabled={busy} onClick={savePurchase}>{busy?'Saving…':'Save purchase'} <ArrowUpRight size={15}/></button></div></section></div>}
    <PageHead kicker="OUTSOURCED WORK" title={selected?selected.name:'Karigars'} desc={selected?'Orders, materials in custody, returns and material account balance.':'Add karigars and follow each outsourced order separately.'} action={selected?<button className="secondary" onClick={()=>setSelectedId(null)}>All karigars</button>:undefined}/>
    {!selected?<div className="karigar-overview"><section className="panel karigar-create"><div className="section-title"><span className="step-number"><Plus size={15}/></span><div><h2>Add a karigar</h2><p>They can be selected when Katta is sent for designing.</p></div></div><div className="field-grid"><label className="field">Name<input value={name} onChange={event=>setName(event.target.value)} placeholder="Karigar name"/></label><label className="field">Phone (optional)<input value={phone} onChange={event=>setPhone(event.target.value)} placeholder="Phone number"/></label><label className="field wide">Note (optional)<input value={note} onChange={event=>setNote(event.target.value)} placeholder="Workshop note"/></label></div><div className="form-actions"><span>Karigars can be assigned to different sizes and colors separately.</span><button className="primary" disabled={creating||!name.trim()} onClick={create}>{creating?'Saving…':'Add karigar'} <Plus size={15}/></button></div></section><section className="karigar-roster">{karigars.length?karigars.map((row:any)=>{const owed=(data.karigarAccount||[]).filter((entry:any)=>entry.karigar_id===row.id).reduce((sum:number,entry:any)=>sum+Number(entry.amount||0),0);const activeAssignments=(data.karigarAssignments||[]).filter((assignment:any)=>assignment.karigar_id===row.id&&!assignment.completed_at).length;return <button className="karigar-roster-card" key={row.id} onClick={()=>setSelectedId(row.id)}><span className="karigar-avatar"><UserRound/></span><span><b>{row.name}</b><small>{row.phone||'No phone'} · {activeAssignments} open assignments</small></span><strong>{money(owed)}</strong></button>}):<div className="panel karigar-empty"><UserRound/><b>No karigars added</b><span>Add a karigar above to assign designing work.</span></div>}</section></div>:<div className="karigar-detail">
      <section className="karigar-summary"><article><small>{balance>=0?'We owe the karigar':'Karigar owes us'}</small><b>{money(Math.abs(balance))}</b><span>Labour, thekedari and market purchases, less deductions and payments</span></article><article><small>Open assignments</small><b>{assignments.filter((row:any)=>row.remaining>0.000001).length}</b><span>Grouped by order, size and color</span></article><article><small>Materials in custody</small><b>{qty(assignments.reduce((sum:number,row:any)=>sum+row.materials.reduce((inner:number,item:any)=>inner+item.held,0),0))}</b><span>Quantity total across material units</span></article></section>
      <section className="panel karigar-account"><div className="table-toolbar"><div><b>Karigar account</b><small>Labour and market purchases add to what we owe; breakage beyond the allowance, wasted sheet material and payments reduce it.</small></div><button className="secondary" onClick={()=>setShowPayment(true)}><Wallet size={15}/> Record payment</button></div>{account.length?<div className="karigar-account-list">{account.map((entry:any)=><div className="karigar-account-row" key={entry.id}><span className={`karigar-account-icon ${Number(entry.amount)>=0?'credit':'debit'}`}>{Number(entry.amount)>=0?<ArrowDownLeft/>:<ArrowUpRight/>}</span><span><b>{ENTRY_LABELS[entry.entry_type]||entry.entry_type.replaceAll('_',' ')}{entry.order_id?` · Order #${entry.order_id}`:''}</b><small>{new Date(`${entry.occurred_at}T00:00:00`).toLocaleDateString('en-IN')}{entry.note?` · ${entry.note}`:''}</small></span><strong className={Number(entry.amount)>=0?'positive-text':'negative-text'}>{Number(entry.amount)>=0?'+':'−'}{money(Math.abs(Number(entry.amount)))}</strong></div>)}</div>:<div className="karigar-empty compact">No account entries yet.</div>}</section>
      <section className="karigar-assignment-list"><div className="karigar-section-heading"><div><h2>Assignments by order</h2><p>Each row keeps its order, size, color, Katta progress and material movement together.</p></div></div>{assignments.length?<div className="karigar-assignment-table-wrap"><table className="karigar-assignment-table"><thead><tr><th>Order</th><th>Design</th><th>Size / color</th><th>Assigned</th><th>Returned</th><th>Breakage</th><th>Earned / deducted</th><th>Pending</th><th>Status</th><th>Materials</th><th>Action</th></tr></thead><tbody>{assignments.map((assignment:any)=><tr key={assignment.id}><td><b>Order #{assignment.order_id}</b><small>{assignment.order?.party_name||assignment.order?.order_description||'Stock production'} · {assignment.order?.order_date?new Date(assignment.order.order_date+'T00:00:00').toLocaleDateString('en-IN'):''}</small></td><td><b>{assignment.design?.name||assignment.order?.design||'No saved design'}</b><small>{assignment.design?.design_type||'Designing'}</small></td><td><b>{assignment.line?.size||'—'}</b><small>{assignment.line?.color||'Color not assigned'}</small></td><td>{qty(Number(assignment.assigned_katta))} Katta</td><td>{qty(Number(assignment.settlement.designed_bangles||0))} designed<br/><small>{Number(assignment.settlement.plain_returned_katta||0)>0?`${qty(Number(assignment.settlement.plain_returned_katta))} Katta unworked returned`:'No unworked Katta returned'}</small></td><td>{qty(Number(assignment.settlement.broken_bangles||0))} broken<br/><small>{qty((Number(assignment.settlement.designed_bangles||0)+Number(assignment.settlement.broken_bangles||0))*Number(assignment.breakage_allowance_per_katta||4)/164)} allowed</small></td><td>{money(Number(assignment.settlement.earned_amount||0))}<br/><small>{Number(assignment.settlement.deducted_amount||0)<0?`−${money(Math.abs(Number(assignment.settlement.deducted_amount)))} deducted`:'No deductions'}</small></td><td><b>{qty(assignment.remaining)} Katta</b></td><td><span className={'assignment-status '+(assignment.remaining>0.000001?'pending':'complete')}>{assignment.remaining>0.000001?'Open':'Complete'}</span></td><td><details className="karigar-material-details"><summary>{assignment.materials.length} material{assignment.materials.length===1?'':'s'}</summary>{assignment.materials.length?<div className="karigar-material-wrap"><table className="karigar-material-table"><thead><tr><th>Material</th><th>Estimate</th><th>Issued</th><th>Purchased</th><th>Returned</th><th>Broken</th><th>Used</th><th>With karigar</th></tr></thead><tbody>{assignment.materials.map((row:any)=><tr key={row.id}><td><b>{row.name}</b><small>{row.unit}</small></td><td>{qty(row.estimate)} {row.unit}</td><td>{qty(row.issued)} {row.unit}</td><td>{qty(row.purchased)} {row.unit}</td><td>{qty(row.returned)} {row.unit}</td><td>{qty(row.broken)} {row.unit}</td><td>{qty(row.used)} {row.unit}</td><td><b>{qty(row.held)} {row.unit}</b></td></tr>)}</tbody></table></div>:<small>No catalog material is recorded.</small>}</details></td><td>{assignment.design?.design_type==='Hand Made Design'&&assignment.remaining>0.000001&&<button className="secondary karigar-purchase-button" onClick={()=>startPurchase(assignment)}><Plus size={14}/> Record purchase</button>}</td></tr>)}</tbody></table></div>:<div className="panel karigar-empty"><Package/><b>No assignments yet</b><span>Assignments appear when Katta moves to Sent for designing.</span></div>}</section>
      </div>}
    {showPayment&&selected&&<div className="modal-backdrop" onMouseDown={event=>{if(event.target===event.currentTarget)setShowPayment(false)}}><section className="modal karigar-entry-modal"><button className="modal-close" onClick={()=>setShowPayment(false)} aria-label="Close"><X/></button><span className="eyebrow">ACCOUNT SETTLEMENT</span><h2>Record payment to {selected.name}</h2><p>{balance>=0?'We owe':'The karigar owes us'}: <b>{money(Math.abs(balance))}</b></p><div className="field-grid"><label className="field">Amount paid<input type="number" min="0.01" step="0.01" value={paymentAmount} onChange={event=>setPaymentAmount(event.target.value)}/></label><label className="field">Payment date<input type="date" value={paymentDate} onChange={event=>setPaymentDate(event.target.value)}/></label><label className="field wide">Note<input value={paymentNote} onChange={event=>setPaymentNote(event.target.value)} placeholder="Payment reference"/></label></div><div className="form-actions"><span>Payments reduce what we owe the karigar.</span><button className="primary" disabled={paying} onClick={savePayment}>{paying?'Saving…':'Save payment'} <Check size={15}/></button></div></section></div>}
  </>;
}
