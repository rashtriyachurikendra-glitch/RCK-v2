import tempfile
from pathlib import Path

import pytest

from glass_bangle.db import Database, BANGLES_PER_KATTA, BANGLES_PER_TODA


def test_coloured_receipt_is_entered_in_katta_not_bangles():
    with tempfile.TemporaryDirectory() as td:
        db = Database(Path(td) / 'x.sqlite3')
        db.record_coloring_purchase([('2-2', 2.0)])
        line = db.list_pending_coloring_lines()[0]
        db.receive_colored_bangles(line['id'], 1.5)
        batches = db.list_coloring_batches()
        assert abs(batches[0]['received_katta'] - 1.5) < 1e-9
        stock = db.colored_bangle_stock()
        row = next(x for x in stock if x['size'] == '2-2')
        assert abs(row['katta'] - 1.5) < 1e-9
        assert abs(row['bangles'] - 1.5 * BANGLES_PER_KATTA) < 1e-9


def test_coloured_receipt_cannot_exceed_remaining_katta():
    with tempfile.TemporaryDirectory() as td:
        db = Database(Path(td) / 'x.sqlite3')
        db.record_coloring_purchase([('2-2', 1.0)])
        line = db.list_pending_coloring_lines()[0]
        with pytest.raises(ValueError):
            db.receive_colored_bangles(line['id'], 1.82)


def test_rhinestone_metadata_and_variable_packet_size():
    with tempfile.TemporaryDirectory() as td:
        db = Database(Path(td) / 'x.sqlite3')
        db.add_rhinestone_stock('Crystal A', 'Colored', 'Ruby Red', 120, packets=2, loose_gurus=7)
        item = db.get_rhinestone_item('Crystal A')
        assert item['rhinestone_type'] == 'Colored'
        assert item['color'] == 'Ruby Red'
        assert item['gurus_per_packet'] == 120
        row = db.rhinestone_stock_summary()[0]
        assert row['gurus'] == 247
        assert row['full_packets'] == 2
        assert abs(row['loose_gurus'] - 7) < 1e-9
        assert row['total_rhinestones'] == 247 * 144


def test_rhinestone_colored_requires_color():
    with tempfile.TemporaryDirectory() as td:
        db = Database(Path(td) / 'x.sqlite3')
        with pytest.raises(ValueError):
            db.add_rhinestone_stock('Crystal B', 'Colored', '', 100, packets=1)


def test_rhinestone_type_is_required_for_new_stock():
    with tempfile.TemporaryDirectory() as td:
        db = Database(Path(td) / 'x.sqlite3')
        with pytest.raises(ValueError):
            db.add_rhinestone_stock('Crystal C', '', '', 100, packets=1)


def test_inventory_additions_do_not_create_out_transactions():
    with tempfile.TemporaryDirectory() as td:
        db = Database(Path(td) / 'x.sqlite3')
        db.add_rhinestone_stock('White A', 'White', '', 100, packets=1)
        db.add_sheet_stock('Sheet A', 10, 60)
        db.add_packing_stock('Lunchbox', 50)
        rows = db.inventory_ledger()
        assert all(r['direction'] == 1 for r in rows)


def test_custom_bangle_sizes_still_allowed():
    with tempfile.TemporaryDirectory() as td:
        db = Database(Path(td) / 'x.sqlite3')
        db.record_coloring_purchase([('3-0', 0.75), ('2-10', 1.25)])
        lines = db.list_pending_coloring_lines()
        assert {r['size'] for r in lines} == {'3-0', '2-10'}


if __name__ == '__main__':
    test_coloured_receipt_is_entered_in_katta_not_bangles()
    test_rhinestone_metadata_and_variable_packet_size()
    test_rhinestone_colored_requires_color()
    test_inventory_additions_do_not_create_out_transactions()
    test_custom_bangle_sizes_still_allowed()
    print('inventory v2.3 tests: PASS')
