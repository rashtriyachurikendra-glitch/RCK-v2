import json, tempfile
from pathlib import Path
from glass_bangle.db import Database, BANGLES_PER_KATTA, recalc_model

def make_model(price, source=None, name='D1'):
    mat={'material_name':'Figure','units_per_bangle':2,'sample_units':50,'sample_weight_g':10,'price_per_kg':price,'price':price,'derived_cost':0,'cost_per_bangle':0}
    calc = __import__('glass_bangle.db', fromlist=['calc_weighted_material_cost']).calc_weighted_material_cost(2,50,10,price)
    mat.update(calc)
    if source is not None: mat['material_price_source']=source
    return recalc_model({'design_type':'Hand Made Design','bangle_type':'Chaupela','name':name,'katta_price':100,'materials':[mat],'dhekedari_cost':0,'karigari_per_piece':0,'colouring_cost':0,'other_expenses':0})

def test_new_design_update():
    with tempfile.TemporaryDirectory() as td:
        db=Database(Path(td)/'x.sqlite3')
        db.save_material_measurement('Figure',50,10,100)
        db.save_design(make_model(100,'global_material'))
        rows=db.affected_by_material_price_change('Figure',120)
        assert len(rows)==1, rows
        db.apply_material_price_update('Figure',120)
        d=db.get_design(1)['model']
        assert abs(d['materials'][0]['price_per_kg']-120)<1e-9
        assert d['manufacturing_cost']>100

def test_legacy_matching_link_gets_updated_but_override_does_not():
    with tempfile.TemporaryDirectory() as td:
        db=Database(Path(td)/'x.sqlite3')
        db.save_material_measurement('Figure',50,10,100)
        db.save_design(make_model(100,None,name='D1'))
        db.save_design(make_model(90,'design_specific',name='D2'))
        rows=db.affected_by_material_price_change('Figure',120)
        assert len(rows)==1, rows
        db.apply_material_price_update('Figure',120)
        d1=db.get_design(1)['model']; d2=db.get_design(2)['model']
        assert d1['materials'][0]['price_per_kg']==120
        assert d2['materials'][0]['price_per_kg']==90

def main():
    test_new_design_update(); test_legacy_matching_link_gets_updated_but_override_does_not(); print('material update tests: PASS')
if __name__=='__main__': main()
