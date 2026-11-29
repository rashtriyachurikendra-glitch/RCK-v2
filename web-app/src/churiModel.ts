export const CHURI_STAGES = [
  { id: 'order_received', label: 'Order received' },
  { id: 'bought_from_stock', label: 'Bought from stock' },
  { id: 'sent_for_coloring', label: 'Sent for coloring' },
  { id: 'colored_received', label: 'Colored Churi received' },
  { id: 'received_in_godown', label: 'Converted to Katta' },
  { id: 'sent_for_designing', label: 'Sent for designing · Katta' },
  { id: 'finished_received', label: 'Finished product received · Katta' },
  { id: 'out_for_delivery', label: 'Out for delivery' },
] as const;

export const BANGLES_PER_UNIT:Record<string,number>={'12-Churi Dibbi':12,Lunchbox:72,Toda:298,Katta:164,Bangle:1};
export function banglesPerUnit(line:any,unit:string){
  if(unit==='Set')return Number(line?.component_bangles_per_package||0);
  return BANGLES_PER_UNIT[unit]||298;
}
export function formatChuriQuantity(quantity:number,unit:string){
  const amount=Number(quantity)||0;
  if(unit!=='Toda'&&unit!=='Katta')return `${new Intl.NumberFormat('en-IN',{maximumFractionDigits:2}).format(amount)} ${unit}`;
  const whole=Math.floor(Math.max(0,amount)+0.00000001);
  const gandaPerUnit=BANGLES_PER_UNIT[unit]/4;
  let ganda=(amount-whole)*gandaPerUnit;
  let adjustedWhole=whole;
  if(ganda>=gandaPerUnit-0.000001){adjustedWhole+=1;ganda=0;}
  if(ganda<0.005)return `${adjustedWhole} ${unit}`;
  return `${adjustedWhole} ${unit} + ${new Intl.NumberFormat('en-IN',{maximumFractionDigits:2}).format(ganda)} Ganda`;
}
export function unitAtStage(stage:string,line:any,deliveryUnit?:string){
  if(stage===(line.initial_stage||'order_received'))return line.initial_unit||line.package_type||'12-Churi Dibbi';
  if(stage==='order_received')return line.initial_unit||line.package_type||'12-Churi Dibbi';
  if(stage==='bought_from_stock'||stage==='sent_for_coloring'||stage==='colored_received')return 'Toda';
  if(stage==='received_in_godown'||stage==='sent_for_designing'||stage==='finished_received')return 'Katta';
  if(stage==='out_for_delivery')return deliveryUnit||line.delivery_package_type||line.package_type||'12-Churi Dibbi';
  return 'Toda';
}

export function getLineStageBalances(line:any,movements:any[],transfers:any[] = [],cancellations:any[] = []) {
  const balances:Record<string,number>=Object.fromEntries(CHURI_STAGES.map(stage=>[stage.id,0]));
  const initialStage=line.initial_stage||'order_received';
  const initialUnit=line.initial_unit||line.package_type||'Toda';
  balances[initialStage]=Number(line.ordered_quantity??line.ordered_toda??0)*banglesPerUnit(line,initialUnit);
  movements.filter(m=>m.order_line_id===line.id).forEach(m=>{
    balances[m.from_stage]=(balances[m.from_stage]||0)-Number(m.from_quantity)*banglesPerUnit(line,m.from_unit);
    balances[m.to_stage]=(balances[m.to_stage]||0)+Number(m.to_quantity)*banglesPerUnit(line,m.to_unit);
  });
  transfers.filter(t=>t.order_line_id===line.id).forEach(t=>{
    balances[t.source_stage]=(balances[t.source_stage]||0)-Number(t.source_quantity)*banglesPerUnit(line,t.source_unit);
  });
  cancellations.filter(c=>c.order_line_id===line.id).forEach(c=>{
    balances[c.stage]=(balances[c.stage]||0)-Number(c.quantity)*banglesPerUnit(line,c.unit);
  });
  return balances;
}

export function buildChuriStageStock(tracking:any) {
  const rows:Record<string,any>={};
  const addStageRow=(order:any,line:any,stage:any,color:string,unit:string,quantity:number)=>{
    if(quantity<=0.000001)return;
    const bangleType=line.bangle_type||order.bangle_type||'Bangle';
    const design=line.design_name_snapshot||order.design||'No design';
    const key=[bangleType,line.design_id||design,line.size,color,unit,stage.id].join('|');
    rows[key]??={category:'churi',item_name:`${bangleType} · ${design} · ${color||'Color not assigned'}`,size:`Size ${line.size} · ${stage.label}`,stage:stage.id,unit,quantity:0,display_name:`${bangleType} · ${design} · ${color||'Color not assigned'}`};
    rows[key].quantity+=quantity;
  };
  tracking.lines.forEach((line:any)=>{
    const order=tracking.orders.find((o:any)=>o.id===line.order_id);
    if(!order)return;
    const balances=getLineStageBalances(line,tracking.movements,tracking.stockTransfers||[],tracking.cancellations||[]);
    CHURI_STAGES.forEach(stage=>{
      if(stage.id==='order_received'||stage.id==='out_for_delivery')return;
      const value=balances[stage.id]||0;
      if(value<=0.000001)return;
      if(stage.id==='colored_received'&&!String(line.color||'').trim()){
        const colorTotals:Record<string,number>={};
        (tracking.stockColorReceipts||[]).filter((receipt:any)=>receipt.order_line_id===line.id).forEach((receipt:any)=>{colorTotals[receipt.color]=(colorTotals[receipt.color]||0)+Number(receipt.received_toda||0);});
        (tracking.stockTransfers||[]).filter((transfer:any)=>transfer.order_line_id===line.id&&transfer.source_stage===stage.id).forEach((transfer:any)=>{const color=transfer.color||'';colorTotals[color]=(colorTotals[color]||0)-Number(transfer.inventory_quantity||0);});
        (tracking.cancellations||[]).filter((cancel:any)=>cancel.order_line_id===line.id&&cancel.stage===stage.id).forEach((cancel:any)=>{const color=cancel.color||'';colorTotals[color]=(colorTotals[color]||0)-Number(cancel.quantity||0);});
        Object.entries(colorTotals).forEach(([color,quantity])=>addStageRow(order,line,stage,color,'Toda',Number(quantity)));
        return;
      }
      const units=[unitAtStage(stage.id,line)];
      units.forEach((unit:string)=>{
        const stageBangles=value;
        const quantity=stageBangles/banglesPerUnit(line,unit);
        if(quantity<=0.000001)return;
        addStageRow(order,line,stage,line.color||'',unit,quantity);
      });
    });
  });
  tracking.advance.forEach((row:any)=>{
    const key=['advance',row.bangle_type,row.size,row.color,row.unit].join('|');
    rows[key]??={category:'churi',item_name:`${row.bangle_type} · ${row.color}`,size:`Size ${row.size} · Advance stock`,unit:row.unit,quantity:0,display_name:`${row.bangle_type} · ${row.color}`};
    rows[key].quantity+=Number(row.quantity);
  });
  return Object.values(rows).sort((a:any,b:any)=>a.display_name.localeCompare(b.display_name)||a.size.localeCompare(b.size));
}
