alter table public.churi_workflow_movements
  add constraint churi_whole_toda_katta_transfers
  check (
    to_stage not in ('bought_from_stock','sent_for_coloring','colored_received','received_in_godown','sent_for_designing')
    or to_quantity = trunc(to_quantity)
  ) not valid;
