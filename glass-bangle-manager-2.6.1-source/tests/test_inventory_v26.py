import tempfile
from pathlib import Path
from glass_bangle.db import Database


def test_colour_rows_can_cover_all_sizes_in_one_colour():
    with tempfile.TemporaryDirectory() as td:
        db = Database(Path(td) / 'x.sqlite3')
        bid = db.record_coloring_purchase([('2-8', 3), ('2-6', 4), ('2-4', 2), ('2-2', 1)])
        rows = db.save_coloring_allocations(bid, [
            ('2-8','Red',1.5), ('2-6','Red',4), ('2-4','Red',2), ('2-2','Red',1),
            ('2-8','Blue',0.5), ('2-8','Green',0.5), ('2-8','Yellow',0.5),
        ])
        assert {(r['size'], r['color']): r['allocated_toda'] for r in rows}[('2-6','Red')] == 4
        assert len(rows) == 7


def test_blank_matrix_cells_are_represented_by_omission():
    with tempfile.TemporaryDirectory() as td:
        db = Database(Path(td) / 'x.sqlite3')
        bid = db.record_coloring_purchase([('2-8', 3), ('2-6', 2)])
        rows = db.save_coloring_allocations(bid, [('2-8','Red',3), ('2-6','Blue',2)])
        assert len(rows) == 2


def test_batch_colour_count_is_unique_colours_not_matrix_cells():
    with tempfile.TemporaryDirectory() as td:
        db = Database(Path(td) / 'x.sqlite3')
        bid = db.record_coloring_purchase([('2-8', 3), ('2-6', 2)])
        db.save_coloring_allocations(bid, [
            ('2-8','Red',2), ('2-6','Red',1), ('2-8','Blue',1), ('2-6','Blue',1)
        ])
        row = db.list_coloring_batches()[0]
        assert row['allocation_count'] == 2
