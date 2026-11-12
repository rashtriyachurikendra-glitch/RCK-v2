import tempfile
from pathlib import Path

from glass_bangle.db import Database, BANGLES_PER_TODA, BANGLES_PER_KATTA


def test_conversions():
    assert BANGLES_PER_TODA == 298
    assert BANGLES_PER_KATTA == 164


def test_coloring_purchase_by_size():
    with tempfile.TemporaryDirectory() as td:
        db = Database(Path(td) / 'x.sqlite3')
        db.record_coloring_purchase([('2-2', 2), ('2-6', 1.5)])
        batches = db.list_coloring_batches()
        assert batches[0]['status'] == 'Pending'
        assert abs(batches[0]['purchased_bangles'] - 3.5 * BANGLES_PER_TODA) < 1e-9
        lines = db.list_pending_coloring_lines()
        assert {x['size'] for x in lines} == {'2-2', '2-6'}


def test_rhinestone_units_with_material_specific_packet_size():
    with tempfile.TemporaryDirectory() as td:
        db = Database(Path(td) / 'x.sqlite3')
        db.add_rhinestone_stock('R1', 'LCT', '', 90, packets=2, loose_gurus=5)
        row = db.rhinestone_stock_summary()[0]
        assert row['gurus'] == 185
        assert row['full_packets'] == 2
        assert row['loose_gurus'] == 5


def test_sheet_lines_addition():
    with tempfile.TemporaryDirectory() as td:
        db = Database(Path(td) / 'x.sqlite3')
        db.add_sheet_stock('S1', 100, 60)
        assert db.inventory_stock('sheet')[0]['quantity'] == 6000


def test_packing_units_addition():
    with tempfile.TemporaryDirectory() as td:
        db = Database(Path(td) / 'x.sqlite3')
        db.add_packing_stock('12-Churi Dibbi', 500)
        db.add_packing_stock('Lunchbox', 100)
        assert {x['item_name']: x['quantity'] for x in db.inventory_stock('packing')} == {'12-Churi Dibbi': 500, 'Lunchbox': 100}


if __name__ == '__main__':
    test_conversions(); test_coloring_purchase_by_size(); test_rhinestone_units_with_material_specific_packet_size(); test_sheet_lines_addition(); test_packing_units_addition(); print('inventory legacy-compatible tests: PASS')
