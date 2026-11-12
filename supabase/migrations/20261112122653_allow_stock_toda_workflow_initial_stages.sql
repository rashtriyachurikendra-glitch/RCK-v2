alter table public.churi_work_order_lines
  drop constraint if exists churi_work_order_lines_initial_stage_check;

alter table public.churi_work_order_lines
  add constraint churi_work_order_lines_initial_stage_check
  check (
    initial_stage = any (
      array[
        'order_received'::text,
        'bought_from_stock'::text,
        'sent_for_coloring'::text,
        'colored_received'::text,
        'received_in_godown'::text,
        'finished_received'::text
      ]
    )
  );
