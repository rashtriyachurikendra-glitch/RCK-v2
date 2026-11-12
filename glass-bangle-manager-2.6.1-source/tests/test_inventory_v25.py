import tempfile
from pathlib import Path
import sqlite3
import pytest
from glass_bangle.db import Database, BANGLES_PER_TODA, BANGLES_PER_KATTA, SCHEMA_VERSION


def test_two_step_coloring_batch_and_exact_color_totals():
    with tempfile.TemporaryDirectory() as td:
        db = Database(Path(td) / 'x.sqlite3')
        batch_id = db.record_coloring_purchase([('2-2', 5.0), ('2-4', 3.0)])
        # Step 1 is saved first.
        lines = db.coloring_batch_lines(batch_id)
        assert {r['size']: r['purchased_toda'] for r in lines} == {'2-2': 5.0, '2-4': 3.0}
        # Step 2 stores the colour split for each size.
        rows = db.save_coloring_allocations(batch_id, [
            ('2-2', 'Red', 2.0), ('2-2', 'Blue', 3.0),
            ('2-4', 'Red', 1.0), ('2-4', 'Green', 2.0),
        ])
        assert len(rows) == 4
        assert {(r['size'], r['color']): r['allocated_toda'] for r in rows}[('2-2','Red')] == 2.0
        b = db.list_coloring_batches()[0]
        assert b['allocation_status'] == 'Complete'
        assert abs(b['allocated_toda'] - 8.0) < 1e-9


def test_same_color_can_be_used_for_multiple_sizes_but_not_twice_for_same_size():
    with tempfile.TemporaryDirectory() as td:
        db = Database(Path(td) / 'x.sqlite3')
        bid = db.record_coloring_purchase([('2-2', 2), ('2-4', 2)])
        db.save_coloring_allocations(bid, [('2-2','Red',2), ('2-4','Red',2)])
        with pytest.raises(ValueError):
            db.save_coloring_allocations(bid, [('2-2','Red',1), ('2-2','Red',1), ('2-4','Blue',2)])


def test_colour_allocation_requires_exact_size_totals():
    with tempfile.TemporaryDirectory() as td:
        db = Database(Path(td) / 'x.sqlite3')
        bid = db.record_coloring_purchase([('2-2', 5), ('2-4', 3)])
        with pytest.raises(ValueError):
            db.save_coloring_allocations(bid, [('2-2','Red',4), ('2-4','Blue',3)])
        with pytest.raises(ValueError):
            db.save_coloring_allocations(bid, [('2-2','Red',5), ('2-4','Blue',2)])


def test_schema_is_current_and_additions_only():
    with tempfile.TemporaryDirectory() as td:
        db = Database(Path(td) / 'x.sqlite3')
        assert SCHEMA_VERSION == 16
        assert db.conn.execute('PRAGMA user_version').fetchone()[0] == 16
        db.record_coloring_purchase([('2-6', 1)])
        tx = db.inventory_ledger()
        assert tx == []


if __name__ == '__main__':
    test_two_step_coloring_batch_and_exact_color_totals()
    test_same_color_can_be_used_for_multiple_sizes_but_not_twice_for_same_size()
    test_colour_allocation_requires_exact_size_totals()
    test_schema_is_current_and_additions_only()
    print('inventory v2.5 tests: PASS')
