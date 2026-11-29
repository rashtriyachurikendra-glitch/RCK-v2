create index if not exists churi_order_groups_bangle_type_idx
  on public.churi_order_groups (bangle_type);

create index if not exists churi_work_orders_bangle_type_idx
  on public.churi_work_orders (bangle_type);

create index if not exists designs_bangle_type_idx
  on public.designs (bangle_type);

create index if not exists churi_purchase_orders_order_group_id_idx
  on public.churi_purchase_orders (order_group_id);
