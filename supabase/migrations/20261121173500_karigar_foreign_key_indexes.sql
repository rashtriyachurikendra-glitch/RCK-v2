-- Index the new karigar ledger relationships that are queried by assignment,
-- order and movement when rendering profiles and reconstructing inventory.
create index if not exists churi_karigar_account_entries_assignment_id_idx
  on public.churi_karigar_account_entries(assignment_id);
create index if not exists churi_karigar_account_entries_order_line_id_idx
  on public.churi_karigar_account_entries(order_line_id);
create index if not exists churi_karigar_assignments_design_id_idx
  on public.churi_karigar_assignments(design_id);
create index if not exists churi_workflow_movements_karigar_id_idx
  on public.churi_workflow_movements(karigar_id);
create index if not exists costing_material_inventory_events_movement_id_idx
  on public.costing_material_inventory_events(movement_id);
create index if not exists costing_material_inventory_events_order_line_id_idx
  on public.costing_material_inventory_events(order_line_id);
