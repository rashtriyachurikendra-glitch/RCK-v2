import React from 'react';
import { createRoot } from 'react-dom/client';
import { createClient, type SupabaseClient } from '@supabase/supabase-js';
import { Activity, ArrowDownLeft, ArrowUpRight, Boxes, Check, ChevronDown, CircleHelp, ClipboardList, Gem, LayoutDashboard, LogOut, Menu, Package, Plus, Settings2, ShieldCheck, Sparkles, Tags, Trash2, UsersRound, X } from 'lucide-react';
import './style.css';
import './calculation.css';
import './orders.css';
import OrderTracking from './OrderTracking';
import ChuriInventory from './ChuriInventory';
import BangleTypes from './BangleTypes';
import KarigarManagement from './KarigarManagement';
import Customers from './Customers';
import { buildChuriStageStock } from './churiModel';

const url = import.meta.env.VITE_SUPABASE_URL as string | undefined;
const publishableKey = import.meta.env.VITE_SUPABASE_PUBLISHABLE_KEY as string | undefined;
const supabase: SupabaseClient | null = url && publishableKey ? createClient(url, publishableKey) : null;
const fmt = (n: number) => new Intl.NumberFormat('en-IN', { maximumFractionDigits: 2 }).format(n || 0);
const money = (n: number) => `₹${fmt(n)}`;
const KATTA_BANGLES = 164;
type Section = 'Overview' | 'Design costing' | 'Saved designs' | 'Customers & orders' | 'Production' | 'Karigars' | 'Inventory' | 'Bangle types' | 'Global prices' | 'Price history';
type Price = { key: string; label: string; value: number; unit: string };
type BangleType = { name: string; can_buy_precolored: boolean; price_per_toda: number };
type Design = { id: number; name: string; design_type: string; bangle_type: string; model: Record<string, any>; updated_at: string };
type CostingMaterial = { id: number; name: string; purchase_unit: 'kg' | 'sheet'; unit_price: number; pieces_per_unit: number; updated_at: string };
type DesignMaterial = { material_catalog_id: number | null; material_name: string; purchase_unit: 'kg' | 'sheet'; unit_price: number; pieces_per_unit: number; quantity_per_bangle: number; cost_per_bangle: number; derived_cost: number };
type Tx = { id: number; category: string; item_name: string; size: string | null; unit: string; quantity: number; direction: number; note: string; created_at: string; rhinestone_type?: string | null; color?: string | null };

function App() {
  const [session, setSession] = React.useState<any>(null);
  const [section, setSection] = React.useState<Section>('Overview');
  const [email, setEmail] = React.useState('');
  const [password, setPassword] = React.useState('');
  const [busy, setBusy] = React.useState(false);
  const [notice, setNotice] = React.useState('');
  const [isStaff, setIsStaff] = React.useState<boolean | null>(null);
  const [staffRole, setStaffRole] = React.useState('staff');
  const [prices, setPrices] = React.useState<Price[]>([]);
  const [bangleTypes, setBangleTypes] = React.useState<BangleType[]>([]);
  const [designs, setDesigns] = React.useState<Design[]>([]);
  const [costingMaterials, setCostingMaterials] = React.useState<CostingMaterial[]>([]);
  const [txs, setTxs] = React.useState<Tx[]>([]);
  const [rhinestones, setRhinestones] = React.useState<any[]>([]);
  const [churi, setChuri] = React.useState<any>({ orders: [], lines: [], packages: [], packageDeliveries: [], packageBalances: [], finishedPackageStock: [], movements: [], stageInventory: [], advance: [], advanceOrders: [], purchaseLines: [], supplierReceipts: [], coloringBatches: [], coloringReturns: [], stockTransfers: [], stockColorParcha: [], stockColorReceipts: [], cancellations: [], karigars: [], karigarAssignments: [], karigarDeliveries: [], materialEvents: [], karigarAccount: [], materialBalances: [], materialCatalog: [], customers: [], customerAccount: [], customerBalances: [], customerOrderBalances: [], kattaStock: [], orderSummaries: [], assignmentSettlement: [] });
  const [customerPageId, setCustomerPageId] = React.useState<number | null>(null);
  const manageCustomers = (customerId?: number | null) => { setCustomerPageId(customerId ? Number(customerId) : null); setSection('Customers & orders'); };
  const [mobileNav, setMobileNav] = React.useState(false);

  React.useEffect(() => {
    if (!supabase) return;
    supabase.auth.getSession().then(({ data }) => setSession(data.session));
    const { data } = supabase.auth.onAuthStateChange((_event, value) => setSession(value));
    return () => data.subscription.unsubscribe();
  }, []);

  const load = React.useCallback(async () => {
    if (!supabase || !session) return;
    const [staff, p, d, bt, t, r, wo, wl, workPackages, packageDeliveries, packageBalances, finishedPackageStock, wm, advance, advanceOrders, purchaseLines, supplierReceipts, coloringBatches, coloringReturns, colorParcha, finishedStock, stockTransfers, stockColorParcha, stockColorReceipts, cancellations, stageInventory, cm, karigars, karigarAssignments, karigarDeliveries, materialEvents, karigarAccount, materialBalances, customers, customerAccount, customerBalances, customerOrderBalances, kattaStock, orderSummaries, assignmentSettlement] = await Promise.all([
      supabase.from('staff').select('role').eq('user_id', session.user.id).maybeSingle(),
      supabase.from('global_prices').select('*').order('key'),
      supabase.from('designs').select('id,name,design_type,bangle_type,model,updated_at').order('updated_at', { ascending: false }),
      supabase.from('churi_bangle_types').select('name,can_buy_precolored,price_per_toda').order('name'),
      supabase.from('inventory_transactions').select('*').order('created_at', { ascending: false }).limit(100),
      supabase.from('inventory_rhinestone_items').select('material_name,rhinestone_type,color,gurus_per_packet'),
      supabase.from('churi_work_orders').select('*').order('order_date', { ascending: false }),
      supabase.from('churi_work_order_lines').select('*').order('id'),
      supabase.from('churi_work_order_packages').select('*').order('id'),
      supabase.from('churi_work_order_package_deliveries').select('*').order('created_at'),
      supabase.from('churi_work_order_package_balances').select('*').order('package_id'),
      supabase.from('churi_finished_package_inventory').select('*').order('package_id'),
      supabase.from('churi_workflow_movements').select('*').order('created_at'),
      supabase.from('churi_advance_stock').select('*').order('received_date', { ascending: false }),
      supabase.from('churi_order_groups').select('*').order('order_date', { ascending: false }),
      supabase.from('churi_purchase_orders').select('*').order('ordered_at', { ascending: false }),
      supabase.from('churi_order_receipts').select('*').order('received_at', { ascending: false }),
      supabase.from('churi_coloring_batches').select('*').order('sent_at', { ascending: false }),
      supabase.from('churi_coloring_receipts').select('*').order('received_at', { ascending: false }),
      supabase.from('churi_color_parcha').select('*').order('parcha_date', { ascending: false }),
      supabase.from('churi_finished_stock').select('*').order('received_date', { ascending: false }),
      supabase.from('churi_stock_transfers').select('*').order('moved_at', { ascending: false }),
      supabase.from('churi_stock_color_parcha').select('*').order('parcha_date', { ascending: false }),
      supabase.from('churi_stock_color_receipts').select('*').order('received_date', { ascending: false }),
      supabase.from('churi_workflow_cancellations').select('*').order('cancelled_at', { ascending: false }),
      supabase.from('churi_inventory_stage_balances').select('*').order('stage_position').order('order_id').order('size'),
      supabase.from('costing_material_catalog').select('id,name,purchase_unit,unit_price,pieces_per_unit,updated_at').order('name'),
      supabase.from('churi_karigars').select('*').order('name'),
      supabase.from('churi_karigar_assignments').select('*').order('created_at', { ascending: false }),
      supabase.from('churi_karigar_deliveries').select('*').order('created_at'),
      supabase.from('costing_material_inventory_events').select('*').order('created_at'),
      supabase.from('churi_karigar_account_entries').select('*').order('occurred_at', { ascending: false }).order('id', { ascending: false }),
      supabase.from('costing_material_inventory_balances').select('*'),
      supabase.from('churi_customers').select('*').order('name'),
      supabase.from('churi_customer_account_entries').select('*').order('occurred_at', { ascending: false }).order('id', { ascending: false }),
      supabase.from('churi_customer_account_balances').select('*'),
      supabase.from('churi_customer_order_balances').select('*').order('order_date', { ascending: false }),
      supabase.from('churi_katta_stock_balances').select('*').order('bangle_type').order('color_key').order('size_key'),
      supabase.from('churi_customer_order_summary').select('*').order('order_date', { ascending: false }),
      supabase.from('churi_karigar_assignment_settlement').select('*'),
    ]);
    setIsStaff(!!staff.data);
    setStaffRole(staff.data?.role || 'staff');
    setPrices((p.data || []) as Price[]);
    setBangleTypes((bt.data || []) as BangleType[]);
    setDesigns((d.data || []) as Design[]);
    setCostingMaterials((cm.data || []) as CostingMaterial[]);
    setTxs((t.data || []) as Tx[]);
    setRhinestones(r.data || []);
    setChuri({ orders: wo.data || [], lines: wl.data || [], packages: workPackages.data || [], packageDeliveries: packageDeliveries.data || [], packageBalances: packageBalances.data || [], finishedPackageStock: finishedPackageStock.data || [], movements: wm.data || [], stageInventory: stageInventory.data || [], advance: advance.data || [], advanceOrders: advanceOrders.data || [], purchaseLines: purchaseLines.data || [], supplierReceipts: supplierReceipts.data || [], coloringBatches: coloringBatches.data || [], coloringReturns: coloringReturns.data || [], finishedStock: finishedStock.data || [], stockTransfers: stockTransfers.data || [], stockColorParcha: stockColorParcha.data || [], stockColorReceipts: stockColorReceipts.data || [], cancellations: cancellations.data || [], karigars: karigars.data || [], karigarAssignments: karigarAssignments.data || [], karigarDeliveries: karigarDeliveries.data || [], materialEvents: materialEvents.data || [], karigarAccount: karigarAccount.data || [], materialBalances: materialBalances.data || [], materialCatalog: cm.data || [], customers: customers.data || [], customerAccount: customerAccount.data || [], customerBalances: customerBalances.data || [], customerOrderBalances: customerOrderBalances.data || [], kattaStock: kattaStock.data || [], orderSummaries: orderSummaries.data || [], assignmentSettlement: assignmentSettlement.data || [] });
    const err = staff.error || p.error || d.error || bt.error || t.error || r.error || wo.error || wl.error || workPackages.error || packageDeliveries.error || packageBalances.error || finishedPackageStock.error || wm.error || advance.error || advanceOrders.error || purchaseLines.error || supplierReceipts.error || coloringBatches.error || coloringReturns.error || colorParcha.error || finishedStock.error || stockTransfers.error || stockColorParcha.error || stockColorReceipts.error || cancellations.error || stageInventory.error || cm.error || karigars.error || karigarAssignments.error || karigarDeliveries.error || materialEvents.error || karigarAccount.error || materialBalances.error || customers.error || customerAccount.error || customerBalances.error || customerOrderBalances.error || kattaStock.error || orderSummaries.error || assignmentSettlement.error;
    if (err) setNotice(err.message);
  }, [session]);
  React.useEffect(() => { load(); }, [load]);

  const auth = async (mode: 'signin' | 'signup') => {
    if (!supabase) return;
    setBusy(true); setNotice('');
    const result = mode === 'signin'
      ? await supabase.auth.signInWithPassword({ email, password })
      : await supabase.auth.signUp({ email, password });
    setBusy(false);
    if (result.error) setNotice(result.error.message);
    else if (mode === 'signup' && !result.data.session) setNotice('Check your email to confirm your account, then sign in.');
  };
  const signOut = async () => { await supabase?.auth.signOut(); setSession(null); setIsStaff(null); };
  const claimWorkshop = async () => {
    if (!supabase) return;
    setBusy(true); const { error } = await supabase.rpc('claim_workshop'); setBusy(false);
    if (error) setNotice(error.message); else { setNotice('Workshop claimed. Welcome!'); await load(); }
  };
  const [clearingData,setClearingData]=React.useState(false);
  const clearWorkshopData=async()=>{
    if(!supabase)return;
    setClearingData(true);
    const {error}=await supabase.rpc('clear_workshop_orders_and_inventory');
    setClearingData(false);
    if(error){setNotice(error.message);return;}
    setNotice('All orders and inventory have been cleared.');
    await load();
  };

  if (!supabase) return <Setup />;
  if (!session) return <Login email={email} setEmail={setEmail} password={password} setPassword={setPassword} busy={busy} notice={notice} auth={auth} />;
  if (isStaff === null) return <div className="loading"><span className="loader"/> Connecting to your workshop…</div>;
  if (!isStaff) return <main className="gate"><div className="brand-mark"><Gem/></div><span className="eyebrow">WORKSHOP ACCESS</span><h1>You’re signed in</h1><p>{notice || 'Your account is not linked to this workshop yet.'}</p><div className="gate-actions"><button className="primary" onClick={claimWorkshop} disabled={busy}>{busy ? 'Checking…' : 'Set up this workshop'}</button><button className="quiet" onClick={signOut}>Sign out</button></div><small>The first account to set up becomes the workshop owner.</small></main>;

  const nav: { label: Section; icon: React.ReactNode }[] = [
    { label: 'Overview', icon: <LayoutDashboard/> }, { label: 'Design costing', icon: <Sparkles/> },
    { label: 'Saved designs', icon: <Tags/> }, { label: 'Customers & orders', icon: <UsersRound/> }, { label: 'Production', icon: <ClipboardList/> }, { label: 'Karigars', icon: <UsersRound/> }, { label: 'Inventory', icon: <Boxes/> },
    { label: 'Bangle types', icon: <Gem/> },
    { label: 'Global prices', icon: <Settings2/> }, { label: 'Price history', icon: <Activity/> },
  ];
  return <div className="app-shell">
    <aside className={`sidebar ${mobileNav ? 'open' : ''}`}>
      <div className="brand"><div className="brand-mark"><Gem/></div><div><strong>Glass Bangle</strong><span>WORKSHOP MANAGER</span></div><button className="close-nav" onClick={() => setMobileNav(false)}><X/></button></div>
      <span className="nav-caption">WORKSPACE</span>
      <nav>{nav.map(item => <button key={item.label} className={`nav-item ${section === item.label ? 'active' : ''}`} onClick={() => { setSection(item.label); setMobileNav(false); }}><span>{item.icon}</span>{item.label}{item.label === 'Design costing' && <Plus className="nav-plus"/>}</button>)}</nav>
      <div className="sidebar-bottom"><div className="sync-note"><span className="online-dot"/><span>Shared workshop data<br/><small>Synced across your devices</small></span></div><button className="profile" onClick={signOut}><span className="avatar">{session.user.email?.[0]?.toUpperCase()}</span><span className="profile-text"><b>{session.user.email}</b><small>Workshop staff</small></span><LogOut size={16}/></button></div>
    </aside>
    {mobileNav && <button className="scrim" onClick={() => setMobileNav(false)} aria-label="Close menu"/>}
    <main className="main-area"><header className="topbar"><button className="menu-button" onClick={() => setMobileNav(true)}><Menu/></button><div className="breadcrumbs">Workshop <span>/</span> <b>{section}</b></div><div className="top-actions"><span className="top-status"><span className="online-dot"/> All changes saved</span><button className="help-button" title="Workshop guide"><CircleHelp/></button></div></header>
      <div className="content">{section === 'Overview' && <Overview designs={designs} txs={txs} rhinestones={rhinestones} setSection={setSection} staffRole={staffRole} onClear={clearWorkshopData} clearing={clearingData} />}{section === 'Design costing' && <Costing prices={prices} designs={designs} bangleTypes={bangleTypes} materialCatalog={costingMaterials} onCatalogChanged={load} onSaved={load} notify={setNotice} />}{section === 'Saved designs' && <DesignList designs={designs} prices={prices} bangleTypes={bangleTypes} materialCatalog={costingMaterials} onSaved={load} notify={setNotice} />}{section === 'Production' && <OrderTracking data={churi} designs={designs} bangleTypes={bangleTypes} onSaved={load} notify={setNotice} onManageCustomers={manageCustomers} rpc={(fn:string,args:any)=>supabase!.rpc(fn,args)} />}{section === 'Customers & orders' && <Customers data={churi} designs={designs} defaultSelectedId={customerPageId} onSaved={load} notify={setNotice} rpc={(fn:string,args:any)=>supabase!.rpc(fn,args)} />}{section === 'Karigars' && <KarigarManagement data={churi} designs={designs} materialCatalog={costingMaterials} onSaved={load} notify={setNotice} rpc={(fn:string,args:any)=>supabase!.rpc(fn,args)} />}{section === 'Inventory' && <Inventory txs={txs} rhinestones={rhinestones} bangleTypes={bangleTypes} churi={churi} materialCatalog={costingMaterials} onSaved={load} notify={setNotice} rpc={(fn:string,args:any)=>supabase!.rpc(fn,args)} />}{section === 'Bangle types' && <BangleTypes types={bangleTypes} prices={prices} role={staffRole} supabase={supabase} onSaved={load} notify={setNotice} />}{section === 'Global prices' && <GlobalPrices prices={prices} onSaved={load} notify={setNotice} role={staffRole} />}{section === 'Price history' && <History/>}</div>
    </main>
    {notice && <div className="toast" role="status"><span>{notice}</span><button onClick={() => setNotice('')}><X size={15}/></button></div>}
  </div>;
}

function Setup() { return <main className="gate"><div className="brand-mark"><Gem/></div><span className="eyebrow">ONE-TIME SETUP</span><h1>Connect your workshop</h1><p>Add the Supabase project URL and publishable key to <code>web-app/.env</code>, then restart this app.</p><div className="setup-card"><b>Supabase connection</b><span>Project URL</span><code>VITE_SUPABASE_URL=…</code><span>Publishable key</span><code>VITE_SUPABASE_PUBLISHABLE_KEY=…</code></div><small>Use the publishable key from your Supabase project settings.</small></main>; }
function Login(p: any) { return <main className="login-wrap"><section className="login-art"><div className="art-orbit orbit-a"/><div className="art-orbit orbit-b"/><div className="art-icon"><Gem size={35}/></div><span className="eyebrow">BUILT FOR YOUR WORKSHOP</span><h1>Good work,<br/>beautifully managed.</h1><p>Keep designs, prices and stock together. Pick up where you left off, on any device.</p><div className="art-footer"><span className="online-dot"/> Your workshop, in sync</div></section><section className="login-panel"><div className="login-brand"><div className="brand-mark"><Gem/></div><div><b>Glass Bangle</b><small>WORKSHOP MANAGER</small></div></div><div className="login-form"><span className="eyebrow">WELCOME BACK</span><h2>Sign in to your workshop</h2><p>Use your workshop account to continue.</p><label>Email address<input type="email" autoComplete="email" value={p.email} onChange={e => p.setEmail(e.target.value)} placeholder="you@example.com"/></label><label>Password<input type="password" autoComplete="current-password" value={p.password} onChange={e => p.setPassword(e.target.value)} placeholder="Enter your password" onKeyDown={(e: any) => e.key === 'Enter' && p.auth('signin')}/></label>{p.notice && <div className="inline-notice">{p.notice}</div>}<button className="primary full" disabled={p.busy || !p.email || !p.password} onClick={() => p.auth('signin')}>{p.busy ? 'Please wait…' : 'Sign in'} <ArrowUpRight size={16}/></button><button className="signup-link" disabled={p.busy || !p.email || !p.password} onClick={() => p.auth('signup')}>New to the workshop? <b>Create an account</b></button><small className="login-security"><ShieldCheck size={15}/> Private access for workshop staff</small></div></section></main>; }

function PageHead({ kicker, title, desc, action }: any) { return <div className="page-head"><div><span className="eyebrow">{kicker}</span><h1>{title}</h1><p>{desc}</p></div>{action}</div>; }
function Overview({ designs, txs, rhinestones, setSection, staffRole, onClear, clearing }: any) {
  const total = txs.reduce((s: number, r: Tx) => s + r.quantity * r.direction, 0);
  return <><PageHead kicker="YOUR WORKSHOP AT A GLANCE" title="Good morning" desc="Here’s what’s happening in your workshop today." action={<button className="primary" onClick={() => setSection('Design costing')}><Plus size={17}/> New design</button>}/><div className="stats-grid"><Stat icon={<Tags/>} label="Saved designs" value={designs.length} foot="Your costing library" tone="lavender"/><Stat icon={<Boxes/>} label="Stock entries" value={txs.length} foot="Recorded transactions" tone="mint"/><Stat icon={<Gem/>} label="Recent stock added" value={fmt(txs.filter((x:Tx) => x.direction === 1).length)} foot="Positive stock entries" tone="peach"/></div><div className="home-grid"><section className="panel quick-panel"><div className="panel-heading"><div><span className="eyebrow">GET STARTED</span><h2>What would you like to do?</h2></div></div><div className="quick-grid"><Quick icon={<Sparkles/>} title="Cost a design" detail="Work out material and selling prices" click={() => setSection('Design costing')}/><Quick icon={<Package/>} title="Add stock" detail="Record a new stock purchase" click={() => setSection('Inventory')}/><Quick icon={<Settings2/>} title="Update prices" detail="Change shared workshop rates" click={() => setSection('Global prices')}/></div></section><section className="panel activity-panel"><div className="panel-heading"><div><span className="eyebrow">RECENT ACTIVITY</span><h2>Latest stock entries</h2></div><button className="text-link" onClick={() => setSection('Inventory')}>View inventory <ArrowUpRight size={14}/></button></div>{txs.length ? <div className="activity-list">{txs.slice(0,5).map((t:Tx) => <ActivityRow key={t.id} row={t} rhinestones={rhinestones}/>)}</div> : <Empty icon={<Boxes/>} title="No stock recorded yet" detail="Add your first purchase to start tracking."/>}</section></div><div className="tip-card"><span className="tip-icon"><ShieldCheck/></span><div><b>Your workshop data is shared securely</b><p>Sign in from another phone or computer to see the same designs and stock.</p></div><span className="tip-check"><Check size={15}/></span></div>{staffRole==='owner'&&<div className="overview-clear-row"><button className="danger" onClick={onClear} disabled={clearing}><Trash2 size={15}/>{clearing?'Clearing…':'Clear all orders and inventory'}</button></div>}</>;
}
function Stat({icon,label,value,foot,tone}:any){return <article className="stat-card"><span className={`stat-icon ${tone}`}>{icon}</span><span className="stat-label">{label}</span><b className="stat-value">{value}</b><small>{foot}</small></article>}
function Quick({icon,title,detail,click}:any){return <button className="quick-action" onClick={click}><span>{icon}</span><b>{title}</b><small>{detail}</small><ArrowUpRight className="quick-arrow" size={16}/></button>}
function Empty({icon,title,detail}:any){return <div className="empty-state"><span>{icon}</span><b>{title}</b><small>{detail}</small></div>}
function inventoryItemLabel(row:Tx,rhinestones:any[]=[]){
 if(row.category!=='rhinestone')return row.item_name;
 const matches=rhinestones.filter(item=>String(item.material_name).trim().toLowerCase()===String(row.item_name).trim().toLowerCase());
 const legacy=matches.length===1?matches[0]:undefined;
 const kind=row.rhinestone_type||legacy?.rhinestone_type;
 const color=row.color||legacy?.color;
 const suffix=kind==='Colored'?color:kind;
 return kind&&suffix?`${row.item_name}-${suffix}`:row.item_name;
}
function ActivityRow({row,rhinestones=[]}:any){return <div className="activity-row"><span className={`tx-icon ${row.direction > 0 ? 'positive':''}`}>{row.direction > 0 ? <ArrowDownLeft/>:<ArrowUpRight/>}</span><div className="tx-name"><b>{inventoryItemLabel(row,rhinestones)}{row.size ? ` · ${row.size}` : ''}</b><small>{row.category.replace('_',' ')} · {new Date(row.created_at).toLocaleDateString('en-IN')}</small></div><strong className={row.direction > 0?'positive-text':'negative-text'}>{row.direction > 0?'+':'−'}{fmt(row.quantity)} <small>{row.unit}</small></strong></div>}

function Costing({prices, designs, bangleTypes, materialCatalog, onCatalogChanged, onSaved, notify, initial, defaultType}: any) {
  const [name,setName]=React.useState(initial?.name || '');
  const [type,setType]=React.useState(initial?.design_type || defaultType || 'Rhinestone Sheet Design');
  const [bangle,setBangle]=React.useState(initial?.bangle_type || bangleTypes[0]?.name || '');
  // Default to the first saved bangle type; follow renames and deletions.
  React.useEffect(()=>{if(bangleTypes.length&&!bangleTypes.some((item:any)=>item.name===bangle))(setBangle)(bangleTypes[0].name);},[bangleTypes,bangle]);
  const [sheet,setSheet]=React.useState(Number(initial?.model?.sheet_material_cost_per_bangle || 0));
  const [material,setMaterial]=React.useState(Number(initial?.model?.manual_material_total ?? initial?.model?.material_total ?? 0));
  const [materials,setMaterials]=React.useState<DesignMaterial[]>(()=>(initial?.model?.materials || []).map((row:any)=>({
    material_catalog_id:row.material_catalog_id || null, material_name:row.material_name || row.name || '',
    purchase_unit:row.purchase_unit==='sheet'?'sheet':'kg', unit_price:Number(row.unit_price ?? row.price_per_kg ?? row.price ?? 0),
    pieces_per_unit:Number(row.pieces_per_unit ?? row.sample_units ?? 1),
    quantity_per_bangle:Number(row.quantity_per_bangle ?? row.units_per_bangle ?? row.usage ?? 0),
    cost_per_bangle:Number(row.cost_per_bangle ?? 0), derived_cost:Number(row.derived_cost ?? 0),
  })));
  const [extra,setExtra]=React.useState(Number(initial?.model?.other_expenses ?? getPrice(prices,'other_expenses')));
  const [making,setMaking]=React.useState(Number(initial?.model?.making_cost ?? getPrice(prices,'making_cost')));
  const [color,setColor]=React.useState(Number(initial?.model?.colouring_cost ?? getPrice(prices,'colouring')));
  const [dibbi,setDibbi]=React.useState(Number(initial?.model?.dibbi_packing ?? getPrice(prices,'dibbi_packing')));
  const [lunch,setLunch]=React.useState(Number(initial?.model?.lunchbox_packing ?? getPrice(prices,'lunchbox_packing')));
  const [thekedariInput,setThekedari]=React.useState(Number(initial?.model?.dhekedari_cost ?? getPrice(prices,'dhekedari_cost')));
  const [busy,setBusy]=React.useState(false);
  const [showCalculation,setShowCalculation]=React.useState(false);
  const [showMaterialPicker,setShowMaterialPicker]=React.useState(false);
  const [materialBusy,setMaterialBusy]=React.useState(false);
  const [selectedMaterialId,setSelectedMaterialId]=React.useState('');
  const [selectedQuantity,setSelectedQuantity]=React.useState('1');
  const [newMaterial,setNewMaterial]=React.useState({name:'',purchase_unit:'kg' as 'kg'|'sheet',unit_price:'',pieces_per_unit:'',quantity_per_bangle:'1'});
  const saved=!!initial?.id;
  const typePrice=bangleTypes.find((item:BangleType)=>item.name===bangle)?.price_per_toda;
  const basePrice = Number(typePrice||0);
  const rawCost=basePrice*41/74.5;
  const sheetTotal=sheet*KATTA_BANGLES;
  const withCosts=(row:DesignMaterial,quantity=row.quantity_per_bangle):DesignMaterial=>{
    const costPerBangle=quantity*row.unit_price/Math.max(row.pieces_per_unit,1);
    return {...row,quantity_per_bangle:quantity,cost_per_bangle:costPerBangle,derived_cost:costPerBangle*KATTA_BANGLES};
  };
  const normalizedMaterials=materials.map(row=>withCosts(row));
  const catalogMaterialsTotal=normalizedMaterials.reduce((sum,row)=>sum+row.derived_cost,0);
  const materialTotal=catalogMaterialsTotal+(type==='Hand Made Design'?material:0);
  // Karigar labour per Katta, the same rates the karigar is paid with:
  // hand made = articles per bangle x rate per article x 164; sheet = workshop rate per Katta.
  const handmadeType=type==='Hand Made Design';
  const articlesPerBangle=normalizedMaterials.filter(row=>row.purchase_unit==='kg').reduce((sum,row)=>sum+Number(row.quantity_per_bangle||0),0);
  const karigariPerArticle=getPrice(prices,'karigari_per_piece');
  const karigari=handmadeType?articlesPerBangle*karigariPerArticle*KATTA_BANGLES:getPrice(prices,'sheet_karigari_per_katta');
  const thekedari=handmadeType?thekedariInput:0;
  const base=rawCost+sheetTotal+materialTotal+thekedari+karigari+color+extra;
  const churi=base/13+dibbi;
  const lunchbox=(churi-dibbi)*6+lunch;
  const addCatalogMaterial=(catalog:CostingMaterial,quantity:number)=>{
    if(materials.some(row=>row.material_catalog_id===catalog.id)){notify('This material is already on this design.');return;}
    const row:DesignMaterial={material_catalog_id:catalog.id,material_name:catalog.name,purchase_unit:catalog.purchase_unit,unit_price:Number(catalog.unit_price),pieces_per_unit:Number(catalog.pieces_per_unit),quantity_per_bangle:quantity,cost_per_bangle:0,derived_cost:0};
    setMaterials(current=>[...current,withCosts(row,quantity)]);
  };
  const addExistingMaterial=()=>{
    const catalog=(materialCatalog as CostingMaterial[]).find(row=>String(row.id)===selectedMaterialId);
    const quantity=Number(selectedQuantity);
    if(!catalog||!Number.isFinite(quantity)||quantity<=0){notify('Choose a material and enter a quantity used per bangle.');return;}
    addCatalogMaterial(catalog,quantity);
    setSelectedMaterialId('');setSelectedQuantity('1');
  };
  const createMaterial=async()=>{
    const quantity=Number(newMaterial.quantity_per_bangle),unitPrice=Number(newMaterial.unit_price),pieces=Number(newMaterial.pieces_per_unit);
    if(!supabase||!newMaterial.name.trim()||newMaterial.unit_price.trim()===''||!Number.isFinite(unitPrice)||unitPrice<0||!Number.isFinite(pieces)||pieces<=0||!Number.isFinite(quantity)||quantity<=0){notify('Enter a material name, valid price, pieces per purchase unit, and quantity per bangle.');return;}
    setMaterialBusy(true);
    const {data,error}=await supabase.from('costing_material_catalog').insert({name:newMaterial.name.trim(),purchase_unit:newMaterial.purchase_unit,unit_price:unitPrice,pieces_per_unit:pieces}).select('id,name,purchase_unit,unit_price,pieces_per_unit,updated_at').single();
    setMaterialBusy(false);
    if(error){notify(error.message);return;}
    addCatalogMaterial(data as CostingMaterial,quantity);
    setNewMaterial({name:'',purchase_unit:'kg',unit_price:'',pieces_per_unit:'',quantity_per_bangle:'1'});
    await onCatalogChanged?.();
    notify('Material saved to your library and added to this design. Its purchase details are shared; usage stays with this design.');
  };
  const save=async()=>{
    if(!supabase||!name.trim()){notify('Enter a design name to save.');return;}
    setBusy(true);
    const m:any={...(initial?.model||{}),name:name.trim(),design_type:type,bangle_type:bangle,katta_price:rawCost,sheet_material_cost_per_bangle:sheet,material_total:materialTotal,manual_material_total:type==='Hand Made Design'?material:0,materials:normalizedMaterials,making_cost:making,colouring_cost:color,other_expenses:extra,dibbi_packing:dibbi,lunchbox_packing:lunch,dhekedari_cost:thekedari,karigari_cost:karigari,manufacturing_cost:base,katta_selling_price:base*1.15,churi_selling_price:churi*1.15,lunchbox_selling_price:lunchbox*1.15,markup_rate:.15};
    const {error}=await supabase.rpc('save_design',{p_design_id:saved?initial.id:null,p_model:m});
    setBusy(false);
    if(error)notify(error.message);else{notify(saved?'Design updated.':'Design saved.');await onSaved(m);}
  };
  const calculation={type,bangle,basePrice,rawCost,sheet,sheetTotal,material:materialTotal,manualMaterial:type==='Hand Made Design'?material:0,materials:normalizedMaterials,making,thekedari,karigari,articlesPerBangle,karigariPerArticle,color,extra,base,dibbi,lunch,churi,lunchbox};
  return <>
    {showCalculation&&<CalculationReviewModal calculation={calculation} onClose={()=>setShowCalculation(false)}/>}
    {showMaterialPicker&&<div className="modal-backdrop material-picker-backdrop" onMouseDown={event=>{if(event.target===event.currentTarget)setShowMaterialPicker(false)}}><section className="material-picker-modal" role="dialog" aria-modal="true" aria-labelledby="material-picker-title"><header><div><span className="eyebrow">DESIGN MATERIALS</span><h2 id="material-picker-title">Add a material</h2><p>Price and pieces per kg/sheet are saved once in the shared library. Usage is saved separately for each design.</p></div><button className="modal-close" onClick={()=>setShowMaterialPicker(false)} aria-label="Close material picker"><X/></button></header><div className="material-picker-columns"><section className="material-picker-card"><span className="material-picker-step">CREATE</span><h3>Add a material</h3><p>Enter the fixed purchase details and this design’s usage per bangle.</p><label className="field">Material name<input value={newMaterial.name} onChange={event=>setNewMaterial(current=>({...current,name:event.target.value}))} placeholder="e.g. Stone chain"/></label><label className="field">Bought by<select value={newMaterial.purchase_unit} onChange={event=>setNewMaterial(current=>({...current,purchase_unit:event.target.value as 'kg'|'sheet'}))}><option value="kg">Kilogram</option><option value="sheet">Sheet</option></select></label><label className="field">Price per {newMaterial.purchase_unit==='kg'?'kg':'sheet'}<div className="material-price-input"><span>₹</span><input type="number" min="0" step="0.01" value={newMaterial.unit_price} onChange={event=>setNewMaterial(current=>({...current,unit_price:event.target.value}))}/></div></label><label className="field">Pieces per {newMaterial.purchase_unit==='kg'?'kg':'sheet'}<input type="number" min="0.000001" step="any" value={newMaterial.pieces_per_unit} onChange={event=>setNewMaterial(current=>({...current,pieces_per_unit:event.target.value}))}/></label><label className="field">Quantity used per bangle<input type="number" min="0.000001" step="any" value={newMaterial.quantity_per_bangle} onChange={event=>setNewMaterial(current=>({...current,quantity_per_bangle:event.target.value}))}/></label><button className="primary material-picker-action" disabled={materialBusy} onClick={createMaterial}>{materialBusy?'Saving…':'Save material and add to design'} <Plus size={15}/></button></section><section className="material-picker-card"><span className="material-picker-step">REUSE</span><h3>Select existing material</h3><p>Choose a saved material and enter its usage for this design.</p><label className="field">Saved material<select value={selectedMaterialId} onChange={event=>setSelectedMaterialId(event.target.value)}><option value="">Select a material</option>{(materialCatalog as CostingMaterial[]).filter(item=>!materials.some(row=>row.material_catalog_id===item.id)).map(item=><option key={item.id} value={item.id}>{item.name} · {money(Number(item.unit_price))}/{item.purchase_unit}</option>)}</select></label><label className="field">Quantity used per bangle<input type="number" min="0.000001" step="any" value={selectedQuantity} onChange={event=>setSelectedQuantity(event.target.value)}/></label>{selectedMaterialId&&(()=>{const item=(materialCatalog as CostingMaterial[]).find(row=>String(row.id)===selectedMaterialId);return item?<div className="material-rate-note"><span>{Number(item.pieces_per_unit)} pieces / {item.purchase_unit}</span><b>{money(Number(item.unit_price)/Number(item.pieces_per_unit))} per piece</b></div>:null})()}<button className="secondary material-picker-action" disabled={!selectedMaterialId} onClick={addExistingMaterial}>Add selected material <Plus size={15}/></button>{(materialCatalog as CostingMaterial[]).length===0&&<small className="material-picker-empty">Your saved materials will appear here.</small>}</section></div></section></div>}
    <PageHead kicker="COSTING STUDIO" title={saved?'Edit design':'New design'} desc="Build a clear cost breakdown and see your selling prices update as you work." action={<button className="secondary review-button" onClick={()=>setShowCalculation(true)}><Activity size={16}/> Review Calculation</button>}/>
    <div className="costing-layout"><section className="panel form-panel"><div className="section-title"><span className="step-number">01</span><div><h2>Design details</h2><p>Start with the design type and bangle style.</p></div></div><div className="field-grid"><label className="field wide">Design name<input value={name} onChange={event=>setName(event.target.value)} placeholder="e.g. Classic floral red"/></label><label className="field">Design type<select value={type} onChange={event=>setType(event.target.value)}><option>Rhinestone Sheet Design</option><option>Hand Made Design</option></select></label><label className="field">Bangle style<select value={bangle} onChange={event=>setBangle(event.target.value)}>{bangleTypes.map((item:BangleType)=><option key={item.name}>{item.name}</option>)}</select></label></div><div className="form-divider"/><div className="section-title"><span className="step-number">02</span><div><h2>Cost breakdown</h2><p>Shared base prices are applied automatically.</p></div></div><div className="cost-fields"><div className="cost-line readonly"><div><b>{bangle} raw bangles</b><small>{money(basePrice)} per Toda · converted to Katta</small></div><strong>{money(rawCost)}</strong></div><CostField label="Sheet material" hint="Cost per bangle" value={sheet} set={setSheet}/><section className="design-material-cost"><div className="design-material-heading"><span><b>Other materials</b><small>Cost is calculated from quantity used per bangle.</small></span><button className="secondary" onClick={()=>setShowMaterialPicker(true)}><Plus size={15}/> Add Material</button></div>{normalizedMaterials.length===0?<div className="design-material-empty">Add materials used to make this design.</div>:<div className="design-material-table-wrap"><table className="design-material-table"><thead><tr><th>Material</th><th>Purchase rate</th><th>Pieces / unit</th><th>Qty / bangle</th><th>Cost / bangle</th><th>Cost / Katta</th><th></th></tr></thead><tbody>{normalizedMaterials.map((row,index)=><tr key={`${row.material_catalog_id ?? row.material_name}-${index}`}><td><b>{row.material_name}</b><small>{row.purchase_unit}</small></td><td>{money(row.unit_price)} / {row.purchase_unit}</td><td>{fmt(row.pieces_per_unit)}</td><td><input aria-label={`Quantity of ${row.material_name} per bangle`} type="number" min="0.000001" step="any" value={row.quantity_per_bangle} onChange={event=>setMaterials(current=>current.map((materialRow,rowIndex)=>rowIndex===index?withCosts(materialRow,Number(event.target.value)):materialRow))}/></td><td>{money(row.cost_per_bangle)}</td><td><b>{money(row.derived_cost)}</b></td><td><button className="material-remove" aria-label={`Remove ${row.material_name}`} onClick={()=>setMaterials(current=>current.filter((_item,rowIndex)=>rowIndex!==index))}><Trash2 size={15}/></button></td></tr>)}</tbody></table></div>}{normalizedMaterials.length>0&&<div className="design-material-total"><span>Total material cost per Katta</span><b>{money(catalogMaterialsTotal)}</b></div>}</section>{type==='Hand Made Design'&&<CostField label="Other material adjustment" hint="Additional manual cost per Katta" value={material} set={setMaterial}/>}{handmadeType&&<CostField label="Thekedari" hint="Per Katta · paid to the head karigar" value={thekedariInput} set={setThekedari}/>}<div className="cost-line readonly"><div><b>Karigari</b><small>{handmadeType?`${fmt(articlesPerBangle)} articles per bangle × ${money(karigariPerArticle)} × 164 bangles`:'Workshop rate per Katta (Global prices)'}</small></div><strong>{money(karigari)}</strong></div><CostField label="Colouring" hint="Per Katta" value={color} set={setColor}/><CostField label="Other expenses" hint="Per Katta" value={extra} set={setExtra}/></div><div className="form-divider"/><div className="section-title"><span className="step-number">03</span><div><h2>Packing</h2><p>Adjust the default shared packing prices if needed.</p></div></div><div className="field-grid"><CostField label="12-Churi dibbi" hint="Per box" value={dibbi} set={setDibbi}/><CostField label="Lunchbox packing" hint="Per lunchbox" value={lunch} set={setLunch}/></div><div className="form-actions"><span><ShieldCheck size={15}/> Saved to your shared workshop</span><button className="primary" disabled={busy||!name.trim()} onClick={save}>{busy?'Saving…':saved?'Save changes':'Save design'} <ArrowUpRight size={16}/></button></div></section>
    <aside className="price-summary"><div className="summary-head"><span className="eyebrow">LIVE ESTIMATE</span><h2>Your selling prices</h2><p>Includes the workshop’s 15% markup.</p></div><div className="summary-total"><small>Manufacturing cost · 1 Katta</small><b>{money(base)}</b><span>164 bangles per Katta</span></div><div className="selling-row"><span><b>12-Churi</b><small>Manufacturing {money(churi)}</small></span><strong>{money(churi*1.15)}</strong></div><div className="selling-row"><span><b>Lunchbox</b><small>Manufacturing {money(lunchbox)}</small></span><strong>{money(lunchbox*1.15)}</strong></div><div className="selling-row"><span><b>Full Katta</b><small>Manufacturing {money(base)}</small></span><strong>{money(base*1.15)}</strong></div><div className="markup-note"><Sparkles size={15}/><span>15% markup applied to manufacturing cost</span></div><div className="summary-foot"><span>Raw material rate</span><b>{money(basePrice)} / Toda</b></div></aside></div>
  </>;
}
function getPrice(prices:Price[],key:string){return Number(prices.find(p=>p.key===key)?.value||0)}
function CostField({label,hint,value,set}:any){return <label className="cost-input"><span><b>{label}</b><small>{hint}</small></span><div><span>₹</span><input type="number" min="0" step="0.01" value={value} onChange={e=>set(Number(e.target.value))}/></div></label>}

function CalculationReviewModal({calculation:c,onClose}:any){
 React.useEffect(()=>{const onKey=(event:KeyboardEvent)=>{if(event.key==='Escape')onClose()};window.addEventListener('keydown',onKey);return()=>window.removeEventListener('keydown',onKey)},[onClose]);
 const handmade=c.type==='Hand Made Design';
 const churiProfit=c.churi*.15;
 const lunchProfit=c.lunchbox*.15;
 const kattaProfit=c.base*.15;
 const rows=[
  {label:`${c.bangle} raw bangle cost`,formula:`${money(c.basePrice)} per Toda × 41 ÷ 74.5`,value:c.rawCost},
  {label:'Sheet material',formula:`${money(c.sheet)} per bangle × 164 bangles`,value:c.sheetTotal},
  ...c.materials.map((row:DesignMaterial)=>({label:row.material_name,formula:`${fmt(row.quantity_per_bangle)} per bangle × ${money(row.unit_price)} per ${row.purchase_unit} ÷ ${fmt(row.pieces_per_unit)} pieces × 164`,value:row.derived_cost})),
  ...(handmade&&c.manualMaterial>0?[{label:'Other material adjustment',formula:'Entered additional cost per Katta',value:c.manualMaterial}]:[]),
  ...(handmade?[{label:'Thekedari',formula:'Entered cost per Katta',value:c.thekedari}]:[]),
  {label:'Karigari',formula:handmade?`${fmt(c.articlesPerBangle)} articles × ${money(c.karigariPerArticle)} × 164 bangles`:'Workshop sheet karigari rate per Katta',value:c.karigari},
  {label:'Colouring',formula:'Entered cost per Katta',value:c.color},
  {label:'Other expenses',formula:'Entered cost per Katta',value:c.extra},
 ];
 return <div className="modal-backdrop calculation-backdrop" onMouseDown={e=>{if(e.target===e.currentTarget)onClose()}}><section className="calculation-modal" role="dialog" aria-modal="true" aria-labelledby="calc-title"><header className="calculation-header"><div className="calculation-heading-icon"><Activity/></div><div><span className="eyebrow">COSTING DETAILS</span><h2 id="calc-title">Review Calculation</h2><p>Live formulas for {c.bangle} · {handmade?'Hand Made':'Sheet'} design</p></div><button className="modal-close" onClick={onClose} aria-label="Close calculation review"><X/></button></header><div className="calculation-content"><section className="calculation-section"><div className="calculation-section-title"><span>01</span><div><b>Manufacturing cost · 1 Katta</b><small>1 Katta = 41 ganda = 164 bangles</small></div></div><div className="calculation-rows">{rows.map((row:any)=><CalculationRow key={row.label} label={row.label} formula={row.formula} value={row.value}/>)}</div><div className="calculation-total"><span><b>Manufacturing cost</b><small>Add all cost components above</small></span><strong>{money(c.base)}</strong></div></section><section className="calculation-section"><div className="calculation-section-title"><span>02</span><div><b>Selling prices</b><small>15% markup is applied to manufacturing cost</small></div></div><div className="calculation-rows"><CalculationRow label="12-Churi manufacturing price" formula={`${money(c.base)} ÷ 13 boxes + ${money(c.dibbi)} dibbi`} value={c.churi}/><CalculationRow label="12-Churi markup" formula={`${money(c.churi)} × 15%`} value={churiProfit}/><CalculationRow label="12-Churi selling price" formula={`${money(c.churi)} + ${money(churiProfit)}`} value={c.churi*1.15} emphasis/><CalculationRow label="Lunchbox manufacturing price" formula={`(${money(c.churi)} − ${money(c.dibbi)}) × 6 + ${money(c.lunch)} packing`} value={c.lunchbox}/><CalculationRow label="Lunchbox markup" formula={`${money(c.lunchbox)} × 15%`} value={lunchProfit}/><CalculationRow label="Lunchbox selling price" formula={`${money(c.lunchbox)} + ${money(lunchProfit)}`} value={c.lunchbox*1.15} emphasis/><CalculationRow label="Full Katta selling price" formula={`${money(c.base)} + ${money(kattaProfit)} markup`} value={c.base*1.15} emphasis/></div></section><div className="calculation-note"><Sparkles size={15}/><span>These figures update immediately when you change a value on the design form.</span></div></div><footer className="calculation-footer"><span>Currency: Indian Rupees (₹)</span><button className="primary" onClick={onClose}>Back to design</button></footer></section></div>;
}
function CalculationRow({label,formula,value,emphasis=false}:any){return <div className={`calculation-row ${emphasis?'emphasis':''}`}><span><b>{label}</b><small>{formula}</small></span><strong>{money(value)}</strong></div>}

function DesignList({designs,prices,bangleTypes,materialCatalog,onSaved,notify}:any){
 const [query,setQuery]=React.useState('');
 const [edit,setEdit]=React.useState<Design|null>(null);
 const [del,setDel]=React.useState<number|null>(null);
 const [activeType,setActiveType]=React.useState('Rhinestone Sheet Design');
 const sheetCount=designs.filter((d:Design)=>d.design_type==='Rhinestone Sheet Design').length;
 const handmadeCount=designs.filter((d:Design)=>d.design_type==='Hand Made Design').length;
 const filtered=designs.filter((d:Design)=>d.design_type===activeType&&d.name.toLowerCase().includes(query.toLowerCase()));
 const remove=async(id:number)=>{const {error}=await supabase!.from('designs').delete().eq('id',id);if(error)notify(error.message);else{notify('Design deleted.');setDel(null);onSaved();}};
 return <>
  {edit&&<div className="modal-backdrop"><div className="modal wide-modal"><button className="modal-close" onClick={()=>setEdit(null)}><X/></button><Costing prices={prices} designs={designs} bangleTypes={bangleTypes} materialCatalog={materialCatalog} onCatalogChanged={onSaved} initial={edit} defaultType={activeType} onSaved={async(model:any)=>{await onSaved();setActiveType(model.design_type);setEdit(null)}} notify={notify}/></div></div>}
  {del!==null&&<div className="modal-backdrop"><div className="confirm-card"><span className="stat-icon peach"><X/></span><h2>Delete this design?</h2><p>This removes the saved design and its price history.</p><div><button className="quiet" onClick={()=>setDel(null)}>Keep design</button><button className="danger" onClick={()=>remove(del)}>Delete design</button></div></div></div>}
  <PageHead kicker="YOUR COSTING LIBRARY" title="Saved designs" desc="Review, update or remove your workshop designs." action={<button className="primary" onClick={()=>setEdit({id:0} as Design)}><Plus size={17}/> New design</button>}/>
  <div className="tab-bar design-tabs" role="tablist" aria-label="Design type">
   <button role="tab" aria-selected={activeType==='Rhinestone Sheet Design'} className={activeType==='Rhinestone Sheet Design'?'selected':''} onClick={()=>setActiveType('Rhinestone Sheet Design')}>Sheet designs <span className="tab-count">{sheetCount}</span></button>
   <button role="tab" aria-selected={activeType==='Hand Made Design'} className={activeType==='Hand Made Design'?'selected':''} onClick={()=>setActiveType('Hand Made Design')}>Hand made designs <span className="tab-count">{handmadeCount}</span></button>
  </div>
  <section className="panel table-panel"><div className="table-toolbar"><div><b>{filtered.length} {activeType==='Rhinestone Sheet Design'?'sheet':'hand made'} {filtered.length===1?'design':'designs'}</b><small>Saved in your workshop</small></div><input className="search" value={query} onChange={e=>setQuery(e.target.value)} placeholder="Search designs…"/></div>{filtered.length?<div className="design-grid">{filtered.map((d:Design)=><article className="design-card" key={d.id}><div className="design-card-top"><span className="design-glyph"><Sparkles/></span><button className="dots" onClick={()=>setEdit(d)} title="Edit"><ChevronDown/></button></div><span className="design-type">{d.design_type}</span><h3>{d.name}</h3><p>{d.bangle_type} · Updated {new Date(d.updated_at).toLocaleDateString('en-IN')}</p><div className="design-price"><span>12-Churi selling price</span><b>{money(Number(d.model?.churi_selling_price||0))}</b></div><div className="design-card-actions"><button onClick={()=>setEdit(d)}>Edit design</button><button className="delete-link" onClick={()=>setDel(d.id)}>Delete</button></div></article>)}</div>:<Empty icon={<Tags/>} title={query?'No designs found':'No designs in this tab yet'} detail={query?'Try a different search.':'Save a design of this type and it will appear here.'}/>}</section>
 </>;
}

function Inventory({txs,rhinestones,bangleTypes,churi,materialCatalog,onSaved,notify,rpc}:any){
 const [tab,setTab]=React.useState('Churi inventory');
 const [category,setCategory]=React.useState('rhinestone');
 const [name,setName]=React.useState('');
 const [kind,setKind]=React.useState('LCT');
 const [color,setColor]=React.useState('');
 const [gpp,setGpp]=React.useState(1);
 const [packets,setPackets]=React.useState(1);
 const [loose,setLoose]=React.useState(0);
 const [sheets,setSheets]=React.useState(1);
 const [lines,setLines]=React.useState(1);
 const [quantity,setQuantity]=React.useState(1);
 const [costMaterialId,setCostMaterialId]=React.useState('');
 const [costMaterialQuantity,setCostMaterialQuantity]=React.useState('');
 const [costMaterialDate,setCostMaterialDate]=React.useState(()=>new Date().toLocaleDateString('en-CA'));
 const [costMaterialNote,setCostMaterialNote]=React.useState('');
 const [note,setNote]=React.useState('');
 const [busy,setBusy]=React.useState(false);
 React.useEffect(()=>{if(!costMaterialId&&materialCatalog?.length)setCostMaterialId(String(materialCatalog[0].id));},[costMaterialId,materialCatalog]);
 React.useEffect(()=>{if(category==='packing')setName('12-Churi Dibbi');else if(name==='12-Churi Dibbi'||name==='Lunchbox')setName('');},[category]);
 const txStock=Object.values(txs.reduce((acc:any,row:Tx)=>{
   const key=[row.category,row.item_name,row.category==='rhinestone'?(row.rhinestone_type||''):(row.size||''),row.category==='rhinestone'?(row.color||''):'',row.unit].join('|');
   acc[key]??={...row,quantity:0};
   acc[key].quantity+=row.quantity*row.direction;
   return acc;
 },{})).filter((row:any)=>row.quantity!==0).map((row:any)=>({...row,display_name:inventoryItemLabel(row,rhinestones)}));
 const materialStock=txStock.filter((row:any)=>row.category==='rhinestone'||row.category==='sheet').sort((a:any,b:any)=>a.display_name.localeCompare(b.display_name));
 const packingStock=txStock.filter((row:any)=>row.category==='packing').sort((a:any,b:any)=>a.display_name.localeCompare(b.display_name));
 const designMaterialBalances=(churi.materialBalances||[]).map((balance:any)=>({...balance,material:(materialCatalog||[]).find((row:any)=>Number(row.id)===Number(balance.material_catalog_id))})).filter((row:any)=>row.material);
 const stockCount=materialStock.length+packingStock.length+designMaterialBalances.filter((row:any)=>Number(row.available_quantity)>0.000001).length;
 const designMaterialEvents=[...(churi.materialEvents||[])].slice(-100).reverse();
 const selectedCostMaterial=(materialCatalog||[]).find((row:any)=>String(row.id)===costMaterialId);
 const submit=async()=>{
   setBusy(true);
   let result:any;
   if(category==='rhinestone')result=await supabase!.rpc('add_rhinestone_stock',{p_material_name:name,p_rhinestone_type:kind,p_color:color,p_gurus_per_packet:gpp,p_packets:packets,p_loose_gurus:loose,p_note:note});
   else if(category==='sheet')result=await supabase!.rpc('add_sheet_stock',{p_material_name:name,p_sheet_count:sheets,p_lines_per_sheet:lines,p_note:note});
   else result=await supabase!.rpc('add_packing_stock',{p_item_name:name,p_quantity:quantity,p_note:note});
   setBusy(false);
   if(result.error)notify(result.error.message);
   else{notify('Stock purchase recorded.');setName('');setNote('');await onSaved();}
 };
 const receiveDesignMaterial=async()=>{
   if(!selectedCostMaterial||Number(costMaterialQuantity)<=0){notify('Choose a saved material and enter a positive quantity.');return;}
   setBusy(true);
   const {error}=await rpc('record_costing_material_stock_receipt',{p_material_catalog_id:selectedCostMaterial.id,p_quantity:Number(costMaterialQuantity),p_received_at:costMaterialDate,p_note:costMaterialNote});
   setBusy(false);
   if(error){notify(error.message);return;}
   setCostMaterialQuantity('');setCostMaterialNote('');notify('Design material stock received.');await onSaved();
 };
 const activeStock=tab==='Material inventory'?materialStock:packingStock;
 return <>
  <PageHead kicker="STOCK ROOM" title="Inventory" desc="See what’s on hand and record incoming purchases." action={<span className="stock-pill"><span className="online-dot"/>{stockCount} stocked items</span>}/>
  <div className="tab-bar inventory-tabs" role="tablist" aria-label="Inventory sections">{['Churi inventory','Design material stock','Material inventory','Packing inventory','Add stock','Stock activity'].map(label=><button key={label} role="tab" aria-selected={tab===label} className={tab===label?'selected':''} onClick={()=>setTab(label)}>{label}</button>)}</div>
  {tab==='Churi inventory'?<ChuriInventory tracking={churi} bangleTypes={bangleTypes} onSaved={onSaved} notify={notify} rpc={rpc}/>
  :tab==='Design material stock'?<section className="panel table-panel"><div className="table-toolbar"><div><b>Design material stock</b><small>Materials saved on designs: in the workshop and with karigars</small></div></div>
    <div className="material-stock-receive"><label className="field">Material<select value={costMaterialId} onChange={e=>setCostMaterialId(e.target.value)}>{(materialCatalog||[]).map((row:any)=><option key={row.id} value={row.id}>{row.name} · {row.purchase_unit}</option>)}</select></label><label className="field">Quantity received{selectedCostMaterial?` (${selectedCostMaterial.purchase_unit})`:''}<input type="number" min="0" step="any" value={costMaterialQuantity} onChange={e=>setCostMaterialQuantity(e.target.value)}/></label><label className="field">Date<input type="date" value={costMaterialDate} onChange={e=>setCostMaterialDate(e.target.value)}/></label><label className="field">Note<input value={costMaterialNote} onChange={e=>setCostMaterialNote(e.target.value)} placeholder="Supplier or bill"/></label><button className="primary" disabled={busy||!selectedCostMaterial||Number(costMaterialQuantity)<=0} onClick={receiveDesignMaterial}>{busy?'Saving…':'Receive stock'}</button></div>
    <div className="stock-table design-material-stock-table">{designMaterialBalances.length?<><div className="table-header"><span>MATERIAL</span><span>IN WORKSHOP</span><span>WITH KARIGARS</span><span>VALUE IN WORKSHOP</span></div>{designMaterialBalances.map((row:any)=><div className="stock-row" key={row.material_catalog_id}><span><b>{row.material.name}</b><small>{money(Number(row.material.unit_price))} per {row.material.purchase_unit} · {fmt(Number(row.material.pieces_per_unit))} pieces</small></span><strong>{fmt(Number(row.available_quantity))} {row.material.purchase_unit}</strong><span>{fmt(Number(row.with_karigars_quantity))} {row.material.purchase_unit}</span><span>{money(Number(row.available_value))}</span></div>)}</>:<Empty icon={<Boxes/>} title="No design material stock yet" detail="Receive stock above, or add materials to a design first."/>}</div>
    <div className="material-event-list"><div className="material-event-heading"><b>Recent material activity</b><small>Received, issued to karigars, bought by karigars, returned, used and wasted</small></div>{designMaterialEvents.length?designMaterialEvents.map((event:any)=>{const material=(materialCatalog||[]).find((row:any)=>Number(row.id)===Number(event.material_catalog_id));const karigar=(churi.karigars||[]).find((row:any)=>Number(row.id)===Number(event.karigar_id));return <div className="material-event-row" key={event.id}><span><b>{material?.name||'Material'} · {String(event.event_type).replace(/_/g,' ')}</b><small>{new Date(`${event.occurred_at}T00:00:00`).toLocaleDateString('en-IN')}{karigar?` · ${karigar.name}`:''}{event.order_id?` · Order #${event.order_id}`:''}{event.note?` · ${event.note}`:''}</small></span><strong>{fmt(Number(event.quantity))} {material?.purchase_unit||''}<small>{money(Number(event.quantity)*Number(event.unit_price))}</small></strong></div>;}):<small>No material activity yet.</small>}</div>
  </section>
  :tab==='Add stock'?<div className="inventory-layout"><section className="panel inventory-form"><div className="section-title"><span className="step-number">+</span><div><h2>Record a stock purchase</h2><p>Choose what came into the workshop.</p></div></div><div className="category-select">{[['rhinestone','Rhinestones'],['sheet','Sheets'],['packing','Packing']].map(([value,label]:any)=><button key={value} className={category===value?'chosen':''} onClick={()=>setCategory(value)}><span>{value==='rhinestone'?<Gem/>:value==='sheet'?<Package/>:<Boxes/>}</span>{label}</button>)}</div><div className="field-grid"><label className="field wide">{category==='packing'?'Packing item':category==='rhinestone'?'Material size':'Material name'}{category==='packing'?<select value={name||'12-Churi Dibbi'} onChange={e=>setName(e.target.value)}><option>12-Churi Dibbi</option><option>Lunchbox</option></select>:<input value={name} onChange={e=>setName(e.target.value)} placeholder={category==='sheet'?'e.g. Floral sheet':'e.g. 5 mm'}/>}</label>{category==='rhinestone'&&<><label className="field">Rhinestone type<select value={kind} onChange={e=>setKind(e.target.value)}>{['LCT','Shadow','White','Colored'].map(value=><option key={value}>{value}</option>)}</select></label>{kind==='Colored'&&<label className="field">Colour<input value={color} onChange={e=>setColor(e.target.value)} placeholder="e.g. Ruby red"/></label>}<NumberField label="Gurus per packet" value={gpp} set={setGpp}/><NumberField label="Packets purchased" value={packets} set={setPackets}/><NumberField label="Loose Gurus" value={loose} set={setLoose}/></>}{category==='sheet'&&<><NumberField label="Sheets purchased" value={sheets} set={setSheets}/><NumberField label="Lines per sheet" value={lines} set={setLines}/></>}{category==='packing'&&<NumberField label="Pieces purchased" value={quantity} set={setQuantity}/>}<label className="field wide">Note (optional)<input value={note} onChange={e=>setNote(e.target.value)} placeholder="Supplier, bill number, or a short note"/></label></div><div className="form-actions"><span>Purchase is recorded in shared inventory</span><button className="primary" disabled={busy||!name} onClick={submit}>{busy?'Saving…':'Record purchase'} <ArrowUpRight size={16}/></button></div></section><aside className="inventory-note"><span className="stat-icon mint"><Package/></span><h3>Stock, all together</h3><p>Rhinestones, sheets and packing materials are shown in their workshop units. Design materials used by karigars are received on the Design material stock tab.</p></aside></div>
  :tab==='Stock activity'?<section className="panel table-panel"><div className="table-toolbar"><div><b>Recent stock activity</b><small>Latest 100 inventory movements</small></div></div><div className="activity-list">{txs.length?txs.map((row:Tx)=><ActivityRow key={row.id} row={row} rhinestones={rhinestones}/>):<Empty icon={<Activity/>} title="No stock activity yet" detail="Purchases will show here."/>}</div></section>
  :<section className="panel table-panel"><div className="table-toolbar"><div><b>{tab}</b><small>{tab==='Material inventory'?'Rhinestones and sheets currently available':'Packing materials currently available'}</small></div><button className="secondary" onClick={()=>setTab('Add stock')}><Plus size={15}/> Add stock</button></div><div className="stock-table">{activeStock.length?<><div className="table-header"><span>ITEM</span><span>CATEGORY</span><span>ON HAND</span><span>UNIT</span></div>{activeStock.map((row:any)=><div className="stock-row" key={[row.category,row.display_name,row.size,row.unit].join('|')}><span><b>{row.display_name}</b>{row.size&&<small>{row.size}</small>}</span><span className="category-chip">{row.category.replace('_',' ')}</span><strong>{fmt(row.quantity)}</strong><span>{row.unit}</span></div>)}</>:<Empty icon={<Boxes/>} title={tab==='Material inventory'?'No material stock on hand':'No packing stock on hand'} detail="Record a purchase to see inventory here."/>}</div></section>}
 </>;
}
function NumberField({label,value,set}:any){return <label className="field">{label}<input type="number" min="0" step="0.01" value={value} onChange={e=>set(Number(e.target.value))}/></label>}

function GlobalPrices({prices,onSaved,notify,role}:any){const [values,setValues]=React.useState<Record<string,string>>({});React.useEffect(()=>{setValues(Object.fromEntries(prices.map((p:Price)=>[p.key,String(p.value)])));},[prices]);const [busy,setBusy]=React.useState(false);const save=async()=>{setBusy(true);for(const p of prices){const value=Number(values[p.key]);if(value!==Number(p.value)){const {error}=await supabase!.rpc('update_global_price',{p_key:p.key,p_value:value});if(error){notify(error.message);setBusy(false);return;}}}setBusy(false);notify('Workshop prices updated.');onSaved();};return <><PageHead kicker="SHARED RATE CARD" title="Global prices" desc="These rates are shared across the workshop and used in new design estimates." action={<button className="primary" disabled={busy} onClick={save}>{busy?'Saving…':'Save changes'} <Check size={16}/></button>}/><section className="panel prices-panel"><div className="section-title"><span className="step-number"><Settings2 size={17}/></span><div><h2>Workshop price list</h2><p>Update a rate once and it’s available to everyone.</p></div></div><div className="prices-list">{prices.map((p:Price)=><label className="price-setting"><span><b>{p.label}</b><small>{p.unit}</small></span><div><span>₹</span><input type="number" min="0" step="0.01" value={values[p.key]??p.value} onChange={e=>setValues({...values,[p.key]:e.target.value})}/></div></label>)}</div><div className="inline-tip"><ShieldCheck size={17}/><span>Changes are recorded and can be reviewed in Price history.</span></div></section>{role==='owner'&&<StaffAdmin notify={notify}/>}</>}
function StaffAdmin({notify}:any){const [email,setEmail]=React.useState('');const [busy,setBusy]=React.useState(false);const add=async()=>{setBusy(true);const {error}=await supabase!.rpc('add_staff',{p_email:email.trim()});setBusy(false);if(error)notify(error.message);else{notify('Staff member added.');setEmail('');}};return <section className="panel prices-panel staff-panel"><div className="section-title"><span className="step-number"><ShieldCheck size={17}/></span><div><h2>Workshop access</h2><p>Add a person who already has a Glass Bangle account.</p></div></div><div className="staff-add"><label className="field">Staff email<input type="email" value={email} onChange={e=>setEmail(e.target.value)} placeholder="person@example.com"/></label><button className="secondary" disabled={busy||!email.includes('@')} onClick={add}>{busy?'Adding…':'Add staff member'} <Plus size={15}/></button></div></section>}
function History(){const [items,setItems]=React.useState<any[]>([]);const [loading,setLoading]=React.useState(true);React.useEffect(()=>{(async()=>{const [design,global,material]=await Promise.all([supabase!.from('price_history').select('*').order('changed_at',{ascending:false}).limit(60),supabase!.from('global_update_history').select('*').order('applied_at',{ascending:false}).limit(60),supabase!.from('material_update_history').select('*').order('applied_at',{ascending:false}).limit(60)]);const rows=[...(design.data||[]).map((x:any)=>({...x,when:x.changed_at,what:x.design_name,field:x.field_name})),...(global.data||[]).map((x:any)=>({...x,when:x.applied_at,what:'Workshop rates',field:x.global_key,previous_value:x.old_value,new_value:x.new_value})),...(material.data||[]).map((x:any)=>({...x,when:x.applied_at,what:x.material_name,field:'Price per kg',previous_value:x.old_price_per_kg,new_value:x.new_price_per_kg}))].sort((a,b)=>b.when.localeCompare(a.when));setItems(rows);setLoading(false)})();},[]);return <><PageHead kicker="PRICE CHANGES" title="Price history" desc="A running record of price changes made across the workshop."/><section className="panel table-panel"><div className="table-toolbar"><div><b>Recent changes</b><small>Designs, materials and shared rates</small></div></div>{loading?<div className="loading compact"><span className="loader"/>Loading price history…</div>:items.length?<div className="history-list">{items.map((x:any,i)=><div className="history-row" key={`${x.when}-${i}`}><span className="history-icon"><Activity/></span><div className="history-main"><b>{x.what}</b><small>{x.field} · {new Date(x.when).toLocaleString('en-IN')}</small></div><span className="history-values">{money(Number(x.previous_value))}<ArrowUpRight size={14}/><b>{money(Number(x.new_value))}</b></span></div>)}</div>:<Empty icon={<Activity/>} title="No price changes yet" detail="Changes will appear here when saved."/>}</section></>}

createRoot(document.getElementById('root')!).render(<React.StrictMode><App/></React.StrictMode>);
