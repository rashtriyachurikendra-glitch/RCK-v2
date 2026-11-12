import json, tempfile
from pathlib import Path
from glass_bangle.db import Database, recalc_model, BANGLES_PER_KATTA

def test_sheet_material_update_and_history():
    with tempfile.TemporaryDirectory() as td:
        db=Database(Path(td)/'x.sqlite3')
        m=recalc_model({'name':'Sheet A','design_type':'Rhinestone Sheet Design','bangle_type':'Chaupela','katta_price':100,'sheet_material_cost_per_bangle':2,'sheet_price_per_bangle':2,'making_cost':0,'colouring_cost':0,'other_expenses':0,'dibbi_packing':3,'lunchbox_packing':22})
        db.save_design(m)
        d=db.get_design(1)
        old=d['model']['manufacturing_cost']
        m=d['model']; m['sheet_material_cost_per_bangle']=3; m['sheet_price_per_bangle']=3
        db.save_design(m,1)
        d2=db.get_design(1)
        assert d2['model']['sheet_material_total']==3*BANGLES_PER_KATTA
        assert d2['model']['manufacturing_cost']>old
        rows=db.conn.execute("SELECT field_name,previous_value,new_value FROM price_history WHERE design_id=1 AND field_name='Material cost per bangle'").fetchall()
        assert rows and abs(rows[-1]['previous_value']-2)<1e-9 and abs(rows[-1]['new_value']-3)<1e-9

def test_detail_breakdown_source_is_model_materials():
    # regression covered by code review: details must not render stale SQL child rows
    src=Path(__file__).parents[1]/'glass_bangle/app.py'
    text=src.read_text()
    assert 'for mat in m.get(\'materials\', []):' in text



def test_detail_uses_current_model_materials():
    with tempfile.TemporaryDirectory() as td:
        db=Database(Path(td)/'x.sqlite3')
        db.save_material_measurement('Figure',50,10,100)
        db.save_design(__import__('glass_bangle.db', fromlist=['recalc_model']).recalc_model({
            'name':'Hand A','design_type':'Hand Made Design','bangle_type':'Chaupela',
            'katta_price':100,'materials':[{'material_name':'Figure','material_price_source':'global_material',
            'units_per_bangle':2,'sample_units':50,'sample_weight_g':10,'price_per_kg':100}],
            'dhekedari_cost':0,'karigari_per_piece':0,'colouring_cost':0,'other_expenses':0}))
        db.apply_material_price_update('Figure',120)
        d=db.get_design(1)
        assert d['model']['materials'][0]['price_per_kg']==120
        assert d['materials'][0]['price_per_kg']==120
        assert d['model']['materials'][0]['derived_cost']==d['materials'][0]['derived_cost']

if __name__=='__main__':
    test_sheet_material_update_and_history(); test_detail_breakdown_source_is_model_materials(); test_detail_uses_current_model_materials(); print('v2.1 tests: PASS')
