import json
import sqlite3
from datetime import datetime, timezone
from pathlib import Path

APP_VERSION = '2.6.1'
SCHEMA_VERSION = 16
GANDAS_PER_KATTA = 41
BANGLES_PER_GANDA = 4
BANGLES_PER_KATTA = GANDAS_PER_KATTA * BANGLES_PER_GANDA
GANDAS_PER_TODA = 74.5
BANGLES_PER_TODA = int(GANDAS_PER_TODA * BANGLES_PER_GANDA)
CHURI_BOXES_PER_KATTA = 13
LUNCHBOX_PACKETS = 6
MARKUP_RATE = 0.15


def now_iso():
    return datetime.now(timezone.utc).astimezone().isoformat(timespec='seconds')


def tutta_to_katta(toda_price: float) -> float:
    return float(toda_price) * GANDAS_PER_KATTA / GANDAS_PER_TODA


# Keep the public name used by older callers/tests while fixing the unit rules.
def toda_to_katta(toda_price: float) -> float:
    return tutta_to_katta(toda_price)


def calc_material_cost(method: str, price: float, usage: float = 0.0) -> float:
    """Return material cost per Katta.

    Supported UI methods are intentionally minimal:
      - Direct cost per Katta: price is already the Katta cost.
      - From 1 kg: price is ₹/kg and usage is Katta obtainable from 1 kg.
    Legacy methods are retained for old databases/backwards compatibility.
    """
    price = float(price)
    usage = float(usage)
    if price < 0 or usage < 0:
        raise ValueError('Material prices and quantities cannot be negative.')
    if method in ('Direct cost per Katta', 'Lump sum', 'Per katta'):
        return price
    if method in ('From 1 kg', 'Per kg'):
        if usage <= 0:
            raise ValueError('For 1 kg costing, Katta obtainable from 1 kg must be greater than zero.')
        return price / usage
    if method == 'Per bangle':
        return price * BANGLES_PER_KATTA
    raise ValueError('Unknown material cost method.')


def calc_weighted_material_cost(units_per_bangle: float, sample_units: float, sample_weight_g: float, price_per_kg: float) -> dict:
    """Calculate material cost from actual pieces-per-bangle + a weighed sample + ₹/kg.

    Example: 3 pieces/bangle, 50 pieces weigh 8 g, price is ₹500/kg.
    One bangle uses 3 * (8/50) g.
    """
    units = float(units_per_bangle)
    sample_n = float(sample_units)
    sample_weight = float(sample_weight_g)
    pricekg = float(price_per_kg)
    if units <= 0:
        raise ValueError('Number of material units per bangle must be greater than zero.')
    if sample_n <= 0:
        raise ValueError('Number of sample units weighed must be greater than zero.')
    if sample_weight <= 0:
        raise ValueError('Weight of the weighed sample must be greater than zero.')
    if pricekg < 0:
        raise ValueError('Material price per kg cannot be negative.')
    weight_per_unit_g = sample_weight / sample_n
    weight_per_bangle_g = units * weight_per_unit_g
    kg_per_bangle = weight_per_bangle_g / 1000.0
    cost_per_bangle = kg_per_bangle * pricekg
    cost_per_katta = cost_per_bangle * BANGLES_PER_KATTA
    return {
        'units_per_bangle': units,
        'sample_units': sample_n,
        'sample_weight_g': sample_weight,
        # Backwards-compatible alias for older callers.
        'weight_20_units_g': sample_weight,
        'weight_per_unit_g': weight_per_unit_g,
        'weight_per_bangle_g': weight_per_bangle_g,
        'kg_per_bangle': kg_per_bangle,
        'price_per_kg': pricekg,
        'cost_per_bangle': cost_per_bangle,
        'derived_cost': cost_per_katta,
    }


def recalc_model(m: dict) -> dict:
    # New business unit rule: 1 Katta = 41 ganda, and 1 ganda = 4 bangles.
    sheet_material_total = float(m.get('sheet_material_cost_per_bangle', m.get('sheet_price_per_bangle', 0))) * BANGLES_PER_KATTA
    # For backwards compatibility, keep the legacy field synchronized.
    m['sheet_price_per_bangle'] = float(m.get('sheet_material_cost_per_bangle', m.get('sheet_price_per_bangle', 0)))
    material_total = sum(float(x.get('derived_cost', 0)) for x in m.get('materials', []))
    if m.get('design_type') == 'Hand Made Design':
        # Thekedari is a global ₹/Katta charge. Karigari is a global ₹/piece
        # charge applied once for every material piece pasted on one bangle.
        if 'karigari_per_piece' in m and m.get('materials'):
            total_units_per_bangle = sum(float(x.get('units_per_bangle', 0)) for x in m.get('materials', []))
            m['karigari_cost'] = total_units_per_bangle * float(m.get('karigari_per_piece', 0)) * BANGLES_PER_KATTA
        # Legacy records retain their stored karigari_cost until converted to the new model.
        base = (
            float(m.get('katta_price', 0))
            + sheet_material_total
            + material_total
            + float(m.get('dhekedari_cost', 0))
            + float(m.get('karigari_cost', 0))
            + float(m.get('colouring_cost', 0))
            + float(m.get('other_expenses', 0))
        )
    else:
        base = (
            float(m.get('katta_price', 0))
            + sheet_material_total
            + material_total
            + float(m.get('making_cost', 0))
            + float(m.get('colouring_cost', 0))
            + float(m.get('other_expenses', 0))
        )

    churi_mfg = base / CHURI_BOXES_PER_KATTA + float(m.get('dibbi_packing', 0))
    churi_profit = churi_mfg * MARKUP_RATE
    # One Lunchbox contains 6 packets of 12-Churi. The 12-Churi price includes
    # its own dibbi packing, so remove that ₹/box packing component before
    # multiplying by 6, then add the Lunchbox packing charge.
    dibbi_packing = float(m.get('dibbi_packing', 0))
    lunchbox_packing = float(m.get('lunchbox_packing', 0))
    twelve_churi_without_dibbi = churi_mfg - dibbi_packing
    lunch_mfg = twelve_churi_without_dibbi * LUNCHBOX_PACKETS + lunchbox_packing
    lunch_profit = lunch_mfg * MARKUP_RATE

    m['gandas_per_katta'] = GANDAS_PER_KATTA
    m['bangles_per_ganda'] = BANGLES_PER_GANDA
    m['bangles_per_katta'] = BANGLES_PER_KATTA
    m['sheet_material_total'] = sheet_material_total
    m['sheet_total'] = sheet_material_total
    m['material_total'] = material_total
    m['manufacturing_cost'] = base
    m['katta_profit'] = base * MARKUP_RATE
    m['katta_selling_price'] = base + m['katta_profit']
    m['churi_boxes_per_katta'] = CHURI_BOXES_PER_KATTA
    m['churi_manufacturing_price'] = churi_mfg
    m['churi_profit'] = churi_profit
    m['churi_selling_price'] = churi_mfg + churi_profit
    m['lunchbox_manufacturing_price'] = lunch_mfg
    m['lunchbox_profit'] = lunch_profit
    m['lunchbox_selling_price'] = lunch_mfg + lunch_profit
    m['markup_rate'] = MARKUP_RATE
    return m


class Database:
    def __init__(self, db_path=None):
        base = Path.home() / '.local' / 'share' / 'glass-bangle-manager'
        base.mkdir(parents=True, exist_ok=True)
        self.path = Path(db_path) if db_path else base / 'glass_bangle.sqlite3'
        self.path.parent.mkdir(parents=True, exist_ok=True)
        self.conn = sqlite3.connect(self.path)
        self.conn.row_factory = sqlite3.Row
        self.conn.execute('PRAGMA foreign_keys = ON')
        self.conn.execute('PRAGMA journal_mode = WAL')
        self.conn.execute('PRAGMA synchronous = NORMAL')
        self.migrate()

    def close(self):
        if getattr(self, 'conn', None):
            self.conn.close()

    def migrate(self):
        version = self.conn.execute('PRAGMA user_version').fetchone()[0]
        if version < 1:
            self.conn.executescript('''
            CREATE TABLE IF NOT EXISTS designs (
                id INTEGER PRIMARY KEY AUTOINCREMENT,
                name TEXT NOT NULL UNIQUE COLLATE NOCASE,
                design_type TEXT NOT NULL CHECK (design_type IN ('Rhinestone Sheet Design','Hand Made Design')),
                bangle_type TEXT NOT NULL CHECK (bangle_type IN ('Chaupela','Panali')),
                model_json TEXT NOT NULL,
                created_at TEXT NOT NULL,
                updated_at TEXT NOT NULL
            );

            CREATE TABLE IF NOT EXISTS design_materials (
                id INTEGER PRIMARY KEY AUTOINCREMENT,
                design_id INTEGER NOT NULL REFERENCES designs(id) ON DELETE CASCADE,
                material_name TEXT NOT NULL,
                cost_method TEXT NOT NULL CHECK (cost_method IN ('Per kg','Lump sum','Per bangle','Per katta','Direct cost per Katta','From 1 kg')),
                price REAL NOT NULL CHECK (price >= 0),
                usage REAL NOT NULL CHECK (usage >= 0),
                derived_cost REAL NOT NULL CHECK (derived_cost >= 0)
            );

            CREATE TABLE IF NOT EXISTS global_prices (
                key TEXT PRIMARY KEY,
                label TEXT NOT NULL,
                value REAL NOT NULL CHECK (value >= 0),
                unit TEXT NOT NULL,
                updated_at TEXT NOT NULL
            );

            CREATE TABLE IF NOT EXISTS price_history (
                id INTEGER PRIMARY KEY AUTOINCREMENT,
                design_id INTEGER NOT NULL REFERENCES designs(id) ON DELETE CASCADE,
                design_name TEXT NOT NULL,
                field_name TEXT NOT NULL,
                previous_value REAL NOT NULL,
                new_value REAL NOT NULL,
                changed_at TEXT NOT NULL
            );

            CREATE TABLE IF NOT EXISTS global_update_history (
                id INTEGER PRIMARY KEY AUTOINCREMENT,
                global_key TEXT NOT NULL,
                old_value REAL NOT NULL,
                new_value REAL NOT NULL,
                affected_count INTEGER NOT NULL,
                applied_at TEXT NOT NULL
            );

            CREATE INDEX IF NOT EXISTS idx_designs_type ON designs(design_type);
            CREATE INDEX IF NOT EXISTS idx_price_history_design ON price_history(design_id);
            CREATE INDEX IF NOT EXISTS idx_materials_design ON design_materials(design_id);
            INSERT OR IGNORE INTO global_prices(key,label,value,unit,updated_at) VALUES
              ('chaupela_toda','Chaupela Toda price',0,'₹ / Toda',datetime('now')),
              ('panali_toda','Panali Toda price',0,'₹ / Toda',datetime('now')),
              ('making_cost','Making / designing cost',0,'₹ / Katta',datetime('now')),
              ('colouring','Colouring price',11,'₹ / Katta',datetime('now')),
              ('other_expenses','Other expenses',10,'₹ / Katta',datetime('now')),
              ('dibbi_packing','12-Churi dibbi packing',3,'₹ / box',datetime('now')),
              ('lunchbox_packing','Lunchbox packing',22,'₹ / lunchbox',datetime('now')),
              ('dhekedari_cost','Thekedari price (Hand Made)',0,'₹ / Katta',datetime('now')),
              ('karigari_per_piece','Karigari per piece (Hand Made)',0,'₹ / piece',datetime('now'));
            PRAGMA user_version=1;
            ''')
            self.conn.commit()
            version = 1

        if version < 2:
            # Add global making cost without altering user data.
            self.conn.execute(
                "INSERT OR IGNORE INTO global_prices(key,label,value,unit,updated_at) VALUES(?,?,?,?,?)",
                ('making_cost', 'Making / designing cost', 0, '₹ / Katta', now_iso()),
            )
            # Existing models retain their raw values, but become explicitly tagged as legacy.
            for row in self.conn.execute('SELECT id, model_json FROM designs').fetchall():
                model = json.loads(row['model_json'])
                model.setdefault('model_version', 2)
                model.setdefault('sheet_material_cost_per_bangle', model.get('sheet_price_per_bangle', 0))
                model.setdefault('global_sources', {})
                self.conn.execute('UPDATE designs SET model_json=? WHERE id=?', (json.dumps(model, ensure_ascii=False), row['id']))
            self.conn.execute('PRAGMA user_version=2')
            self.conn.commit()
            version = 2

        if version < 3:
            # v1.3: Lunchbox contains 6 packets of 12-Churi. The previous
            # application default was ₹20; migrate only that untouched legacy
            # default to the user's new ₹22 packing value. A user-modified value
            # is preserved.
            self.conn.execute(
                "UPDATE global_prices SET value=22, updated_at=? WHERE key='lunchbox_packing' AND value=20",
                (now_iso(),),
            )
            self.conn.execute('PRAGMA user_version=3')
            self.conn.commit()
            version = 3

        if version < 4:
            # v1.4: Hand Made designs now have two additional design-specific
            # costs. Existing designs retain their original totals because the
            # new fields default to zero.
            for row in self.conn.execute("SELECT id, model_json FROM designs WHERE design_type='Hand Made Design'").fetchall():
                model = json.loads(row['model_json'])
                model.setdefault('dhekedari_cost', 0.0)
                model.setdefault('karigari_cost', 0.0)
                model.setdefault('model_version', 3)
                self.conn.execute('UPDATE designs SET model_json=? WHERE id=?', (json.dumps(model, ensure_ascii=False), row['id']))
            self.conn.execute('PRAGMA user_version=4')
            self.conn.commit()
            version = 4

        if version < 5:
            # v1.6: Hand Made material costing uses piece count on one bangle,
            # weight of 20 sample units, and material price per kg. Global
            # Thekedari is per Katta; Global Karigari is per pasted piece.
            cols = {r['name'] for r in self.conn.execute('PRAGMA table_info(design_materials)').fetchall()}
            for name, sql in {
                'units_per_bangle': 'ALTER TABLE design_materials ADD COLUMN units_per_bangle REAL NOT NULL DEFAULT 0',
                'weight_20_units_g': 'ALTER TABLE design_materials ADD COLUMN weight_20_units_g REAL NOT NULL DEFAULT 0',
                'price_per_kg': 'ALTER TABLE design_materials ADD COLUMN price_per_kg REAL NOT NULL DEFAULT 0',
                'cost_per_bangle': 'ALTER TABLE design_materials ADD COLUMN cost_per_bangle REAL NOT NULL DEFAULT 0',
            }.items():
                if name not in cols:
                    self.conn.execute(sql)
            self.conn.execute(
                "INSERT OR IGNORE INTO global_prices(key,label,value,unit,updated_at) VALUES(?,?,?,?,?)",
                ('dhekedari_cost', 'Thekedari price (Hand Made)', 0, '₹ / Katta', now_iso()),
            )
            self.conn.execute(
                "INSERT OR IGNORE INTO global_prices(key,label,value,unit,updated_at) VALUES(?,?,?,?,?)",
                ('karigari_per_piece', 'Karigari per piece (Hand Made)', 0, '₹ / piece', now_iso()),
            )
            self.conn.execute('PRAGMA user_version=5')
            self.conn.commit()
            version = 5

        if version < 6:
            # v1.7: sample size is no longer fixed at 20 pieces. Store the
            # actual number of pieces weighed and their total sample weight.
            cols = {r['name'] for r in self.conn.execute('PRAGMA table_info(design_materials)').fetchall()}
            if 'sample_units' not in cols:
                self.conn.execute('ALTER TABLE design_materials ADD COLUMN sample_units REAL NOT NULL DEFAULT 20')
            if 'sample_weight_g' not in cols:
                self.conn.execute('ALTER TABLE design_materials ADD COLUMN sample_weight_g REAL NOT NULL DEFAULT 0')
            self.conn.execute(
                '''UPDATE design_materials SET sample_units=20, sample_weight_g=weight_20_units_g
                   WHERE sample_weight_g=0 AND weight_20_units_g>0'''
            )
            self.conn.execute('''
                CREATE TABLE IF NOT EXISTS material_measurements (
                    material_name TEXT PRIMARY KEY COLLATE NOCASE,
                    sample_units REAL NOT NULL CHECK(sample_units > 0),
                    sample_weight_g REAL NOT NULL CHECK(sample_weight_g > 0),
                    price_per_kg REAL NOT NULL CHECK(price_per_kg >= 0),
                    updated_at TEXT NOT NULL
                )
            ''')
            self.conn.execute('PRAGMA user_version=6')
            self.conn.commit()
            version = 6

        if version < 7:
            # v1.8: material master prices can be updated centrally.  Design
            # material rows carry material_price_source in model JSON so a
            # manually overridden design price is protected from later master
            # price updates.
            self.conn.execute('''
                CREATE TABLE IF NOT EXISTS material_update_history (
                    id INTEGER PRIMARY KEY AUTOINCREMENT,
                    material_name TEXT NOT NULL,
                    old_price_per_kg REAL NOT NULL,
                    new_price_per_kg REAL NOT NULL,
                    affected_count INTEGER NOT NULL,
                    applied_at TEXT NOT NULL
                )
            ''')
            self.conn.execute('PRAGMA user_version=7')
            self.conn.commit()
            version = 7

        if version < 8:
            # v1.9: classify reusable material records so the Materials tab can
            # show separate business views for sheet/rhinestone vs hand-made.
            cols = {r['name'] for r in self.conn.execute('PRAGMA table_info(material_measurements)').fetchall()}
            if 'category' not in cols:
                self.conn.execute("ALTER TABLE material_measurements ADD COLUMN category TEXT NOT NULL DEFAULT 'Hand Made Bangle Material Cost'")
            self.conn.execute('''
                UPDATE material_measurements
                SET category='Hand Made Bangle Material Cost'
                WHERE category IS NULL OR TRIM(category)=''
            ''')
            self.conn.execute('PRAGMA user_version=8')
            self.conn.commit()
            version = 8

        if version < 9:
            # v1.9.1: repair material-master linkage for existing Hand Made designs.
            # Designs from older releases may not have material_price_source in
            # model_json. Link a material to the master only when ALL reusable
            # measurement inputs and the current price match exactly; this keeps
            # deliberate design-specific overrides protected.
            masters = {}
            for r in self.conn.execute('SELECT * FROM material_measurements').fetchall():
                masters[r['material_name'].strip().casefold()] = dict(r)
            for row in self.conn.execute("SELECT id, model_json FROM designs WHERE design_type='Hand Made Design'").fetchall():
                model = json.loads(row['model_json'])
                changed = False
                for mat in model.get('materials', []):
                    key = str(mat.get('material_name', '')).strip().casefold()
                    master = masters.get(key)
                    if not master:
                        continue
                    same_measurement = (
                        abs(float(mat.get('sample_units', 20)) - float(master['sample_units'])) < 1e-9 and
                        abs(float(mat.get('sample_weight_g', mat.get('weight_20_units_g', 0))) - float(master['sample_weight_g'])) < 1e-9 and
                        abs(float(mat.get('price_per_kg', mat.get('price', 0))) - float(master['price_per_kg'])) < 1e-9
                    )
                    if same_measurement and mat.get('material_price_source') != 'global_material':
                        mat['material_price_source'] = 'global_material'
                        changed = True
                if changed:
                    self.conn.execute('UPDATE designs SET model_json=? WHERE id=?', (json.dumps(model, ensure_ascii=False), row['id']))
            self.conn.execute('PRAGMA user_version=9')
            self.conn.commit()
            version = 9

        if version < 10:
            # v2.0: normalize the new material-tab behavior. Sheet Design
            # material costs are sourced directly from existing designs; the
            # hand-made material master remains the reusable kg-based source.
            self.conn.execute('PRAGMA user_version=10')
            self.conn.commit()
            version = 10

        if version < 11:
            # v2.1: keep normalized design_materials synchronized with the
            # authoritative model_json material data. This repairs stale child
            # rows created before central material-price updates were added.
            for row in self.conn.execute('SELECT id, model_json FROM designs').fetchall():
                try:
                    model = json.loads(row['model_json'])
                    mats = model.get('materials', [])
                    self.conn.execute('DELETE FROM design_materials WHERE design_id=?', (row['id'],))
                    self._replace_materials(row['id'], mats)
                except Exception:
                    continue
            self.conn.execute('PRAGMA user_version=11')
            self.conn.commit()
            version = 11

        if version < 12:
            # v2.2: manufacturing inventory uses business-specific units.
            self.conn.executescript("""
                CREATE TABLE IF NOT EXISTS coloring_batches (
                    id INTEGER PRIMARY KEY AUTOINCREMENT,
                    note TEXT NOT NULL DEFAULT '',
                    purchased_at TEXT NOT NULL,
                    sent_to_coloring_at TEXT NOT NULL,
                    created_at TEXT NOT NULL,
                    updated_at TEXT NOT NULL
                );
                CREATE TABLE IF NOT EXISTS coloring_batch_lines (
                    id INTEGER PRIMARY KEY AUTOINCREMENT,
                    batch_id INTEGER NOT NULL REFERENCES coloring_batches(id) ON DELETE CASCADE,
                    size TEXT NOT NULL,
                    purchased_toda REAL NOT NULL CHECK(purchased_toda > 0),
                    purchased_bangles REAL NOT NULL CHECK(purchased_bangles > 0),
                    received_bangles REAL NOT NULL DEFAULT 0 CHECK(received_bangles >= 0),
                    UNIQUE(batch_id, size)
                );
                CREATE TABLE IF NOT EXISTS inventory_sheet_batches (
                    id INTEGER PRIMARY KEY AUTOINCREMENT,
                    material_name TEXT NOT NULL,
                    sheet_count REAL NOT NULL CHECK(sheet_count > 0),
                    lines_per_sheet REAL NOT NULL CHECK(lines_per_sheet > 0),
                    total_lines REAL NOT NULL CHECK(total_lines > 0),
                    purchased_at TEXT NOT NULL,
                    note TEXT NOT NULL DEFAULT '',
                    created_at TEXT NOT NULL
                );
                CREATE TABLE IF NOT EXISTS inventory_transactions (
                    id INTEGER PRIMARY KEY AUTOINCREMENT,
                    category TEXT NOT NULL CHECK(category IN ('colored_bangle','rhinestone','sheet','packing')),
                    item_name TEXT NOT NULL,
                    size TEXT,
                    unit TEXT NOT NULL,
                    quantity REAL NOT NULL CHECK(quantity > 0),
                    direction INTEGER NOT NULL CHECK(direction IN (-1,1)),
                    reference_type TEXT,
                    reference_id INTEGER,
                    note TEXT NOT NULL DEFAULT '',
                    created_at TEXT NOT NULL
                );
                CREATE INDEX IF NOT EXISTS idx_inv_tx_category_item ON inventory_transactions(category,item_name);
                CREATE INDEX IF NOT EXISTS idx_inv_tx_bangle_size ON inventory_transactions(category,size);
                CREATE INDEX IF NOT EXISTS idx_coloring_line_batch ON coloring_batch_lines(batch_id);
            """)
            self.conn.execute('PRAGMA user_version=12')
            self.conn.commit()
            version = 12

        if version < 13:
            # v2.3: coloured receipts are entered as the Katta count obtained
            # after physically counting returned bangles. Existing counts are
            # preserved and converted for the new field.
            cols = {r['name'] for r in self.conn.execute('PRAGMA table_info(coloring_batch_lines)').fetchall()}
            if 'received_katta' not in cols:
                self.conn.execute('ALTER TABLE coloring_batch_lines ADD COLUMN received_katta REAL NOT NULL DEFAULT 0')
            self.conn.execute(
                'UPDATE coloring_batch_lines SET received_katta = received_bangles / ? WHERE ABS(received_katta) < 1e-12 AND received_bangles > 0',
                (BANGLES_PER_KATTA,)
            )
            self.conn.execute('PRAGMA user_version=13')
            self.conn.commit()
            version = 13

        if version < 14:
            # v2.3: retain the real rhinestone packaging/type details. Legacy
            # rows are left unspecified rather than guessed. New additions must
            # provide type, colour when applicable, and Gurus per packet.
            self.conn.executescript("""
                CREATE TABLE IF NOT EXISTS inventory_rhinestone_items (
                    material_name TEXT PRIMARY KEY COLLATE NOCASE,
                    rhinestone_type TEXT NOT NULL DEFAULT '',
                    color TEXT NOT NULL DEFAULT '',
                    gurus_per_packet REAL NOT NULL DEFAULT 0 CHECK(gurus_per_packet >= 0),
                    created_at TEXT NOT NULL,
                    updated_at TEXT NOT NULL
                );
                CREATE INDEX IF NOT EXISTS idx_rh_items_type ON inventory_rhinestone_items(rhinestone_type);
            """)
            now = now_iso()
            for row in self.conn.execute("SELECT DISTINCT item_name FROM inventory_transactions WHERE category='rhinestone'").fetchall():
                self.conn.execute(
                    'INSERT OR IGNORE INTO inventory_rhinestone_items(material_name,rhinestone_type,color,gurus_per_packet,created_at,updated_at) VALUES(?,?,?,?,?,?)',
                    (row['item_name'], '', '', 0, now, now)
                )
            self.conn.execute('PRAGMA user_version=14')
            self.conn.commit()
            version = 14

        if version < 15:
            # v2.5: raw bangle colouring is entered in two stages. First the
            # total Toda is recorded by size. After saving, the user records
            # the colour allocation for each size, again in Toda. Allocation
            # is metadata for the colouring batch only; it does not consume or
            # deduct inventory in this addition-only phase.
            self.conn.executescript("""
                CREATE TABLE IF NOT EXISTS coloring_batch_allocations (
                    id INTEGER PRIMARY KEY AUTOINCREMENT,
                    line_id INTEGER NOT NULL REFERENCES coloring_batch_lines(id) ON DELETE CASCADE,
                    color TEXT NOT NULL,
                    allocated_toda REAL NOT NULL CHECK(allocated_toda > 0),
                    created_at TEXT NOT NULL,
                    updated_at TEXT NOT NULL
                );
                CREATE UNIQUE INDEX IF NOT EXISTS idx_color_alloc_line_color
                    ON coloring_batch_allocations(line_id, color COLLATE NOCASE);
                CREATE INDEX IF NOT EXISTS idx_color_alloc_line ON coloring_batch_allocations(line_id);
            """)
            self.conn.execute('PRAGMA user_version=15')
            self.conn.commit()
            version = 15

        if version < 16:
            # v2.5.2 hardening: some databases can legitimately report
            # user_version=15 while the colour-allocation table is missing
            # (for example if an earlier update was interrupted after the
            # version marker was written). Repair that state idempotently.
            self.conn.executescript("""
                CREATE TABLE IF NOT EXISTS coloring_batch_allocations (
                    id INTEGER PRIMARY KEY AUTOINCREMENT,
                    line_id INTEGER NOT NULL REFERENCES coloring_batch_lines(id) ON DELETE CASCADE,
                    color TEXT NOT NULL,
                    allocated_toda REAL NOT NULL CHECK(allocated_toda > 0),
                    created_at TEXT NOT NULL,
                    updated_at TEXT NOT NULL
                );
                CREATE UNIQUE INDEX IF NOT EXISTS idx_color_alloc_line_color
                    ON coloring_batch_allocations(line_id, color COLLATE NOCASE);
                CREATE INDEX IF NOT EXISTS idx_color_alloc_line ON coloring_batch_allocations(line_id);
            """)
            self.conn.execute('PRAGMA user_version=16')
            self.conn.commit()
            version = 16
        else:
            # Defensive repair for databases already marked v16+ but missing
            # the table due to a partial/legacy upgrade. This is idempotent.
            self.conn.executescript("""
                CREATE TABLE IF NOT EXISTS coloring_batch_allocations (
                    id INTEGER PRIMARY KEY AUTOINCREMENT,
                    line_id INTEGER NOT NULL REFERENCES coloring_batch_lines(id) ON DELETE CASCADE,
                    color TEXT NOT NULL,
                    allocated_toda REAL NOT NULL CHECK(allocated_toda > 0),
                    created_at TEXT NOT NULL,
                    updated_at TEXT NOT NULL
                );
                CREATE UNIQUE INDEX IF NOT EXISTS idx_color_alloc_line_color
                    ON coloring_batch_allocations(line_id, color COLLATE NOCASE);
                CREATE INDEX IF NOT EXISTS idx_color_alloc_line ON coloring_batch_allocations(line_id);
            """)
            self.conn.commit()

        self._ensure_coloring_allocation_schema()

    def _ensure_coloring_allocation_schema(self):
        """Ensure colour-allocation storage exists even in databases with incomplete legacy migrations."""
        self.conn.executescript("""
            CREATE TABLE IF NOT EXISTS coloring_batch_allocations (
                id INTEGER PRIMARY KEY AUTOINCREMENT,
                line_id INTEGER NOT NULL REFERENCES coloring_batch_lines(id) ON DELETE CASCADE,
                color TEXT NOT NULL,
                allocated_toda REAL NOT NULL CHECK(allocated_toda > 0),
                created_at TEXT NOT NULL,
                updated_at TEXT NOT NULL
            );
            CREATE UNIQUE INDEX IF NOT EXISTS idx_color_alloc_line_color
                ON coloring_batch_allocations(line_id, color COLLATE NOCASE);
            CREATE INDEX IF NOT EXISTS idx_color_alloc_line ON coloring_batch_allocations(line_id);
        """)
        self.conn.commit()

    def backup(self, dest):
        dest = Path(dest)
        dest.parent.mkdir(parents=True, exist_ok=True)
        target = sqlite3.connect(dest)
        with target:
            self.conn.backup(target)
        target.close()

    def restore(self, src):
        src = Path(src)
        if not src.exists():
            raise FileNotFoundError(src)
        test = sqlite3.connect(src)
        try:
            integrity = test.execute('PRAGMA integrity_check').fetchone()[0]
            version = test.execute('PRAGMA user_version').fetchone()[0]
            if integrity != 'ok' or version < 1:
                raise ValueError('The selected file is not a supported Glass Bangle database.')
        finally:
            test.close()
        self.close()
        safety = self.path.with_suffix('.pre-restore.sqlite3')
        if self.path.exists():
            import shutil
            shutil.copy2(self.path, safety)
        import shutil
        shutil.copy2(src, self.path)
        self.__init__(self.path)

    def globals(self):
        return {r['key']: dict(r) for r in self.conn.execute('SELECT * FROM global_prices ORDER BY rowid')}

    def set_global(self, key, value):
        value = float(value)
        if value < 0:
            raise ValueError('Prices cannot be negative.')
        row = self.conn.execute('SELECT value FROM global_prices WHERE key=?', (key,)).fetchone()
        if row is None:
            raise ValueError(f'Unknown global price: {key}')
        old = float(row[0])
        ts = now_iso()
        self.conn.execute('UPDATE global_prices SET value=?,updated_at=? WHERE key=?', (value, ts, key))
        self.conn.commit()
        return old, value

    def list_designs(self, design_type=None, search=''):
        q = 'SELECT * FROM designs'
        params = []
        where = []
        if design_type:
            where.append('design_type=?')
            params.append(design_type)
        if search:
            where.append('name LIKE ?')
            params.append(f'%{search}%')
        if where:
            q += ' WHERE ' + ' AND '.join(where)
        q += ' ORDER BY name COLLATE NOCASE'
        return self.conn.execute(q, params).fetchall()

    def get_design(self, design_id):
        row = self.conn.execute('SELECT * FROM designs WHERE id=?', (design_id,)).fetchone()
        if not row:
            return None
        obj = dict(row)
        obj['model'] = json.loads(obj.pop('model_json'))
        # The model_json is the authoritative saved calculation, including the
        # current material price/cost. The normalized design_materials table is
        # retained for compatibility/indexing, but older rows can otherwise be
        # stale after a central material-price update. Prefer model materials.
        model_materials = obj['model'].get('materials')
        if isinstance(model_materials, list):
            obj['materials'] = model_materials
        else:
            obj['materials'] = [dict(r) for r in self.conn.execute(
                'SELECT * FROM design_materials WHERE design_id=? ORDER BY id', (design_id,)
            )]
        return obj

    def save_design(self, model, design_id=None):
        model = recalc_model(dict(model))
        name = str(model.get('name', '')).strip()
        if not name:
            raise ValueError('Design name cannot be empty.')
        ts = now_iso()
        model['model_version'] = 4
        model_json = json.dumps(model, ensure_ascii=False)
        materials = model.get('materials', [])

        with self.conn:
            if design_id is None:
                cur = self.conn.execute(
                    'INSERT INTO designs(name,design_type,bangle_type,model_json,created_at,updated_at) VALUES (?,?,?,?,?,?)',
                    (name, model['design_type'], model['bangle_type'], model_json, ts, ts),
                )
                design_id = cur.lastrowid
                self._replace_materials(design_id, materials)
            else:
                old = self.get_design(design_id)
                if not old:
                    raise ValueError('Design not found.')
                self._record_price_history(old, model, materials, ts)
                self.conn.execute(
                    'UPDATE designs SET name=?,design_type=?,bangle_type=?,model_json=?,updated_at=? WHERE id=?',
                    (name, model['design_type'], model['bangle_type'], model_json, ts, design_id),
                )
                self.conn.execute('DELETE FROM design_materials WHERE design_id=?', (design_id,))
                self._replace_materials(design_id, materials)
        return design_id

    def _replace_materials(self, design_id, materials):
        for m in materials:
            self.conn.execute(
                '''INSERT INTO design_materials(
                    design_id,material_name,cost_method,price,usage,derived_cost,
                    units_per_bangle,weight_20_units_g,price_per_kg,cost_per_bangle, sample_units, sample_weight_g
                ) VALUES(?,?,?,?,?,?,?,?,?,?,?,?)''',
                (
                    design_id, m['material_name'], 'Per kg',
                    float(m.get('price', m.get('price_per_kg', 0))), float(m.get('usage', 0)), float(m.get('derived_cost', 0)),
                    float(m.get('units_per_bangle', 0)), float(m.get('weight_20_units_g', m.get('sample_weight_g', 0))),
                    float(m.get('price_per_kg', m.get('price', 0))), float(m.get('cost_per_bangle', 0)),
                    float(m.get('sample_units', 20)), float(m.get('sample_weight_g', m.get('weight_20_units_g', 0))),
                ),
            )

    def _record_price_history(self, old, model, new_materials, ts):
        oldm = old['model']
        newm = model
        labels = {
            'katta_price': 'Katta price',
            'sheet_material_cost_per_bangle': 'Material cost per bangle',
            'making_cost': 'Making / designing cost',
            'colouring_cost': 'Colouring cost',
            'other_expenses': 'Other expenses',
            'dibbi_packing': '12-Churi dibbi packing',
            'lunchbox_packing': 'Lunchbox packing',
            'dhekedari_cost': 'Dhekedari cost',
            'karigari_cost': 'Karigari cost',
        }
        for key, label in labels.items():
            oldv = float(oldm.get(key, oldm.get('sheet_price_per_bangle', 0) if key == 'sheet_material_cost_per_bangle' else 0))
            newv = float(newm.get(key, newm.get('sheet_price_per_bangle', 0) if key == 'sheet_material_cost_per_bangle' else 0))
            if abs(oldv - newv) > 1e-9:
                self.conn.execute(
                    'INSERT INTO price_history(design_id,design_name,field_name,previous_value,new_value,changed_at) VALUES(?,?,?,?,?,?)',
                    (old['id'], model['name'].strip(), label, oldv, newv, ts),
                )

        old_by_name = {m['material_name']: m for m in old.get('materials', [])}
        new_by_name = {m['material_name']: m for m in new_materials}
        for name, newmat in new_by_name.items():
            if name in old_by_name:
                oldv = float(old_by_name[name].get('derived_cost', 0))
                newv = float(newmat.get('derived_cost', 0))
                if abs(oldv - newv) > 1e-9:
                    self.conn.execute(
                        'INSERT INTO price_history(design_id,design_name,field_name,previous_value,new_value,changed_at) VALUES(?,?,?,?,?,?)',
                        (old['id'], model['name'].strip(), f'Material: {name} (cost per Katta)', oldv, newv, ts),
                    )

    def get_material_measurement(self, material_name):
        if not str(material_name).strip():
            return None
        row = self.conn.execute(
            'SELECT material_name,sample_units,sample_weight_g,price_per_kg,category,updated_at FROM material_measurements WHERE material_name=? COLLATE NOCASE',
            (str(material_name).strip(),)
        ).fetchone()
        return dict(row) if row else None

    def save_material_measurement(self, material_name, sample_units, sample_weight_g, price_per_kg, category='Hand Made Bangle Material Cost'):
        name = str(material_name).strip()
        if not name:
            return
        self.conn.execute(
            '''INSERT INTO material_measurements(material_name,sample_units,sample_weight_g,price_per_kg,category,updated_at)
               VALUES(?,?,?,?,?,?)
               ON CONFLICT(material_name) DO UPDATE SET
                 sample_units=excluded.sample_units, sample_weight_g=excluded.sample_weight_g,
                 price_per_kg=excluded.price_per_kg, category=excluded.category, updated_at=excluded.updated_at''',
            (name,float(sample_units),float(sample_weight_g),float(price_per_kg),str(category),now_iso())
        )
        self.conn.commit()

    def list_material_measurements(self):
        rows = []
        mats = self.conn.execute(
            'SELECT material_name,sample_units,sample_weight_g,price_per_kg,category,updated_at FROM material_measurements ORDER BY material_name COLLATE NOCASE'
        ).fetchall()
        designs = self.list_designs()
        for row in mats:
            name = row['material_name']
            used_in = []
            for d in designs:
                model = json.loads(d['model_json'])
                for mat in model.get('materials', []):
                    if mat.get('material_name', '').strip().casefold() == name.strip().casefold():
                        used_in.append(d['name'])
                        break
            item = dict(row)
            item['used_designs'] = used_in
            item['design_count'] = len(used_in)
            rows.append(item)
        return rows

    def affected_by_material_price_change(self, material_name, new_price):
        rows = []
        target = str(material_name).strip().casefold()
        new_price = float(new_price)
        for d in self.list_designs():
            m = json.loads(d['model_json'])
            changed = False
            total_new = 0.0
            old_total = 0.0
            for mat in m.get('materials', []):
                if mat.get('material_name', '').strip().casefold() != target:
                    continue
                source = mat.get('material_price_source')
                if source != 'global_material':
                    # Legacy design compatibility: treat a missing linkage as
                    # global only when every master measurement matches. A
                    # deliberate design-specific price remains protected.
                    master = self.conn.execute(
                        'SELECT sample_units,sample_weight_g,price_per_kg FROM material_measurements WHERE material_name=? COLLATE NOCASE',
                        (mat.get('material_name', ''),)
                    ).fetchone()
                    if source is not None or master is None:
                        continue
                    if (
                        abs(float(mat.get('sample_units', 20)) - float(master['sample_units'])) > 1e-9 or
                        abs(float(mat.get('sample_weight_g', mat.get('weight_20_units_g', 0))) - float(master['sample_weight_g'])) > 1e-9 or
                        abs(float(mat.get('price_per_kg', mat.get('price', 0))) - float(master['price_per_kg'])) > 1e-9
                    ):
                        continue
                    mat['material_price_source'] = 'global_material'
                units = float(mat.get('units_per_bangle', 0))
                sample_units = float(mat.get('sample_units', mat.get('weight_20_units_g', 0) and 20 or 0))
                sample_weight = float(mat.get('sample_weight_g', mat.get('weight_20_units_g', 0)))
                old_price = float(mat.get('price_per_kg', mat.get('price', 0)))
                calc = calc_weighted_material_cost(units, sample_units, sample_weight, new_price)
                old_total += float(mat.get('derived_cost', 0))
                total_new += calc['derived_cost']
                rows.append((d, m, mat.get('material_name', material_name), old_price, new_price, float(mat.get('derived_cost', 0)), calc))
                changed = True
            if changed:
                pass
        return rows

    def apply_material_price_update(self, material_name, new_price):
        new_price = float(new_price)
        if new_price < 0:
            raise ValueError('Material price per kg cannot be negative.')
        affected = self.affected_by_material_price_change(material_name, new_price)
        ts = now_iso()
        with self.conn:
            seen_designs = set()
            old_master = self.conn.execute(
                'SELECT price_per_kg FROM material_measurements WHERE material_name=? COLLATE NOCASE',
                (str(material_name).strip(),)
            ).fetchone()
            if old_master is None:
                raise ValueError('Saved material was not found.')
            old_master_price = float(old_master['price_per_kg'])
            for d, m, display_name, old_price, _new_price, old_cost, calc in affected:
                for mat in m.get('materials', []):
                    if mat.get('material_name', '').strip().casefold() != str(material_name).strip().casefold():
                        continue
                    source = mat.get('material_price_source')
                    if source != 'global_material':
                        master = self.conn.execute(
                            'SELECT sample_units,sample_weight_g,price_per_kg FROM material_measurements WHERE material_name=? COLLATE NOCASE',
                            (mat.get('material_name', ''),)
                        ).fetchone()
                        if source is not None or master is None:
                            continue
                        if (
                            abs(float(mat.get('sample_units', 20)) - float(master['sample_units'])) > 1e-9 or
                            abs(float(mat.get('sample_weight_g', mat.get('weight_20_units_g', 0))) - float(master['sample_weight_g'])) > 1e-9 or
                            abs(float(mat.get('price_per_kg', mat.get('price', 0))) - float(master['price_per_kg'])) > 1e-9
                        ):
                            continue
                        mat['material_price_source'] = 'global_material'
                    mat['price_per_kg'] = new_price
                    mat['price'] = new_price
                    mat.update({
                        'weight_per_unit_g': calc['weight_per_unit_g'],
                        'weight_per_bangle_g': calc['weight_per_bangle_g'],
                        'kg_per_bangle': calc['kg_per_bangle'],
                        'cost_per_bangle': calc['cost_per_bangle'],
                        'derived_cost': calc['derived_cost'],
                    })
                m2 = recalc_model(m)
                old_d = self.get_design(d['id'])
                self._record_price_history(old_d, m2, m2.get('materials', []), ts)
                self.conn.execute(
                    'UPDATE designs SET model_json=?,updated_at=? WHERE id=?',
                    (json.dumps(m2, ensure_ascii=False), ts, d['id'])
                )
                # Keep the normalized material table synchronized too. This
                # prevents any detail/editor view from showing stale material
                # prices after a central material update.
                self.conn.execute('DELETE FROM design_materials WHERE design_id=?', (d['id'],))
                self._replace_materials(d['id'], m2.get('materials', []))
                seen_designs.add(d['id'])
            self.conn.execute(
                'UPDATE material_measurements SET price_per_kg=?,updated_at=? WHERE material_name=? COLLATE NOCASE',
                (new_price, ts, str(material_name).strip())
            )
            self.conn.execute(
                'INSERT INTO material_update_history(material_name,old_price_per_kg,new_price_per_kg,affected_count,applied_at) VALUES(?,?,?,?,?)',
                (str(material_name).strip(), old_master_price, new_price, len(seen_designs), ts)
            )
        return affected

    def material_update_history(self):
        return self.conn.execute('SELECT * FROM material_update_history ORDER BY applied_at DESC').fetchall()

    # ---------------- Inventory ----------------
    def record_coloring_purchase(self, lines, note=''):
        if not lines:
            raise ValueError('Add at least one size line.')
        ts = now_iso()
        with self.conn:
            cur = self.conn.execute(
                'INSERT INTO coloring_batches(note,purchased_at,sent_to_coloring_at,created_at,updated_at) VALUES(?,?,?,?,?)',
                (str(note or ''), ts, ts, ts, ts)
            )
            batch_id = cur.lastrowid
            seen=set()
            for size, toda in lines:
                size = str(size).strip()
                toda = float(toda)
                if not size:
                    raise ValueError('Bangle size cannot be empty.')
                if size.casefold() in seen:
                    raise ValueError('Do not enter the same bangle size twice in one purchase.')
                if toda <= 0:
                    raise ValueError('Toda quantity must be greater than zero.')
                seen.add(size.casefold())
                self.conn.execute(
                    'INSERT INTO coloring_batch_lines(batch_id,size,purchased_toda,purchased_bangles) VALUES(?,?,?,?)',
                    (batch_id, size, toda, toda * BANGLES_PER_TODA)
                )
        return batch_id

    def list_coloring_batches(self):
        rows = self.conn.execute(
            """SELECT b.id,b.purchased_at,b.sent_to_coloring_at,b.note,b.created_at,b.updated_at,
                      COUNT(l.id) AS line_count,
                      COALESCE(SUM(l.purchased_toda),0) AS purchased_toda,
                      COALESCE(SUM(l.purchased_bangles),0) AS purchased_bangles,
                      COALESCE(SUM(l.received_bangles),0) AS received_bangles,
                      COALESCE((SELECT SUM(a.allocated_toda)
                                FROM coloring_batch_allocations a
                                JOIN coloring_batch_lines al ON al.id=a.line_id
                                WHERE al.batch_id=b.id),0) AS allocated_toda,
                      COALESCE((SELECT COUNT(DISTINCT lower(a.color))
                                FROM coloring_batch_allocations a
                                JOIN coloring_batch_lines al ON al.id=a.line_id
                                WHERE al.batch_id=b.id),0) AS allocation_count
               FROM coloring_batches b
               LEFT JOIN coloring_batch_lines l ON l.batch_id=b.id
               GROUP BY b.id ORDER BY b.id DESC"""
        ).fetchall()
        out=[]
        for r in rows:
            d=dict(r)
            d['received_katta']=d['received_bangles']/BANGLES_PER_KATTA
            d['received_toda']=d['received_bangles']/BANGLES_PER_TODA
            allocated=float(d['allocated_toda'] or 0)
            purchased=float(d['purchased_toda'] or 0)
            if allocated <= 1e-9:
                d['allocation_status']='Not entered'
            elif abs(allocated - purchased) < 1e-9:
                d['allocation_status']='Complete'
            else:
                d['allocation_status']='Partial'
            if d['received_bangles'] >= d['purchased_bangles'] - 1e-9:
                d['status']='Received'
            elif d['received_bangles'] > 0:
                d['status']='Partial'
            else:
                d['status']='Pending'
            out.append(d)
        return out

    def coloring_batch_lines(self, batch_id):
        return [dict(r) for r in self.conn.execute(
            'SELECT * FROM coloring_batch_lines WHERE batch_id=? ORDER BY id', (int(batch_id),)
        ).fetchall()]

    def list_coloring_allocations(self, batch_id):
        return [dict(r) for r in self.conn.execute(
            """SELECT a.id,a.line_id,l.size,a.color,a.allocated_toda,a.created_at,a.updated_at
               FROM coloring_batch_allocations a
               JOIN coloring_batch_lines l ON l.id=a.line_id
               WHERE l.batch_id=? ORDER BY l.id,a.id""", (int(batch_id),)
        ).fetchall()]

    def save_coloring_allocations(self, batch_id, allocations):
        batch_id=int(batch_id)
        lines=self.coloring_batch_lines(batch_id)
        if not lines:
            raise ValueError('Colouring batch not found or has no size entries.')
        size_map={str(r['size']).strip().casefold(): r for r in lines}
        cleaned=[]; seen=set(); totals={}
        for size,color,toda in allocations:
            size=str(size or '').strip(); color=str(color or '').strip(); toda=float(toda)
            if not size:
                raise ValueError('Bangle size cannot be empty.')
            if not color:
                raise ValueError('Colour cannot be empty.')
            if toda <= 0:
                raise ValueError('Colour Toda quantity must be greater than zero.')
            key=(size.casefold(),color.casefold())
            if key in seen:
                raise ValueError(f'Do not enter the same colour twice for size {size}.')
            if size.casefold() not in size_map:
                raise ValueError(f'Size {size} is not present in this colouring batch.')
            seen.add(key); cleaned.append((size,color,toda)); totals[size.casefold()]=totals.get(size.casefold(),0.0)+toda
        if len(totals) != len(size_map):
            missing=[size_map[k]['size'] for k in size_map.keys() if k not in totals]
            raise ValueError('Enter colour allocation for every purchased size: ' + ', '.join(missing) + '.')
        for key,line in size_map.items():
            allocated=totals.get(key,0.0); purchased=float(line['purchased_toda'])
            if abs(allocated-purchased) > 1e-9:
                raise ValueError(f'Colour Toda total for size {line["size"]} must equal {purchased:.3f} Toda; you entered {allocated:.3f}.')
        ts=now_iso()
        with self.conn:
            self.conn.execute('''DELETE FROM coloring_batch_allocations
                                 WHERE line_id IN (SELECT id FROM coloring_batch_lines WHERE batch_id=?)''',(batch_id,))
            for size,color,toda in cleaned:
                line=size_map[size.casefold()]
                self.conn.execute(
                    '''INSERT INTO coloring_batch_allocations(line_id,color,allocated_toda,created_at,updated_at)
                       VALUES(?,?,?,?,?)''',
                    (line['id'],color,toda,ts,ts)
                )
            self.conn.execute('UPDATE coloring_batches SET updated_at=? WHERE id=?',(ts,batch_id))
        return self.list_coloring_allocations(batch_id)

    def list_pending_coloring_lines(self):
        return [dict(r) for r in self.conn.execute(
            '''SELECT l.id,l.batch_id,l.size,l.purchased_toda,l.purchased_bangles,
                      COALESCE(l.received_katta, l.received_bangles / ?) AS received_katta,
                      l.received_bangles,
                      (l.purchased_bangles-l.received_bangles) AS remaining_bangles,
                      (l.purchased_bangles-l.received_bangles) / ? AS remaining_katta,
                      b.purchased_at
               FROM coloring_batch_lines l JOIN coloring_batches b ON b.id=l.batch_id
               WHERE l.received_bangles < l.purchased_bangles - 1e-9 ORDER BY l.id DESC''',
            (BANGLES_PER_KATTA, BANGLES_PER_KATTA)
        ).fetchall()]

    def receive_colored_bangles(self, line_id, received_katta, note=''):
        katta=float(received_katta)
        if katta <= 0:
            raise ValueError('Received Katta must be greater than zero.')
        qty=katta * BANGLES_PER_KATTA
        ts=now_iso()
        with self.conn:
            line=self.conn.execute('SELECT * FROM coloring_batch_lines WHERE id=?',(line_id,)).fetchone()
            if not line:
                raise ValueError('Colouring record not found.')
            remaining_katta=float(line['purchased_bangles']) / BANGLES_PER_KATTA - float(line['received_bangles']) / BANGLES_PER_KATTA
            if katta > remaining_katta + 1e-9:
                raise ValueError(f'Received Katta cannot exceed remaining {remaining_katta:.3f} Katta.')
            self.conn.execute(
                'UPDATE coloring_batch_lines SET received_bangles=received_bangles+?, received_katta=received_katta+? WHERE id=?',
                (qty,katta,line_id)
            )
            self.conn.execute(
                """INSERT INTO inventory_transactions(category,item_name,size,unit,quantity,direction,reference_type,reference_id,note,created_at)
                   VALUES('colored_bangle','Colored Bangles',?,'bangle',?,1,'coloring_receipt',?,?,?)""",
                (line['size'],qty,line_id,str(note or ''),ts)
            )
            self.conn.execute('UPDATE coloring_batches SET updated_at=? WHERE id=?',(ts,line['batch_id']))

    def colored_bangle_stock(self):
        rows=self.conn.execute(
            '''SELECT size,COALESCE(SUM(CASE WHEN direction=1 THEN quantity ELSE -quantity END),0) AS bangles
               FROM inventory_transactions WHERE category='colored_bangle' GROUP BY size
               HAVING ABS(COALESCE(SUM(CASE WHEN direction=1 THEN quantity ELSE -quantity END),0)) > 1e-9
               ORDER BY size COLLATE NOCASE'''
        ).fetchall()
        out=[]
        for r in rows:
            b=float(r['bangles'])
            out.append({'size':r['size'],'bangles':b,'toda':b/BANGLES_PER_TODA,'katta':b/BANGLES_PER_KATTA})
        return out

    def issue_colored_to_designer(self, size, quantity_katta, design_name, designer='', note=''):
        katta=float(quantity_katta); size=str(size).strip()
        if katta <= 0: raise ValueError('Quantity in Katta must be greater than zero.')
        if not size: raise ValueError('Bangle size cannot be empty.')
        bq=katta*BANGLES_PER_KATTA
        row=self.conn.execute(
            "SELECT COALESCE(SUM(CASE WHEN direction=1 THEN quantity ELSE -quantity END),0) AS q FROM inventory_transactions WHERE category='colored_bangle' AND size=?", (size,)
        ).fetchone()
        stock=float(row['q'] or 0)
        if bq > stock + 1e-9:
            raise ValueError(f'Not enough coloured bangles of size {size}. Available: {stock:.2f} bangles ({stock/BANGLES_PER_KATTA:.3f} Katta).')
        label=str(design_name).strip() or 'Designer issue'
        if designer.strip(): label += f' / {designer.strip()}'
        ts=now_iso()
        with self.conn:
            self.conn.execute(
                """INSERT INTO inventory_transactions(category,item_name,size,unit,quantity,direction,reference_type,reference_id,note,created_at)
                   VALUES('colored_bangle',? ,?,'bangle',?,-1,'designer_issue',NULL,?,?)""",
                (label,size,bq,str(note or ''),ts)
            )

    def inventory_stock(self, category, item_name=None):
        params=[category]
        q='SELECT item_name,size,unit,COALESCE(SUM(CASE WHEN direction=1 THEN quantity ELSE -quantity END),0) AS quantity FROM inventory_transactions WHERE category=?'
        if item_name is not None:
            q+=' AND item_name=?'; params.append(item_name)
        q+=' GROUP BY item_name,size,unit HAVING ABS(quantity)>1e-9 ORDER BY item_name COLLATE NOCASE,size COLLATE NOCASE'
        return [dict(r) for r in self.conn.execute(q,params).fetchall()]

    def get_rhinestone_item(self, material_name):
        name=str(material_name).strip()
        if not name:
            return None
        row=self.conn.execute('SELECT * FROM inventory_rhinestone_items WHERE material_name=? COLLATE NOCASE',(name,)).fetchone()
        return dict(row) if row else None

    def save_rhinestone_item(self, material_name, rhinestone_type, color, gurus_per_packet):
        name=str(material_name).strip()
        rtype=str(rhinestone_type).strip()
        clr=str(color or '').strip()
        gurus=float(gurus_per_packet)
        if not name:
            raise ValueError('Rhinestone material name cannot be empty.')
        if rtype not in ('LCT','Shadow','White','Colored'):
            raise ValueError('Select a rhinestone type: LCT, Shadow, White, or Colored.')
        if rtype == 'Colored' and not clr:
            raise ValueError('Enter the colour for a Colored rhinestone.')
        if rtype != 'Colored':
            clr=''
        if gurus <= 0:
            raise ValueError('Gurus in one packet must be greater than zero.')
        ts=now_iso()
        with self.conn:
            self.conn.execute(
                '''INSERT INTO inventory_rhinestone_items(material_name,rhinestone_type,color,gurus_per_packet,created_at,updated_at)
                   VALUES(?,?,?,?,?,?)
                   ON CONFLICT(material_name) DO UPDATE SET
                     rhinestone_type=excluded.rhinestone_type, color=excluded.color,
                     gurus_per_packet=excluded.gurus_per_packet, updated_at=excluded.updated_at''',
                (name,rtype,clr,gurus,ts,ts)
            )
        return self.get_rhinestone_item(name)

    def add_rhinestone_stock(self, material_name, rhinestone_type, color, gurus_per_packet, packets=0, loose_gurus=0, note=''):
        name=str(material_name).strip(); packets=float(packets); loose=float(loose_gurus); gurus_packet=float(gurus_per_packet)
        if packets < 0 or loose < 0:
            raise ValueError('Packet and Guru quantities cannot be negative.')
        qty=packets*gurus_packet+loose
        if qty<=0: raise ValueError('Enter a positive stock quantity.')
        self.save_rhinestone_item(name,rhinestone_type,color,gurus_packet)
        ts=now_iso()
        with self.conn:
            self.conn.execute(
                "INSERT INTO inventory_transactions(category,item_name,unit,quantity,direction,reference_type,note,created_at) VALUES('rhinestone',?,'guru',?,1,'manual',?,?)",
                (name,qty,str(note or ''),ts)
            )

    def rhinestone_stock_summary(self):
        rows=self.conn.execute(
            '''SELECT t.item_name, COALESCE(SUM(CASE WHEN t.direction=1 THEN t.quantity ELSE -t.quantity END),0) AS gurus,
                      r.rhinestone_type, r.color, r.gurus_per_packet
               FROM inventory_transactions t
               LEFT JOIN inventory_rhinestone_items r ON r.material_name=t.item_name COLLATE NOCASE
               WHERE t.category='rhinestone'
               GROUP BY t.item_name
               HAVING ABS(gurus)>1e-9
               ORDER BY t.item_name COLLATE NOCASE'''
        ).fetchall()
        out=[]
        for r in rows:
            d=dict(r); g=float(d['gurus']); gp=float(d.get('gurus_per_packet') or 0)
            d['full_packets']=int(g//gp) if gp>0 else 0
            d['loose_gurus']=g - d['full_packets']*gp if gp>0 else g
            d['total_rhinestones']=g*144
            out.append(d)
        return out

    def _stock_qty(self, category, item_name, size=None):
        params=[category,item_name]
        q='SELECT COALESCE(SUM(CASE WHEN direction=1 THEN quantity ELSE -quantity END),0) AS q FROM inventory_transactions WHERE category=? AND item_name=?'
        if size is not None:
            q+=' AND size=?'; params.append(size)
        return float(self.conn.execute(q,params).fetchone()['q'] or 0)

    def add_sheet_stock(self, material_name, sheet_count, lines_per_sheet, direction=1, note=''):
        name=str(material_name).strip(); sheets=float(sheet_count); lines=float(lines_per_sheet)
        if not name: raise ValueError('Sheet material name cannot be empty.')
        if sheets<=0 or lines<=0: raise ValueError('Sheet count and lines per sheet must be greater than zero.')
        qty=sheets*lines
        if direction==-1 and qty>self._stock_qty('sheet',name)+1e-9:
            raise ValueError(f'Not enough {name} stock. Available: {self._stock_qty("sheet",name):.2f} lines.')
        if direction not in (-1,1): raise ValueError('Invalid stock direction.')
        ts=now_iso()
        with self.conn:
            if direction==1:
                self.conn.execute('INSERT INTO inventory_sheet_batches(material_name,sheet_count,lines_per_sheet,total_lines,purchased_at,note,created_at) VALUES(?,?,?,?,?,?,?)',(name,sheets,lines,qty,ts,str(note or ''),ts))
            self.conn.execute("INSERT INTO inventory_transactions(category,item_name,unit,quantity,direction,reference_type,note,created_at) VALUES('sheet',?,'line',?,?,'manual',?,?)",(name,qty,direction,str(note or ''),ts))

    def add_packing_stock(self, item_name, quantity, direction=1, note=''):
        name=str(item_name).strip(); qty=float(quantity)
        if name not in ('12-Churi Dibbi','Lunchbox'): raise ValueError('Packing item must be 12-Churi Dibbi or Lunchbox.')
        if qty<=0: raise ValueError('Packing quantity must be greater than zero.')
        if direction not in (-1,1): raise ValueError('Invalid stock direction.')
        if direction==-1 and qty>self._stock_qty('packing',name)+1e-9: raise ValueError(f'Not enough {name} stock. Available: {self._stock_qty("packing",name):.2f} pieces.')
        ts=now_iso()
        with self.conn:
            self.conn.execute("INSERT INTO inventory_transactions(category,item_name,unit,quantity,direction,reference_type,note,created_at) VALUES('packing',?,'piece',?,?,'manual',?,?)",(name,qty,direction,str(note or ''),ts))

    def inventory_ledger(self, category=None):
        if category:
            rows=self.conn.execute('SELECT * FROM inventory_transactions WHERE category=? ORDER BY id DESC',(category,)).fetchall()
        else:
            rows=self.conn.execute('SELECT * FROM inventory_transactions ORDER BY id DESC').fetchall()
        return [dict(r) for r in rows]

    def sheet_stock_summary(self):
        out=[]
        for s in self.inventory_stock('sheet'):
            row=self.conn.execute('SELECT COALESCE(SUM(sheet_count),0) AS sheets FROM inventory_sheet_batches WHERE material_name=?',(s['item_name'],)).fetchone()
            out.append({**s,'sheet_purchases':float(row['sheets'] or 0)})
        return out

    def delete_design(self, design_id):
        with self.conn:
            self.conn.execute('DELETE FROM designs WHERE id=?', (design_id,))

    def history(self):
        return self.conn.execute('SELECT * FROM price_history ORDER BY changed_at DESC').fetchall()

    def affected_by_global_change(self, key, new_value):
        rows = []
        valid = {'chaupela_toda', 'panali_toda', 'making_cost', 'colouring', 'other_expenses', 'dibbi_packing', 'lunchbox_packing', 'dhekedari_cost', 'karigari_per_piece'}
        if key not in valid:
            return rows
        for d in self.list_designs():
            m = json.loads(d['model_json'])
            source = m.get('global_sources', {})
            if key in ('chaupela_toda', 'panali_toda'):
                if d['bangle_type'] != ('Chaupela' if key == 'chaupela_toda' else 'Panali'):
                    continue
                if source.get('katta_price') != 'global_derived':
                    continue
                old = float(m.get('katta_price', 0))
                new = tutta_to_katta(new_value)
                rows.append((d, m, 'katta_price', old, new))
            else:
                field = {
                    'making_cost': 'making_cost',
                    'colouring': 'colouring_cost',
                    'other_expenses': 'other_expenses',
                    'dibbi_packing': 'dibbi_packing',
                    'lunchbox_packing': 'lunchbox_packing',
                    'dhekedari_cost': 'dhekedari_cost',
                    'karigari_per_piece': 'karigari_per_piece',
                }[key]
                # Hand Made global making charges have special rules.
                if key == 'making_cost' and d['design_type'] == 'Hand Made Design':
                    continue
                if key in ('dhekedari_cost', 'karigari_per_piece') and d['design_type'] != 'Hand Made Design':
                    continue
                if source.get(key) != 'global':
                    continue
                old = float(m.get(field, 0))
                if key == 'karigari_per_piece':
                    total_units_per_bangle = sum(float(x.get('units_per_bangle', 0)) for x in m.get('materials', []))
                    old = float(m.get('karigari_cost', old))
                    new_cost = total_units_per_bangle * float(new_value) * BANGLES_PER_KATTA
                    rows.append((d, m, field, old, new_cost))
                else:
                    rows.append((d, m, field, old, float(new_value)))
        return rows

    def apply_global_update(self, key, new_value):
        new_value = float(new_value)
        affected = self.affected_by_global_change(key, new_value)
        with self.conn:
            for d, m, field, old, new in affected:
                if key == 'karigari_per_piece':
                    m['karigari_per_piece'] = new_value
                    total_units_per_bangle = sum(float(x.get('units_per_bangle', 0)) for x in m.get('materials', []))
                    m['karigari_cost'] = total_units_per_bangle * new_value * BANGLES_PER_KATTA
                else:
                    m[field] = new
                    if key in ('chaupela_toda', 'panali_toda') and field == 'katta_price':
                        m['source_toda_price'] = new_value
                self.save_design(m, d['id'])
            row = self.conn.execute('SELECT value FROM global_prices WHERE key=?', (key,)).fetchone()
            if row is None:
                raise ValueError(f'Unknown global price: {key}')
            old_global = float(row[0])
            ts = now_iso()
            self.conn.execute(
                'UPDATE global_prices SET value=?,updated_at=? WHERE key=?', (new_value, ts, key)
            )
            self.conn.execute(
                'INSERT INTO global_update_history(global_key,old_value,new_value,affected_count,applied_at) VALUES(?,?,?,?,?)',
                (key, old_global, new_value, len(affected), ts),
            )
        return affected
