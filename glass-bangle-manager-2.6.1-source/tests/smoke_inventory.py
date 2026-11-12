from glass_bangle.app import App


a = App()
try:
    tabs = a.tabs
    expected = ['New Design','Saved Designs','Global Prices','Price History','Materials','Inventory','Backup / Restore']
    assert all(x in tabs for x in expected)
    a.db.record_coloring_purchase([('2-2', 1.0), ('2-8', 0.5)])
    assert len(a.db.list_pending_coloring_lines()) == 2
    a.db.receive_colored_bangles(a.db.list_pending_coloring_lines()[0]['id'], 0.5)
    a.db.add_rhinestone_stock('Rhinestone A', 'Shadow', '', 120, packets=1, loose_gurus=5)
    a.db.add_sheet_stock('Sheet A', 100, 60)
    a.db.add_packing_stock('12-Churi Dibbi', 50)
    a.refresh_inventory()
    source = open('glass_bangle/app.py', encoding='utf-8').read()
    inventory_block = source[source.index('# ---------------- Inventory ----------------'):source.index('def build_backup')]
    assert 'Issue to Designer' not in inventory_block
    assert 'Add / Use' not in inventory_block
    assert 'Actual bangles counted' not in source
    assert 'Katta received after counting' in source
    print('GUI inventory smoke v2.3: PASS')
finally:
    a.on_close()
