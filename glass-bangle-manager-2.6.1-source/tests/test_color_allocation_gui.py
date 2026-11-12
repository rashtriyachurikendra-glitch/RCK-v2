import os, tempfile
from pathlib import Path
os.environ['HOME'] = tempfile.mkdtemp(prefix='gbm-home-')
from glass_bangle.app import App, ColoringPurchaseWindow, ColorAllocationWindow

app = App()
app.withdraw()
# direct DB setup for a saved batch
bid = app.db.record_coloring_purchase([('2-8',3),('2-6',4),('2-4',2),('2-2',1)])
win = ColorAllocationWindow(app, bid)
# Verify row fields exist and are writable.
assert len(win.rows) == 1
frame, color_var, cells = win.rows[0]
assert len(cells) == 4
color_var.set('Red')
for v, val in zip(cells, ['1','2','1','1']):
    v.set(val)
assert color_var.get() == 'Red'
assert [v.get() for v in cells] == ['1','2','1','1']
assert '2-8: 1.000/3.000' in win.summary.cget('text')
# Add another colour row and write into it too.
win.add_row()
assert len(win.rows) == 2
_, color2, cells2 = win.rows[1]
color2.set('Blue')
cells2[0].set('2')
cells2[1].set('2')
assert color2.get() == 'Blue'
assert cells2[0].get() == '2'
win.destroy(); app.on_close()
print('GUI colour allocation input test: PASS')
