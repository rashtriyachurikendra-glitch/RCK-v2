import json
import sqlite3
import traceback
from pathlib import Path
import tkinter as tk
from tkinter import ttk, messagebox, filedialog

from .db import (
    APP_VERSION, BANGLES_PER_GANDA, BANGLES_PER_KATTA, BANGLES_PER_TODA, CHURI_BOXES_PER_KATTA, LUNCHBOX_PACKETS,
    Database, calc_material_cost, calc_weighted_material_cost, recalc_model, tutta_to_katta,
)

APP_NAME = 'Glass Bangle Manager'
ROSE = '#b94b6b'
BG = '#f7f7fa'
CARD = '#ffffff'
TEXT = '#1f2430'
MUTED = '#687080'


def money(v):
    return f'₹{float(v):,.2f}'


class App(tk.Tk):
    def __init__(self):
        super().__init__()
        self.title(APP_NAME)
        self.geometry('1240x780')
        self.minsize(1050, 680)
        self.configure(bg=BG)
        self.db = Database()
        self.protocol('WM_DELETE_WINDOW', self.on_close)
        self._build_style()
        self._build_ui()
        self.refresh_all()

    def _build_style(self):
        s = ttk.Style(self)
        s.theme_use('clam')
        s.configure('.', font=('TkDefaultFont', 10), foreground=TEXT)
        s.configure('TNotebook', background=BG, borderwidth=0)
        s.configure('TNotebook.Tab', padding=(15, 9), font=('TkDefaultFont', 10, 'bold'))
        s.configure('Title.TLabel', font=('TkDefaultFont', 18, 'bold'), background=BG, foreground=TEXT)
        s.configure('Sub.TLabel', font=('TkDefaultFont', 10), background=BG, foreground=MUTED)
        s.configure('Card.TFrame', background=CARD)
        s.configure('Card.TLabel', background=CARD, foreground=TEXT)
        s.configure('Result.TLabel', font=('TkDefaultFont', 15, 'bold'), background=CARD, foreground=ROSE)
        s.configure('TButton', padding=(11, 7))
        s.configure('Accent.TButton', background=ROSE, foreground='white', padding=(14, 9), font=('TkDefaultFont', 10, 'bold'))
        s.map('Accent.TButton', background=[('active', '#a73f5b')])
        s.configure('Treeview', rowheight=30)
        s.configure('Treeview.Heading', font=('TkDefaultFont', 10, 'bold'))

    def _build_ui(self):
        top = ttk.Frame(self, style='Card.TFrame', padding=(18, 14))
        top.pack(fill='x')
        ttk.Label(top, text=APP_NAME, font=('TkDefaultFont', 20, 'bold'), style='Card.TLabel').pack(side='left')
        ttk.Button(top, text='About', command=self.show_about).pack(side='right', padx=(8, 0))
        ttk.Label(top, text=f'v{APP_VERSION}', style='Card.TLabel').pack(side='right')

        nb = ttk.Notebook(self)
        nb.pack(fill='both', expand=True, padx=14, pady=14)
        self.tabs = {}
        for name, builder in [
            ('New Design', self.build_new),
            ('Saved Designs', self.build_saved),
            ('Global Prices', self.build_globals),
            ('Price History', self.build_history),
            ('Materials', self.build_materials),
            ('Inventory', self.build_inventory),
            ('Backup / Restore', self.build_backup),
        ]:
            frame = ttk.Frame(nb, padding=10)
            nb.add(frame, text=name)
            self.tabs[name] = frame
            builder(frame)

    def _note(self, parent, text):
        ttk.Label(parent, text=text, style='Sub.TLabel', wraplength=560, justify='left').pack(anchor='w', pady=(5, 10))

    def build_new(self, p):
        self.new_type = tk.StringVar(value='Rhinestone Sheet Design')
        self.new_bangle = tk.StringVar(value='Chaupela')
        self.sheet_material_var = tk.StringVar(value='')
        self.material_count_var = tk.StringVar(value='0')
        self.handmade_rows = []
        self.new_result = None
        self.new_model = None

        outer = ttk.Frame(p)
        outer.pack(fill='both', expand=True)
        left = ttk.Frame(outer, style='Card.TFrame', padding=16)
        left.pack(side='left', fill='both', expand=True, padx=(0, 8))
        right = ttk.Frame(outer, style='Card.TFrame', padding=16)
        right.pack(side='right', fill='both', expand=True, padx=(8, 0))

        ttk.Label(left, text='New design', font=('TkDefaultFont', 16, 'bold'), style='Card.TLabel').pack(anchor='w')
        self._note(left, 'Only enter the price that changes for this design. Common prices come automatically from Global Prices.')

        self._combo_row(left, 'Design type', self.new_type, ['Rhinestone Sheet Design', 'Hand Made Design'], self.on_new_type_change)
        self._combo_row(left, 'Bangle type', self.new_bangle, ['Chaupela', 'Panali'], self.on_new_bangle_change)

        self.global_summary = ttk.Frame(left, style='Card.TFrame')
        self.global_summary.pack(fill='x', pady=(12, 8))
        self.refresh_new_global_summary()

        self.sheet_panel = ttk.Frame(left, style='Card.TFrame')
        ttk.Label(self.sheet_panel, text='Design-specific input', font=('TkDefaultFont', 12, 'bold'), style='Card.TLabel').pack(anchor='w')
        self._entry_row(self.sheet_panel, 'Material cost per bangle (₹)', self.sheet_material_var)
        ttk.Label(self.sheet_panel, text=f'1 Katta = {BANGLES_PER_KATTA} bangles ({41} ganda × {BANGLES_PER_GANDA})', style='Card.TLabel').pack(anchor='w', pady=(5, 0))

        self.hand_panel = ttk.Frame(left, style='Card.TFrame')
        ttk.Label(self.hand_panel, text='How many different materials?', font=('TkDefaultFont', 12, 'bold'), style='Card.TLabel').pack(anchor='w')
        count_row = ttk.Frame(self.hand_panel, style='Card.TFrame'); count_row.pack(fill='x', pady=(8, 5))
        ttk.Entry(count_row, textvariable=self.material_count_var, width=10).pack(side='left')
        ttk.Button(count_row, text='Create material fields', command=self.create_material_fields).pack(side='left', padx=8)
        ttk.Label(self.hand_panel, text='For each material, enter: material name, pieces used on ONE bangle, how many sample pieces you weighed, the sample weight in grams, and price per kg. The software calculates the material cost automatically.', wraplength=540, style='Card.TLabel').pack(anchor='w', pady=(4, 10))
        self.hand_material_hint = ttk.Label(self.hand_panel, text='', style='Card.TLabel')
        self.hand_material_hint.pack(anchor='w', pady=(0, 8))
        header = ttk.Frame(self.hand_panel, style='Card.TFrame'); header.pack(fill='x', pady=(0, 2))
        ttk.Label(header, text='Material', width=12, style='Card.TLabel').pack(side='left')
        ttk.Label(header, text='Name', width=20, style='Card.TLabel').pack(side='left')
        ttk.Label(header, text='Pieces / bangle', width=12, style='Card.TLabel').pack(side='left')
        ttk.Label(header, text='Sample pieces', width=13, style='Card.TLabel').pack(side='left')
        ttk.Label(header, text='Sample weight (g)', width=15, style='Card.TLabel').pack(side='left')
        ttk.Label(header, text='Price / kg (₹)', width=14, style='Card.TLabel').pack(side='left')
        ttk.Label(header, text='Calculated', width=18, style='Card.TLabel').pack(side='left')
        self.material_editor = ttk.Frame(self.hand_panel, style='Card.TFrame')
        self.material_editor.pack(fill='x')

        self.sheet_panel.pack(fill='x', pady=(8, 8))

        self.calc_controls = ttk.Frame(left, style='Card.TFrame')
        self.calc_controls.pack(fill='x', pady=(12, 0))
        ttk.Button(self.calc_controls, text='Calculate & Save Design', style='Accent.TButton', command=self.calculate_and_save).pack(side='right')

        ttk.Label(right, text='Result', font=('TkDefaultFont', 16, 'bold'), style='Card.TLabel').pack(anchor='w')
        self.new_result = ttk.Frame(right, style='Card.TFrame')
        self.new_result.pack(fill='both', expand=True, pady=(10, 0))
        self.render_result(self.new_result, None)
        self.on_new_type_change()

    def _combo_row(self, parent, label, var, values, callback=None):
        row = ttk.Frame(parent, style='Card.TFrame'); row.pack(fill='x', pady=5)
        ttk.Label(row, text=label, width=28, style='Card.TLabel').pack(side='left')
        box = ttk.Combobox(row, textvariable=var, values=values, state='readonly', width=34)
        box.pack(side='right', fill='x', expand=True)
        if callback:
            box.bind('<<ComboboxSelected>>', lambda _e: callback())

    def _entry_row(self, parent, label, var, readonly=False):
        row = ttk.Frame(parent, style='Card.TFrame'); row.pack(fill='x', pady=5)
        ttk.Label(row, text=label, width=34, style='Card.TLabel').pack(side='left')
        e = ttk.Entry(row, textvariable=var, width=24)
        if readonly:
            e.configure(state='readonly')
        e.pack(side='right', fill='x', expand=True)
        return e

    def on_new_type_change(self):
        if self.new_type.get() == 'Rhinestone Sheet Design':
            self.hand_panel.pack_forget()
            self.sheet_panel.pack(fill='x', pady=(8, 8))
            self.material_count_var.set('0')
        else:
            self.sheet_panel.pack_forget()
            self.hand_panel.pack(fill='x', pady=(8, 8))
            if not self.handmade_rows:
                self.material_count_var.set('0')
        self.refresh_new_global_summary()
        if hasattr(self, 'hand_material_hint'):
            self.hand_material_hint.configure(text=f"Material fields: Name | Pieces/bangle | Sample pieces weighed | Sample weight (g) | Price/kg. Saved measurements can be reused for the same material. Karigari is global at {money(self.db.globals()['karigari_per_piece']['value'])} per piece.")
        self.render_result(self.new_result, None)

    def on_new_bangle_change(self):
        self.refresh_new_global_summary()

    def refresh_new_global_summary(self):
        for w in self.global_summary.winfo_children():
            w.destroy()
        g = self.db.globals()
        key = 'chaupela_toda' if self.new_bangle.get() == 'Chaupela' else 'panali_toda'
        toda = float(g[key]['value'])
        katta = tutta_to_katta(toda)
        ttk.Label(self.global_summary, text='Common prices used automatically', font=('TkDefaultFont', 11, 'bold'), style='Card.TLabel').pack(anchor='w')
        ttk.Label(self.global_summary, text=f"Toda source: {money(toda)} / Toda    →    Katta used: {money(katta)} / Katta", style='Card.TLabel').pack(anchor='w', pady=(4, 0))
        if self.new_type.get() == 'Rhinestone Sheet Design':
            ttk.Label(self.global_summary, text=f"Making {money(g['making_cost']['value'])}/Katta   •   Colouring {money(g['colouring']['value'])}/Katta   •   Other {money(g['other_expenses']['value'])}/Katta", style='Card.TLabel').pack(anchor='w', pady=(3, 0))
        else:
            ttk.Label(self.global_summary, text=f"Thekedari {money(g['dhekedari_cost']['value'])}/Katta   •   Karigari {money(g['karigari_per_piece']['value'])}/piece", style='Card.TLabel').pack(anchor='w', pady=(3, 0))
            ttk.Label(self.global_summary, text='Karigari is charged for each figure, metal ball, or other item pasted on a bangle.', style='Card.TLabel').pack(anchor='w', pady=(2, 0))
        ttk.Label(self.global_summary, text=f"Colouring {money(g['colouring']['value'])}/Katta   •   Other {money(g['other_expenses']['value'])}/Katta", style='Card.TLabel').pack(anchor='w', pady=(3, 0))
        ttk.Label(self.global_summary, text=f"12-Churi packing {money(g['dibbi_packing']['value'])}/box   •   Lunchbox {money(g['lunchbox_packing']['value'])}/lunchbox", style='Card.TLabel').pack(anchor='w', pady=(3, 0))
        if toda <= 0:
            ttk.Label(self.global_summary, text='Set the Toda price for this bangle type in Global Prices before saving a design.', foreground=ROSE, style='Card.TLabel').pack(anchor='w', pady=(4, 0))

    def create_material_fields(self):
        try:
            count = int(self.material_count_var.get())
            if count < 0 or count > 30: raise ValueError
        except Exception:
            messagebox.showerror('Invalid number', 'Enter a whole number from 0 to 30.', parent=self); return
        for row in self.handmade_rows:
            row['frame'].destroy()
        self.handmade_rows = []
        for idx in range(count):
            self.add_hand_material_row(idx + 1)

    def add_hand_material_row(self, number, data=None):
        data = data or {}
        frame = ttk.Frame(self.material_editor, style='Card.TFrame'); frame.pack(fill='x', pady=4)
        name = tk.StringVar(value=str(data.get('material_name', '')))
        units = tk.StringVar(value=str(data.get('units_per_bangle', '')))
        sample_units = tk.StringVar(value=str(data.get('sample_units', 20 if data.get('weight_20_units_g') else '')))
        sample_weight = tk.StringVar(value=str(data.get('sample_weight_g', data.get('weight_20_units_g', ''))))
        pricekg = tk.StringVar(value=str(data.get('price_per_kg', data.get('price', ''))))
        cost_label = tk.StringVar(value='Cost/Katta: —')
        ttk.Label(frame, text=f'Material {number}', width=12, style='Card.TLabel').pack(side='left')
        ttk.Entry(frame, textvariable=name, width=20).pack(side='left', padx=(0,4))
        ttk.Entry(frame, textvariable=units, width=10).pack(side='left', padx=4)
        ttk.Entry(frame, textvariable=sample_units, width=10).pack(side='left', padx=4)
        ttk.Entry(frame, textvariable=sample_weight, width=12).pack(side='left', padx=4)
        ttk.Entry(frame, textvariable=pricekg, width=12).pack(side='left', padx=4)
        ttk.Label(frame, textvariable=cost_label, width=18, style='Card.TLabel').pack(side='left', padx=4)
        ttk.Button(frame, text='Remove', command=lambda f=frame: self.remove_hand_material(f)).pack(side='left', padx=4)
        ttk.Button(frame, text='Load saved', command=lambda: self.load_saved_measurement(name, sample_units, sample_weight, pricekg)).pack(side='left', padx=4)
        fields={'frame':frame,'name':name,'units':units,'sample_units':sample_units,'sample_weight':sample_weight,'pricekg':pricekg,'cost_label':cost_label}
        self.handmade_rows.append(fields)
        def update(*_):
            try:
                c=calc_weighted_material_cost(float(units.get() or 0), float(sample_units.get() or 0), float(sample_weight.get() or 0), float(pricekg.get() or 0))
                cost_label.set(f'Cost/Katta: {money(c["derived_cost"])}')
            except Exception:
                cost_label.set('Cost/Katta: —')
            self.refresh_new_result()
        def maybe_autoload(*_):
            if name.get().strip() and not sample_units.get().strip() and not sample_weight.get().strip() and not pricekg.get().strip():
                saved = self.db.get_material_measurement(name.get().strip())
                if saved:
                    sample_units.set(str(saved['sample_units']))
                    sample_weight.set(str(saved['sample_weight_g']))
                    pricekg.set(str(saved['price_per_kg']))
        for v in (name, units, sample_units, sample_weight, pricekg): v.trace_add('write', update)
        name.trace_add('write', maybe_autoload)
        update()

    def load_saved_measurement(self, name_var, sample_units_var, sample_weight_var, pricekg_var):
        saved = self.db.get_material_measurement(name_var.get().strip())
        if not saved:
            messagebox.showinfo('No saved measurement', 'No saved measurement was found for this material name.', parent=self)
            return
        sample_units_var.set(str(saved['sample_units']))
        sample_weight_var.set(str(saved['sample_weight_g']))
        pricekg_var.set(str(saved['price_per_kg']))

    def remove_hand_material(self, frame):
        self.handmade_rows = [r for r in self.handmade_rows if r['frame'] is not frame]
        frame.destroy()
        self.material_count_var.set(str(len(self.handmade_rows)))
        self.refresh_new_result()

    def common_model(self):
        g = self.db.globals()
        toda_key = 'chaupela_toda' if self.new_bangle.get() == 'Chaupela' else 'panali_toda'
        is_handmade = self.new_type.get() == 'Hand Made Design'
        return {
            'source_toda_price': float(g[toda_key]['value']),
            'katta_price': tutta_to_katta(float(g[toda_key]['value'])),
            'making_cost': 0.0 if is_handmade else float(g['making_cost']['value']),
            'colouring_cost': float(g['colouring']['value']),
            'other_expenses': float(g['other_expenses']['value']),
            'dibbi_packing': float(g['dibbi_packing']['value']),
            'lunchbox_packing': float(g['lunchbox_packing']['value']),
            'dhekedari_cost': float(g['dhekedari_cost']['value']) if is_handmade else 0.0,
            'karigari_per_piece': float(g['karigari_per_piece']['value']) if is_handmade else 0.0,
            'global_sources': {
                'katta_price': 'global_derived',
                'making_cost': 'global',
                'colouring': 'global',
                'other_expenses': 'global',
                'dibbi_packing': 'global',
                'lunchbox_packing': 'global',
                'dhekedari_cost': 'global' if is_handmade else 'not_applicable',
                'karigari_per_piece': 'global' if is_handmade else 'not_applicable',
            },
        }

    def collect_new_model(self):
        common = self.common_model()
        if common['katta_price'] <= 0:
            raise ValueError('Set a positive Toda price for the selected bangle type in Global Prices first.')
        model = {'design_type': self.new_type.get(), 'bangle_type': self.new_bangle.get(), **common, 'materials': []}
        if self.new_type.get() == 'Rhinestone Sheet Design':
            try:
                material = float(self.sheet_material_var.get() or 0)
                if material < 0: raise ValueError
            except Exception:
                raise ValueError('Enter a valid non-negative material cost per bangle.')
            model['sheet_material_cost_per_bangle'] = material
            model['sheet_price_per_bangle'] = material
        else:
            expected = int(self.material_count_var.get() or 0)
            if len(self.handmade_rows) != expected:
                raise ValueError('Click Create material fields after entering the number of materials.')
            total_units_per_bangle = 0.0
            for idx, r in enumerate(self.handmade_rows, 1):
                name = r['name'].get().strip()
                if not name:
                    raise ValueError(f'Enter a material name for Material {idx}.')
                try:
                    units = float(r['units'].get() or 0)
                    sample_units = float(r['sample_units'].get() or 0)
                    sample_weight = float(r['sample_weight'].get() or 0)
                    pricekg = float(r['pricekg'].get() or 0)
                    calc = calc_weighted_material_cost(units, sample_units, sample_weight, pricekg)
                except Exception as e:
                    raise ValueError(f'Enter valid weighted material details for Material {idx}: {e}')
                total_units_per_bangle += units
                saved = self.db.get_material_measurement(name)
                same_as_saved = bool(saved and abs(float(saved['sample_units'])-calc['sample_units'])<1e-9 and abs(float(saved['sample_weight_g'])-calc['sample_weight_g'])<1e-9 and abs(float(saved['price_per_kg'])-calc['price_per_kg'])<1e-9)
                price_source = 'global_material' if (saved is None or same_as_saved) else 'design_specific'
                model['materials'].append({
                    'material_name': name,
                    'material_price_source': price_source,
                    'cost_method': 'Weighted by measured sample',
                    'units_per_bangle': calc['units_per_bangle'],
                    'sample_units': calc['sample_units'],
                    'sample_weight_g': calc['sample_weight_g'],
                    'weight_20_units_g': calc['weight_20_units_g'],
                    'price_per_kg': calc['price_per_kg'],
                    'weight_per_unit_g': calc['weight_per_unit_g'],
                    'weight_per_bangle_g': calc['weight_per_bangle_g'],
                    'kg_per_bangle': calc['kg_per_bangle'],
                    'cost_per_bangle': calc['cost_per_bangle'],
                    'price': calc['price_per_kg'],
                    'usage': calc['units_per_bangle'],
                    'derived_cost': calc['derived_cost'],
                })
            model['sheet_material_cost_per_bangle'] = 0
            model['sheet_price_per_bangle'] = 0
            model['dhekedari_cost'] = float(common['dhekedari_cost'])
            model['karigari_per_piece'] = float(common['karigari_per_piece'])
            model['karigari_cost'] = total_units_per_bangle * model['karigari_per_piece'] * BANGLES_PER_KATTA
        return recalc_model(model)

    def refresh_new_result(self):
        try:
            self.render_result(self.new_result, self.collect_new_model())
        except Exception:
            self.render_result(self.new_result, None)

    def calculate_and_save(self):
        try:
            model = self.collect_new_model()
        except Exception as e:
            messagebox.showerror('Cannot calculate', str(e), parent=self); return
        name = SimplePrompt.ask(self, 'Enter Design Name', 'Design name:')
        if name is None: return
        model['name'] = name.strip()
        try:
            for mat in model.get('materials', []):
                if model.get('design_type') == 'Hand Made Design' and mat.get('material_price_source') == 'global_material':
                    self.db.save_material_measurement(mat['material_name'], mat['sample_units'], mat['sample_weight_g'], mat['price_per_kg'])
            self.db.save_design(model)
        except sqlite3.IntegrityError:
            messagebox.showerror('Duplicate design', 'A design with this name already exists. Enter a different design name.', parent=self); return
        except Exception as e:
            messagebox.showerror('Save failed', str(e), parent=self); return
        messagebox.showinfo('Saved', (
            f'{name}\n\n'
            f'Katta: Manufacturing {money(model["manufacturing_cost"])} | Selling {money(model["katta_selling_price"])}\n'
            f'12-Churi Dibbi: Manufacturing {money(model["churi_manufacturing_price"])} | Selling {money(model["churi_selling_price"])}\n'
            f'Lunchbox (6 × 12-Churi): Manufacturing {money(model["lunchbox_manufacturing_price"])} | Selling {money(model["lunchbox_selling_price"])}'
        ), parent=self)
        self.clear_new()
        self.refresh_all()

    def clear_new(self):
        self.sheet_material_var.set('')
        self.material_count_var.set('0')
        for r in self.handmade_rows: r['frame'].destroy()
        self.handmade_rows.clear()
        self.render_result(self.new_result, None)

    def render_result(self, parent, m):
        for w in parent.winfo_children(): w.destroy()
        if not m:
            ttk.Label(parent, text='Enter the design-specific value(s) and calculate.', style='Card.TLabel').pack(anchor='w')
            return
        ttk.Label(parent, text='Final prices', font=('TkDefaultFont', 12, 'bold'), style='Card.TLabel').pack(anchor='w', pady=(0, 8))
        cards = ttk.Frame(parent, style='Card.TFrame'); cards.pack(fill='x')
        outputs = [
            ('Katta', m['manufacturing_cost'], m['katta_profit'], m['katta_selling_price'], '1 Katta'),
            ('12-Churi / Dibbi', m['churi_manufacturing_price'], m['churi_profit'], m['churi_selling_price'], f'{CHURI_BOXES_PER_KATTA} boxes per Katta'),
            ('Lunchbox', m['lunchbox_manufacturing_price'], m['lunchbox_profit'], m['lunchbox_selling_price'], '1 lunchbox'),
        ]
        for title, mfg, profit, selling, unit in outputs:
            card = ttk.Frame(cards, style='Card.TFrame', padding=12); card.pack(side='left', fill='both', expand=True, padx=(0 if title == 'Katta' else 5, 5 if title != 'Lunchbox' else 0))
            ttk.Label(card, text=title, font=('TkDefaultFont', 12, 'bold'), style='Card.TLabel').pack(anchor='w')
            ttk.Label(card, text=unit, style='Sub.TLabel').pack(anchor='w', pady=(1, 6))
            ttk.Label(card, text=f'Manufacturing: {money(mfg)}', style='Result.TLabel').pack(anchor='w')
            ttk.Label(card, text=f'15% Profit: {money(profit)}', style='Card.TLabel').pack(anchor='w', pady=(6, 1))
            ttk.Label(card, text=f'Selling: {money(selling)}', font=('TkDefaultFont', 12, 'bold'), style='Card.TLabel').pack(anchor='w')
        ttk.Label(parent, text='Selling price = Manufacturing price + 15% of manufacturing price (15% markup)', style='Sub.TLabel').pack(anchor='w', pady=(10, 0))

    def build_saved(self, p):
        top = ttk.Frame(p); top.pack(fill='x', pady=(0, 10))
        self.search_var = tk.StringVar(); ttk.Entry(top, textvariable=self.search_var, width=35).pack(side='left'); ttk.Button(top, text='Search', command=self.refresh_saved).pack(side='left', padx=5)
        ttk.Button(top, text='Refresh', command=self.refresh_saved).pack(side='right')
        nb = ttk.Notebook(p); nb.pack(fill='both', expand=True)
        self.saved_trees = {}
        for label, typ in [('All Designs', None), ('Sheet Designs', 'Rhinestone Sheet Design'), ('Hand Made Designs', 'Hand Made Design')]:
            f = ttk.Frame(nb, padding=6); nb.add(f, text=label)
            tree = ttk.Treeview(f, columns=('name', 'bangle', 'katta', 'dibbi', 'lunch', 'updated'), show='headings')
            for c, h, w in [('name', 'Design', 230), ('bangle', 'Bangle type', 120), ('katta', 'Katta Mfg / Sell', 170), ('dibbi', 'Dibbi Mfg / Sell', 170), ('lunch', 'Lunchbox Mfg / Sell', 185), ('updated', 'Last updated', 170)]:
                tree.heading(c, text=h); tree.column(c, width=w, anchor='w')
            tree.pack(fill='both', expand=True); tree.bind('<Double-1>', lambda _e, t=tree: self.open_design(t))
            menu = tk.Menu(tree, tearoff=False)
            menu.add_command(label='Open details', command=lambda t=tree: self.open_design(t))
            menu.add_command(label='Delete', command=lambda t=tree: self.delete_selected(t))
            tree.bind('<Button-3>', lambda e, m=menu, t=tree: self.show_context_menu(e, t, m))
            self.saved_trees[(label, typ)] = tree
        ttk.Label(p, text='Double-click a design to view its complete calculation or edit only the design-specific values.', style='Sub.TLabel').pack(anchor='w', pady=(8, 0))

    def show_context_menu(self, event, tree, menu):
        item = tree.identify_row(event.y)
        if item:
            tree.selection_set(item); menu.tk_popup(event.x_root, event.y_root)

    def refresh_saved(self):
        if not hasattr(self, 'saved_trees'): return
        for (_label, typ), tree in self.saved_trees.items():
            for i in tree.get_children(): tree.delete(i)
            for r in self.db.list_designs(typ, self.search_var.get().strip()):
                m = recalc_model(json.loads(r['model_json']))
                tree.insert('', 'end', iid=str(r['id']), values=(
                    r['name'], r['bangle_type'],
                    f'{money(m.get("manufacturing_cost", 0))} / {money(m.get("katta_selling_price", 0))}',
                    f'{money(m.get("churi_manufacturing_price", 0))} / {money(m.get("churi_selling_price", 0))}',
                    f'{money(m.get("lunchbox_manufacturing_price", 0))} / {money(m.get("lunchbox_selling_price", 0))}',
                    r['updated_at'].replace('T', ' ')
                ))

    def open_design(self, tree):
        sel = tree.selection()
        if not sel: return
        d = self.db.get_design(int(sel[0]))
        DetailEditWindow(self, d)

    def delete_selected(self, tree):
        sel = tree.selection()
        if sel and messagebox.askyesno('Delete design', 'Delete this design and its price history?', parent=self):
            self.db.delete_design(int(sel[0])); self.refresh_saved(); self.refresh_history()

    def build_globals(self, p):
        self.global_vars = {}
        card = ttk.Frame(p, style='Card.TFrame', padding=15); card.pack(fill='x')
        ttk.Label(card, text='Global / common prices', font=('TkDefaultFont', 16, 'bold'), style='Card.TLabel').pack(anchor='w')
        self._note(card, 'These prices are used automatically for new designs. A change is staged first; saved designs are changed only after Review Changes → Update All.')
        keys = ['chaupela_toda', 'panali_toda', 'making_cost', 'dhekedari_cost', 'karigari_per_piece', 'colouring', 'other_expenses', 'dibbi_packing', 'lunchbox_packing']
        g = self.db.globals()
        for key in keys:
            r = ttk.Frame(card, style='Card.TFrame'); r.pack(fill='x', pady=4)
            ttk.Label(r, text=g[key]['label'], style='Card.TLabel', width=34).pack(side='left')
            v = tk.StringVar(value=f"{g[key]['value']:.2f}"); self.global_vars[key] = v
            ttk.Entry(r, textvariable=v, width=18).pack(side='left')
            ttk.Label(r, text=g[key]['unit'], style='Card.TLabel', width=18).pack(side='left', padx=8)
            ttk.Button(r, text='Review Changes', command=lambda k=key: self.review_global(k)).pack(side='right')
        ttk.Button(p, text='Review all changed prices', style='Accent.TButton', command=self.review_all_globals).pack(anchor='w', pady=12)
        ttk.Label(p, text='Toda is kept here as a global source value. It is converted to Katta only when calculating the global Katta value: Toda × 41 / 74.5.', style='Sub.TLabel', wraplength=1000).pack(anchor='w', pady=6)

    def review_all_globals(self):
        changes = []
        try:
            dbvals = self.db.globals()
            for k, v in self.global_vars.items():
                nv = float(v.get() or 0)
                if nv < 0: raise ValueError(f'{dbvals[k]["label"]} cannot be negative.')
                old = float(dbvals[k]['value'])
                if abs(nv - old) > 1e-9: changes.append((k, old, nv))
            if not changes:
                messagebox.showinfo('No changes', 'There are no changed global prices to review.', parent=self); return
            GlobalBatchReviewWindow(self, changes)
        except Exception as e:
            messagebox.showerror('Invalid value', str(e), parent=self)

    def refresh_globals(self):
        if not hasattr(self, 'global_vars'): return
        g = self.db.globals()
        for k, v in self.global_vars.items(): v.set(f"{g[k]['value']:.2f}")
        if hasattr(self, 'global_summary'): self.refresh_new_global_summary()

    def review_global(self, key):
        try: nv = float(self.global_vars[key].get() or 0)
        except Exception:
            messagebox.showerror('Invalid value', 'Enter a valid non-negative number.', parent=self); return
        if nv < 0:
            messagebox.showerror('Invalid value', 'Prices cannot be negative.', parent=self); return
        old = float(self.db.globals()[key]['value'])
        if abs(old - nv) < 1e-9:
            messagebox.showinfo('No change', 'This value has not changed.', parent=self); return
        GlobalReviewWindow(self, key, old, nv, self.db.affected_by_global_change(key, nv))

    def build_history(self, p):
        ttk.Label(p, text='Price History', style='Title.TLabel').pack(anchor='w', pady=(0, 8))
        ttk.Label(p, text='Saved-design price changes and global price updates are recorded here.', style='Sub.TLabel').pack(anchor='w', pady=(0, 10))
        self.history_tree = ttk.Treeview(p, columns=('design', 'field', 'old', 'new', 'date'), show='headings')
        for c, h, w in [('design', 'Design', 230), ('field', 'Field changed', 300), ('old', 'Previous', 120), ('new', 'New', 120), ('date', 'Date / time', 210)]: self.history_tree.heading(c, text=h); self.history_tree.column(c, width=w)
        self.history_tree.pack(fill='both', expand=True, pady=(0, 12))
        ttk.Label(p, text='Global price updates', font=('TkDefaultFont', 12, 'bold')).pack(anchor='w', pady=(0, 5))
        self.global_history_tree = ttk.Treeview(p, columns=('field', 'old', 'new', 'affected', 'date'), show='headings', height=7)
        for c, h, w in [('field', 'Global price', 280), ('old', 'Previous', 120), ('new', 'New', 120), ('affected', 'Designs updated', 140), ('date', 'Date / time', 210)]: self.global_history_tree.heading(c, text=h); self.global_history_tree.column(c, width=w)
        self.global_history_tree.pack(fill='x')

    def refresh_history(self):
        if not hasattr(self, 'history_tree'): return
        for tree in (self.history_tree, self.global_history_tree):
            for i in tree.get_children(): tree.delete(i)
        for r in self.db.history(): self.history_tree.insert('', 'end', values=(r['design_name'], r['field_name'], money(r['previous_value']), money(r['new_value']), r['changed_at'].replace('T', ' ')))
        labels = self.db.globals()
        for r in self.db.conn.execute('SELECT * FROM global_update_history ORDER BY applied_at DESC'):
            self.global_history_tree.insert('', 'end', values=(labels.get(r['global_key'], {'label': r['global_key']})['label'], money(r['old_value']), money(r['new_value']), r['affected_count'], r['applied_at'].replace('T', ' ')))

    def build_materials(self, p):
        ttk.Label(p, text='Material Costs', style='Title.TLabel').pack(anchor='w')
        ttk.Label(p, text='Separate your reusable material costs by the type of bangle work. Changes to saved material prices can update eligible designs after review.', style='Sub.TLabel', wraplength=1050).pack(anchor='w', pady=(4,10))

        self.material_nb = ttk.Notebook(p)
        self.material_nb.pack(fill='both', expand=True)
        self.material_pages = {}
        for title in ('Rhinestone Material Cost', 'Hand Made Bangle Material Cost'):
            page = ttk.Frame(self.material_nb, padding=8)
            self.material_nb.add(page, text=title)
            self.material_pages[title] = page

        self._build_material_category_page(self.material_pages['Rhinestone Material Cost'], 'Rhinestone Material Cost')
        self._build_material_category_page(self.material_pages['Hand Made Bangle Material Cost'], 'Hand Made Bangle Material Cost')

    def _build_material_category_page(self, page, category):
        top = ttk.Frame(page); top.pack(fill='x', pady=(0,8))
        ttk.Button(top, text='Refresh', command=self.refresh_materials).pack(side='right')
        if category == 'Rhinestone Material Cost':
            ttk.Label(top, text='Existing Sheet Design material costs. Each row belongs to its saved sheet design.', style='Sub.TLabel').pack(side='left')
            cols = ('name','per_bangle','updated')
            heads = [('name','Sheet Design',300),('per_bangle','Material cost / bangle',190),('updated','Last updated',210)]
        else:
            ttk.Label(top, text='Saved figures and hand-made materials. Their sample measurement and ₹/kg details are stored here.', style='Sub.TLabel').pack(side='left')
            cols = ('name','sample_n','sample_w','price','used','updated')
            heads = [('name','Material / Figure',240),('sample_n','Sample pieces',120),('sample_w','Sample weight (g)',150),('price','Price / kg',130),('used','Designs using it',150),('updated','Last updated',210)]
        tree = ttk.Treeview(page, columns=cols, show='headings')
        for c,h,w in heads:
            tree.heading(c,text=h); tree.column(c,width=w,anchor='w')
        tree.pack(fill='both', expand=True)
        tree.bind('<Double-1>', lambda _e, cat=category: self.edit_selected_material_category(cat))
        setattr(self, 'materials_tree_' + ('rhinestone' if category.startswith('Rhinestone') else 'handmade'), tree)
        b=ttk.Frame(page); b.pack(fill='x', pady=(8,0))
        ttk.Button(b,text='Change selected price',style='Accent.TButton',command=lambda cat=category:self.edit_selected_material_category(cat)).pack(side='left')

    def refresh_materials(self):
        # Rhinestone tab is backed by existing Sheet Designs because those designs
        # historically stored only a material cost per bangle, not a named material master.
        sheet_tree = getattr(self, 'materials_tree_rhinestone', None)
        if sheet_tree:
            for i in sheet_tree.get_children(): sheet_tree.delete(i)
            for d in self.db.list_designs('Rhinestone Sheet Design'):
                m = recalc_model(json.loads(d['model_json']))
                sheet_tree.insert('', 'end', iid='design:'+str(d['id']), values=(
                    d['name'], money(m.get('sheet_material_cost_per_bangle', m.get('sheet_price_per_bangle', 0))),
                    d['updated_at'].replace('T',' ')
                ))

        hand_tree = getattr(self, 'materials_tree_handmade', None)
        if hand_tree:
            for i in hand_tree.get_children(): hand_tree.delete(i)
            for m in self.db.list_material_measurements():
                if m.get('category','Hand Made Bangle Material Cost') != 'Hand Made Bangle Material Cost': continue
                hand_tree.insert('', 'end', iid='material:'+m['material_name'], values=(
                    m['material_name'], f"{m['sample_units']:.0f}", f"{m['sample_weight_g']:.3f}", money(m['price_per_kg']),
                    m['design_count'], m['updated_at'].replace('T',' ')
                ))

    def edit_selected_material_category(self, category):
        if category == 'Rhinestone Material Cost':
            tree = getattr(self, 'materials_tree_rhinestone', None)
            if not tree: return
            sel = tree.selection()
            if not sel:
                messagebox.showinfo('Select sheet design','Select a Sheet Design first.',parent=self); return
            iid = sel[0]
            if not iid.startswith('design:'): return
            design_id = int(iid.split(':',1)[1])
            d = self.db.get_design(design_id)
            if d:
                current = float(d['model'].get('sheet_material_cost_per_bangle', d['model'].get('sheet_price_per_bangle', 0)))
                SheetMaterialPriceWindow(self, d, current)
            return

        tree = getattr(self, 'materials_tree_handmade', None)
        if not tree: return
        sel=tree.selection()
        if not sel:
            messagebox.showinfo('Select material','Select a saved material or figure first.',parent=self); return
        iid=sel[0]
        if not iid.startswith('material:'): return
        name=iid.split(':',1)[1]
        row=next((x for x in self.db.list_material_measurements() if x['material_name'].casefold()==name.casefold() and x.get('category','Hand Made Bangle Material Cost')=='Hand Made Bangle Material Cost'),None)
        if row:
            MaterialPriceReviewWindow(self,name,float(row['price_per_kg']))

    # ---------------- Inventory ----------------
    def build_inventory(self, p):
        ttk.Label(p, text='Inventory', style='Title.TLabel').pack(anchor='w')
        ttk.Label(
            p,
            text='For now this section records inventory additions only: raw bangles sent for colouring, coloured bangles received into storage, Rhinestones, Sheet, and packing. Usage and designer issue will be added later.',
            style='Sub.TLabel', wraplength=1100
        ).pack(anchor='w', pady=(4,10))
        self.inventory_nb = ttk.Notebook(p); self.inventory_nb.pack(fill='both', expand=True)
        self.inventory_pages={}
        for label in ('Dashboard','Raw Bangles → Colouring','Rhinestone Stock','Sheet Stock','Packing Stock','Addition History'):
            f=ttk.Frame(self.inventory_nb,padding=8); self.inventory_nb.add(f,text=label); self.inventory_pages[label]=f
        self._build_inventory_dashboard(self.inventory_pages['Dashboard'])
        self._build_coloring_page(self.inventory_pages['Raw Bangles → Colouring'])
        self._build_rhinestone_stock_page(self.inventory_pages['Rhinestone Stock'])
        self._build_sheet_stock_page(self.inventory_pages['Sheet Stock'])
        self._build_packing_stock_page(self.inventory_pages['Packing Stock'])
        self._build_inventory_ledger_page(self.inventory_pages['Addition History'])

    def _build_inventory_dashboard(self,p):
        self.inventory_dash_colored=ttk.Treeview(p,columns=('size','toda','katta','bangles'),show='headings',height=7)
        for c,h,w in [('size','Size',150),('toda','Toda',150),('katta','Katta',150),('bangles','Bangles (calculated)',180)]:
            self.inventory_dash_colored.heading(c,text=h); self.inventory_dash_colored.column(c,width=w)
        ttk.Label(p,text='Coloured Bangle Storage',font=('TkDefaultFont',12,'bold')).pack(anchor='w',pady=(0,5)); self.inventory_dash_colored.pack(fill='x',pady=(0,15))
        cols=ttk.Frame(p); cols.pack(fill='both',expand=True)
        left=ttk.Frame(cols); left.pack(side='left',fill='both',expand=True,padx=(0,6)); right=ttk.Frame(cols); right.pack(side='left',fill='both',expand=True,padx=(6,0))
        ttk.Label(left,text='Rhinestone Stock',font=('TkDefaultFont',12,'bold')).pack(anchor='w')
        self.inventory_dash_rh=ttk.Treeview(left,columns=('name','type','color','guru_packet','gurus'),show='headings',height=7)
        for c,h,w in [('name','Material',180),('type','Type',90),('color','Colour',100),('guru_packet','Gurus / packet',110),('gurus','Total Gurus',110)]:
            self.inventory_dash_rh.heading(c,text=h); self.inventory_dash_rh.column(c,width=w)
        self.inventory_dash_rh.pack(fill='both',expand=True,pady=(5,0))
        ttk.Label(right,text='Sheet & Packing Stock',font=('TkDefaultFont',12,'bold')).pack(anchor='w')
        self.inventory_dash_other=ttk.Treeview(right,columns=('item','unit','qty'),show='headings',height=7)
        for c,h,w in [('item','Item',230),('unit','Unit',100),('qty','Current stock',150)]: self.inventory_dash_other.heading(c,text=h); self.inventory_dash_other.column(c,width=w)
        self.inventory_dash_other.pack(fill='both',expand=True,pady=(5,0))
        self.inventory_dash_note=ttk.Label(p,text='',style='Sub.TLabel',wraplength=1080); self.inventory_dash_note.pack(anchor='w',pady=(10,0))

    def _build_coloring_page(self,p):
        top=ttk.Frame(p); top.pack(fill='x',pady=(0,8))
        ttk.Button(top,text='1. Record Raw Purchase → Send to Colouring',style='Accent.TButton',command=lambda: ColoringPurchaseWindow(self)).pack(side='left')
        ttk.Button(top,text='2. Enter / Edit Colour List',command=self.open_selected_color_allocation).pack(side='left',padx=8)
        ttk.Button(top,text='Receive Coloured Bangles',command=lambda: ColoredReceiveWindow(self)).pack(side='left',padx=8)
        ttk.Button(top,text='Refresh',command=self.refresh_inventory).pack(side='right')
        ttk.Label(p,text='Step 1: enter total Toda by bangle size and save the batch. Step 2: select the saved batch and enter how its Toda is divided by colour. Colour allocation is recorded separately for each size and colour.',style='Sub.TLabel',wraplength=1000).pack(anchor='w',pady=(0,8))
        self.coloring_tree=ttk.Treeview(p,columns=('batch','date','sizes','purchased','colours','allocated','received','status'),show='headings')
        for c,h,w in [('batch','Batch',75),('date','Purchased',165),('sizes','Size lines',85),('purchased','Purchased Toda',125),('colours','Colour rows',95),('allocated','Colour Toda',110),('received','Received Katta',115),('status','Status',105)]: self.coloring_tree.heading(c,text=h); self.coloring_tree.column(c,width=w)
        self.coloring_tree.pack(fill='both',expand=True)
        self.coloring_tree.bind('<Double-1>', lambda _e: self.open_selected_color_allocation())

    def open_selected_color_allocation(self):
        sel=self.coloring_tree.selection() if hasattr(self,'coloring_tree') else ()
        if not sel:
            messagebox.showinfo('Select batch','Select a saved colouring batch first.',parent=self)
            return
        vals=self.coloring_tree.item(sel[0],'values')
        if not vals:
            return
        try:
            ColorAllocationWindow(self,int(vals[0]))
        except Exception as e:
            messagebox.showerror('Cannot open colour list',str(e),parent=self)

    def _build_rhinestone_stock_page(self,p):
        top=ttk.Frame(p); top.pack(fill='x',pady=(0,8))
        ttk.Button(top,text='Add Rhinestone Stock',style='Accent.TButton',command=lambda: RhinestoneStockWindow(self)).pack(side='left')
        ttk.Button(top,text='Refresh',command=self.refresh_inventory).pack(side='right')
        ttk.Label(p,text='Rhinestone stock is measured in Gurus. Each material stores its own Gurus-per-packet value. 1 Guru = 144 Rhinestones.',style='Sub.TLabel',wraplength=1000).pack(anchor='w',pady=(0,8))
        self.rh_stock_tree=ttk.Treeview(p,columns=('name','type','color','guru_packet','gurus','packets','loose','stones'),show='headings')
        for c,h,w in [('name','Material / Figure',190),('type','Type',90),('color','Colour',100),('guru_packet','Gurus / packet',110),('gurus','Total Gurus',110),('packets','Full Packets',100),('loose','Loose Gurus',110),('stones','Rhinestones',150)]:
            self.rh_stock_tree.heading(c,text=h); self.rh_stock_tree.column(c,width=w)
        self.rh_stock_tree.pack(fill='both',expand=True)

    def _build_sheet_stock_page(self,p):
        top=ttk.Frame(p); top.pack(fill='x',pady=(0,8))
        ttk.Button(top,text='Add Sheet Stock',style='Accent.TButton',command=lambda: SheetStockWindow(self)).pack(side='left')
        ttk.Button(top,text='Refresh',command=self.refresh_inventory).pack(side='right')
        ttk.Label(p,text='Sheet inventory is measured in Lines. 1 line is for 1 bangle. Enter how many sheets you have and how many lines each sheet contains (for example 100 sheets × 60 lines).',style='Sub.TLabel',wraplength=1000).pack(anchor='w',pady=(0,8))
        self.sheet_stock_tree=ttk.Treeview(p,columns=('name','lines','sheets'),show='headings')
        for c,h,w in [('name','Sheet / Material',300),('lines','Current Lines',180),('sheets','Sheets Recorded as Added',220)]: self.sheet_stock_tree.heading(c,text=h); self.sheet_stock_tree.column(c,width=w)
        self.sheet_stock_tree.pack(fill='both',expand=True)

    def _build_packing_stock_page(self,p):
        top=ttk.Frame(p); top.pack(fill='x',pady=(0,8))
        ttk.Button(top,text='Add Packing Stock',style='Accent.TButton',command=lambda: PackingStockWindow(self)).pack(side='left')
        ttk.Button(top,text='Refresh',command=self.refresh_inventory).pack(side='right')
        ttk.Label(p,text='Packing stock additions: 12-Churi Dibbi and Lunchbox. Quantities are stored as pieces.',style='Sub.TLabel').pack(anchor='w',pady=(0,8))
        self.packing_stock_tree=ttk.Treeview(p,columns=('item','qty'),show='headings'); self.packing_stock_tree.heading('item',text='Packing item'); self.packing_stock_tree.heading('qty',text='Current pieces'); self.packing_stock_tree.column('item',width=300); self.packing_stock_tree.column('qty',width=200); self.packing_stock_tree.pack(fill='both',expand=True)

    def _build_inventory_ledger_page(self,p):
        top=ttk.Frame(p); top.pack(fill='x',pady=(0,8)); ttk.Button(top,text='Refresh',command=self.refresh_inventory).pack(side='right')
        self.inv_ledger_tree=ttk.Treeview(p,columns=('date','category','item','size','qty','unit','note'),show='headings')
        for c,h,w in [('date','Date/Time',170),('category','Category',130),('item','Item / Reference',250),('size','Size',90),('qty','Added Quantity',120),('unit','Unit',110),('note','Note',260)]: self.inv_ledger_tree.heading(c,text=h); self.inv_ledger_tree.column(c,width=w,anchor='w')
        self.inv_ledger_tree.pack(fill='both',expand=True)

    def refresh_inventory(self):
        if not hasattr(self,'inventory_dash_colored'): return
        for tree in (self.inventory_dash_colored,self.inventory_dash_rh,self.inventory_dash_other,self.coloring_tree,self.rh_stock_tree,self.sheet_stock_tree,self.packing_stock_tree,self.inv_ledger_tree):
            for i in tree.get_children(): tree.delete(i)
        for r in self.db.colored_bangle_stock():
            self.inventory_dash_colored.insert('', 'end', values=(r['size'], f"{r['toda']:.3f}", f"{r['katta']:.3f}", f"{r['bangles']:.0f}"))
        for r in self.db.rhinestone_stock_summary():
            self.inventory_dash_rh.insert('', 'end', values=(r['item_name'], r.get('rhinestone_type') or '—', r.get('color') or '—', f"{float(r.get('gurus_per_packet') or 0):.2f}", f"{float(r['gurus']):.2f}"))
            self.rh_stock_tree.insert('', 'end', values=(
                r['item_name'], r.get('rhinestone_type') or '—', r.get('color') or '—',
                f"{float(r.get('gurus_per_packet') or 0):.2f}", f"{float(r['gurus']):.2f}",
                r['full_packets'], f"{float(r['loose_gurus']):.2f}", f"{float(r['total_rhinestones']):,.0f}"
            ))
        for r in self.db.sheet_stock_summary():
            self.sheet_stock_tree.insert('', 'end', values=(r['item_name'],f"{r['quantity']:.2f}",f"{r['sheet_purchases']:.2f}"))
            self.inventory_dash_other.insert('', 'end', values=(r['item_name'],'line',f"{r['quantity']:.2f}"))
        for name in ('12-Churi Dibbi','Lunchbox'):
            q=self.db._stock_qty('packing',name)
            if q>1e-9:
                self.packing_stock_tree.insert('', 'end', values=(name,f'{q:.0f}'))
                self.inventory_dash_other.insert('', 'end', values=(name,'piece',f'{q:.0f}'))
        for r in self.db.list_coloring_batches():
            self.coloring_tree.insert('', 'end', values=(r['id'],r['purchased_at'].replace('T',' '),r['line_count'],f"{r['purchased_toda']:.3f}",r['allocation_count'],f"{r['allocated_toda']:.3f}",f"{r['received_katta']:.3f}",r['status'] + (' • Colour list ' + r['allocation_status'] if r['allocation_status'] != 'Not entered' else ' • Colour list pending')))
        for r in self.db.inventory_ledger():
            if r['direction'] != 1:
                continue
            qty=float(r['quantity']); unit=r['unit']
            if r['category']=='colored_bangle':
                qty=qty/BANGLES_PER_KATTA; unit='Katta'
            elif r['category']=='rhinestone':
                unit='Guru'
            elif r['category']=='sheet':
                unit='Line'
            elif r['category']=='packing':
                unit='Piece'
            self.inv_ledger_tree.insert('', 'end', values=(r['created_at'].replace('T',' '),r['category'],r['item_name'],r.get('size') or '',f"+{qty:.3f}" if isinstance(qty,float) else f"+{qty}",unit,r.get('note') or ''))
        self.inventory_dash_note.config(text=f'Conversions: 1 Katta = {BANGLES_PER_KATTA} bangles; 1 Toda = {BANGLES_PER_TODA} bangles. Rhinestones: each material has its own Gurus/packet; 1 Guru = 144 Rhinestones. Sheets: 1 line = 1 bangle. This phase records additions only.')

    def build_backup(self, p):
        ttk.Label(p, text='Database backup and restore', style='Title.TLabel').pack(anchor='w')
        ttk.Label(p, text=f'Database file: {self.db.path}', style='Sub.TLabel', wraplength=1000).pack(anchor='w', pady=(4, 20))
        c = ttk.Frame(p, style='Card.TFrame', padding=20); c.pack(fill='x')
        ttk.Button(c, text='Backup Database', style='Accent.TButton', command=self.backup).pack(anchor='w')
        ttk.Label(c, text='Creates a complete SQLite backup including designs, materials, global prices and price history.', style='Card.TLabel').pack(anchor='w', pady=(7, 18))
        ttk.Button(c, text='Restore Database', command=self.restore).pack(anchor='w')
        ttk.Label(c, text='A safety copy of the current database is made before restoration.', style='Card.TLabel').pack(anchor='w', pady=(7, 0))
        ttk.Label(p, text=f'Version {APP_VERSION}  •  Offline local application', style='Sub.TLabel').pack(anchor='w', pady=20)

    def backup(self):
        path = filedialog.asksaveasfilename(title='Backup Database', defaultextension='.sqlite3', filetypes=[('SQLite database', '*.sqlite3'), ('All files', '*.*')], initialfile='glass_bangle_backup.sqlite3')
        if not path: return
        try:
            self.db.backup(path); messagebox.showinfo('Backup complete', f'Backup saved to:\n{path}', parent=self)
        except Exception as e: messagebox.showerror('Backup failed', str(e), parent=self)

    def restore(self):
        path = filedialog.askopenfilename(title='Restore Database', filetypes=[('SQLite database', '*.sqlite3'), ('All files', '*.*')])
        if not path: return
        if not messagebox.askyesno('Restore database', 'Restoring will replace current data. A safety copy will be created first. Continue?', parent=self): return
        try:
            self.db.restore(path); self.refresh_all(); messagebox.showinfo('Restore complete', 'The database was restored successfully.', parent=self)
        except Exception as e: messagebox.showerror('Restore failed', str(e), parent=self)

    def refresh_all(self):
        self.refresh_saved(); self.refresh_globals(); self.refresh_history(); self.refresh_materials(); self.refresh_inventory(); self.refresh_new_global_summary()

    def show_about(self):
        messagebox.showinfo('About Glass Bangle Manager', f'{APP_NAME}\nVersion {APP_VERSION}\n\n1 Katta = 41 ganda\n1 ganda = 4 bangles\n1 Katta = 164 bangles\n1 Toda = 74.5 ganda\n12-Churi boxes per Katta = 13\nHand Made materials = pieces/bangle × (sample weight ÷ sample pieces) × ₹/kg\nHand Made Thekedari = global ₹/Katta\nHand Made Karigari = global ₹/piece × pieces per bangle × 164\nSelling price = manufacturing + 15% of manufacturing')

    def on_close(self):
        try: self.db.close()
        finally: self.destroy()


class SimplePrompt:
    @staticmethod
    def ask(parent, title, prompt):
        win = tk.Toplevel(parent); win.title(title); win.transient(parent); win.grab_set(); win.resizable(False, False)
        ttk.Label(win, text=prompt).pack(padx=20, pady=(20, 8))
        v = tk.StringVar(); e = ttk.Entry(win, textvariable=v, width=40); e.pack(padx=20); e.focus_set()
        result = {'v': None}
        def ok():
            if not v.get().strip(): messagebox.showerror('Name required', 'Enter a design name.', parent=win); return
            result['v'] = v.get(); win.destroy()
        ttk.Button(win, text='Save', style='Accent.TButton', command=ok).pack(side='left', padx=(20, 8), pady=18)
        ttk.Button(win, text='Cancel', command=win.destroy).pack(side='left', pady=18)
        win.bind('<Return>', lambda _e: ok()); parent.wait_window(win); return result['v']


class InventoryFormBase(tk.Toplevel):
    def __init__(self, app, title, geometry='720x520'):
        super().__init__(app); self.app=app; self.title(title); self.geometry(geometry); self.transient(app); self.grab_set()
    def field(self,parent,label,var,width=24):
        row=ttk.Frame(parent); row.pack(fill='x',pady=5); ttk.Label(row,text=label,width=28).pack(side='left'); ttk.Entry(row,textvariable=var,width=width).pack(side='left'); return row

class ColoringPurchaseWindow(InventoryFormBase):
    DEFAULT_SIZES = ['2-8', '2-6', '2-4', '2-2']

    def __init__(self, app):
        super().__init__(app,'Raw Bangles Purchase → Colouring','760x680')
        ttk.Label(self,text='Record raw bangle purchase',font=('TkDefaultFont',16,'bold')).pack(anchor='w',padx=15,pady=(15,4))
        ttk.Label(self,text='Step 1: enter the total Toda purchased for each bangle size. Save this first; colour allocation is entered separately in the next step.',foreground=MUTED,wraplength=680).pack(anchor='w',padx=15,pady=(0,10))
        self.rows=[]; self.rows_frame=ttk.Frame(self); self.rows_frame.pack(fill='both',expand=True,padx=15)
        self.note=tk.StringVar();
        for size in self.DEFAULT_SIZES:
            self.add_row(size)
        ttk.Button(self,text='Add size',command=self.add_row).pack(anchor='w',padx=15,pady=6)
        self.field(self,'Note (optional)',self.note)
        b=ttk.Frame(self,padding=15); b.pack(fill='x'); ttk.Button(b,text='Cancel',command=self.destroy).pack(side='right'); ttk.Button(b,text='Save Purchase & Send to Colouring',style='Accent.TButton',command=self.save).pack(side='right',padx=8)

    def add_row(self, initial_size=''):
        f=ttk.Frame(self.rows_frame); f.pack(fill='x',pady=4)
        size=tk.StringVar(value=initial_size); toda=tk.StringVar()
        ttk.Label(f,text=f'Size {len(self.rows)+1}',width=10).pack(side='left')
        ttk.Entry(f,textvariable=size,width=16).pack(side='left',padx=5)
        ttk.Label(f,text='Toda').pack(side='left')
        ttk.Entry(f,textvariable=toda,width=14).pack(side='left',padx=5)
        ttk.Button(f,text='Remove',command=lambda row=f, entry=(size,toda): self.remove_row(row,entry)).pack(side='left',padx=5)
        self.rows.append((f,size,toda))

    def remove_row(self,row,entry):
        if len(self.rows)<=1:
            messagebox.showinfo('Cannot remove','Keep at least one size.',parent=self); return
        self.rows=[r for r in self.rows if r[0] is not row]
        row.destroy()
        for i,(frame,*_) in enumerate(self.rows,1):
            for child in frame.winfo_children():
                if isinstance(child,ttk.Label): child.configure(text=f'Size {i}'); break

    def save(self):
        try:
            lines=[(a.get().strip(),float(b.get() or 0)) for _,a,b in self.rows]
            batch_id=self.app.db.record_coloring_purchase(lines,self.note.get())
            self.app.refresh_all()
            self.destroy()
            ColorAllocationWindow(self.app,batch_id)
        except Exception as e: messagebox.showerror('Cannot save',str(e),parent=self)

class ColorAllocationWindow(InventoryFormBase):
    def __init__(self, app, batch_id):
        super().__init__(app,'Enter Colour List for Saved Colouring Batch','1120x650')
        self.batch_id=int(batch_id)
        self.lines=self.app.db.coloring_batch_lines(self.batch_id)
        if not self.lines:
            raise ValueError('Colouring batch not found.')
        # Keep the requested visual order: common sizes first, then any custom sizes.
        preferred=['2-8','2-6','2-4','2-2']
        saved=[r['size'] for r in self.lines]
        self.sizes=[s for s in preferred if s in saved] + [s for s in saved if s not in preferred]
        self.purchased={r['size']:float(r['purchased_toda']) for r in self.lines}
        ttk.Label(self,text=f'Colour allocation — Batch {self.batch_id}',font=('TkDefaultFont',16,'bold')).pack(anchor='w',padx=15,pady=(15,5))
        ttk.Label(self,text='Step 2: each colour is one row. Enter the Toda for that colour under every bangle size. Leave a cell blank when that colour is not used for that size. The total for each size must equal the Toda saved in Step 1.',foreground=MUTED,wraplength=1050).pack(anchor='w',padx=15,pady=(0,10))
        self.summary=ttk.Label(self,text='',style='Sub.TLabel',wraplength=1050); self.summary.pack(anchor='w',padx=15,pady=(0,8))
        matrix=ttk.Frame(self); matrix.pack(fill='both',expand=True,padx=15)
        header=ttk.Frame(matrix); header.pack(fill='x',pady=(0,4))
        ttk.Label(header,text='Colour',width=18).pack(side='left',padx=2)
        for size in self.sizes:
            ttk.Label(header,text=size,width=12,anchor='center').pack(side='left',padx=2)
        ttk.Label(header,text='',width=9).pack(side='left',padx=2)
        # Set the row container before creating any colour rows.
        # v2.6.0 initialized this attribute after add_row(), which made the
        # first colour row unable to create its Entry widgets correctly.
        self.rows_frame = matrix
        self.rows=[]
        existing=self.app.db.list_coloring_allocations(self.batch_id)
        grouped={}
        for r in existing:
            grouped.setdefault(r['color'],{})[r['size']]=float(r['allocated_toda'])
        if grouped:
            for color, vals in grouped.items(): self.add_row(color, vals)
        else:
            self.add_row()
        ttk.Button(self,text='Add Colour',command=self.add_row).pack(anchor='w',padx=15,pady=7)
        b=ttk.Frame(self,padding=15); b.pack(fill='x'); ttk.Button(b,text='Cancel',command=self.destroy).pack(side='right'); ttk.Button(b,text='Save Colour List',style='Accent.TButton',command=self.save).pack(side='right',padx=8)
        self._update_summary()

    def add_row(self, color='', values=None):
        values=values or {}
        f=ttk.Frame(self.rows_frame); f.pack(fill='x',pady=4)
        color_var=tk.StringVar(value=color)
        ttk.Entry(f,textvariable=color_var,width=18).pack(side='left',padx=2)
        cell_vars=[]
        for size in self.sizes:
            v=tk.StringVar(value='' if size not in values else str(values[size]))
            ttk.Entry(f,textvariable=v,width=12,justify='right').pack(side='left',padx=2)
            v.trace_add('write',lambda *_: self._update_summary())
            cell_vars.append(v)
        ttk.Button(f,text='Remove',width=8,command=lambda row=f: self.remove_row(row)).pack(side='left',padx=2)
        color_var.trace_add('write',lambda *_: self._update_summary())
        self.rows.append((f,color_var,cell_vars))
        self._update_summary()

    def remove_row(self,row):
        if len(self.rows)<=1:
            messagebox.showinfo('Cannot remove','Keep at least one colour row.',parent=self); return
        self.rows=[r for r in self.rows if r[0] is not row]
        row.destroy(); self._update_summary()

    def _update_summary(self):
        parts=[]
        for size in self.sizes:
            total=0.0
            idx=self.sizes.index(size)
            for _,_,cells in self.rows:
                try: total+=float(cells[idx].get() or 0)
                except Exception: pass
            target=self.purchased.get(size,0.0)
            mark='✓' if abs(total-target) < 1e-9 else '!'
            parts.append(f'{size}: {total:.3f}/{target:.3f} Toda {mark}')
        self.summary.configure(text='   '.join(parts))

    def save(self):
        try:
            allocations=[]
            seen_colors=set()
            for _,cv,cells in self.rows:
                color=cv.get().strip()
                if not color:
                    raise ValueError('Enter a colour for every row.')
                if color.casefold() in seen_colors:
                    raise ValueError('Do not enter the same colour twice in one colouring batch.')
                seen_colors.add(color.casefold())
                any_value=False
                for idx,size in enumerate(self.sizes):
                    raw=cells[idx].get().strip()
                    if raw == '':
                        continue
                    toda=float(raw)
                    if toda < 0:
                        raise ValueError('Colour Toda cannot be negative.')
                    if toda <= 0:
                        continue
                    allocations.append((size,color,toda)); any_value=True
                if not any_value:
                    raise ValueError(f'Enter Toda for at least one size for colour {color}.')
            self.app.db.save_coloring_allocations(self.batch_id,allocations)
            self.app.refresh_all(); self.destroy(); messagebox.showinfo('Saved','Colour list was saved for this colouring batch.',parent=self.app)
        except Exception as e: messagebox.showerror('Cannot save colour list',str(e),parent=self)

class ColoredReceiveWindow(InventoryFormBase):
    def __init__(self, app):
        super().__init__(app,'Receive Coloured Bangles','720x430')
        ttk.Label(self,text='Receive coloured bangles',font=('TkDefaultFont',16,'bold')).pack(anchor='w',padx=15,pady=(15,5))
        self.pending=self.app.db.list_pending_coloring_lines(); self.choice=tk.StringVar(); self.lookup={}
        values=[]
        for r in self.pending:
            label=f"Batch {r['batch_id']} • Size {r['size']} • Remaining {r['remaining_katta']:.3f} Katta"; values.append(label); self.lookup[label]=r
        row=ttk.Frame(self); row.pack(fill='x',padx=15,pady=10); ttk.Label(row,text='Colouring record',width=24).pack(side='left'); self.combo=ttk.Combobox(row,textvariable=self.choice,values=values,state='readonly',width=70); self.combo.pack(side='left')
        self.received=tk.StringVar(); self.note=tk.StringVar()
        self.field(self,'Katta received after counting',self.received); self.field(self,'Note (optional)',self.note)
        ttk.Label(self,text=f'Count the returned bangles, convert the result to Katta, and enter the Katta here. The software stores the equivalent {BANGLES_PER_KATTA} bangles per Katta internally. Do not enter individual bangle count.',foreground=MUTED,wraplength=650).pack(anchor='w',padx=15,pady=5)
        b=ttk.Frame(self,padding=15); b.pack(fill='x',side='bottom'); ttk.Button(b,text='Cancel',command=self.destroy).pack(side='right'); ttk.Button(b,text='Save Receipt',style='Accent.TButton',command=self.save).pack(side='right',padx=8)
        if values: self.combo.current(0)
    def save(self):
        try:
            if self.choice.get() not in self.lookup: raise ValueError('Select a colouring record.')
            self.app.db.receive_colored_bangles(self.lookup[self.choice.get()]['id'],float(self.received.get() or 0),self.note.get()); self.app.refresh_all(); self.destroy(); messagebox.showinfo('Received','Coloured bangles were added to storage stock.',parent=self.app)
        except Exception as e: messagebox.showerror('Cannot receive',str(e),parent=self)

class RhinestoneStockWindow(InventoryFormBase):
    def __init__(self, app):
        super().__init__(app,'Add Rhinestone Stock','760x600')
        ttk.Label(self,text='Add Rhinestone Material',font=('TkDefaultFont',16,'bold')).pack(anchor='w',padx=15,pady=(15,5))
        self.name=tk.StringVar(); self.rtype=tk.StringVar(); self.color=tk.StringVar(); self.gurus_packet=tk.StringVar(); self.packets=tk.StringVar(); self.gurus=tk.StringVar(); self.note=tk.StringVar()
        self.field(self,'Material name',self.name)
        self.name.trace_add('write',lambda *_: self._load_existing())
        row=ttk.Frame(self); row.pack(fill='x',pady=5,padx=15); ttk.Label(row,text='Rhinestone type',width=28).pack(side='left'); self.type_box=ttk.Combobox(row,textvariable=self.rtype,values=['LCT','Shadow','White','Colored'],state='readonly',width=24); self.type_box.pack(side='left'); self.type_box.bind('<<ComboboxSelected>>',lambda _e:self._toggle_color())
        self.color_row=ttk.Frame(self); self.color_row.pack(fill='x',pady=5,padx=15); ttk.Label(self.color_row,text='Colour (for Colored)',width=28).pack(side='left'); ttk.Entry(self.color_row,textvariable=self.color,width=24).pack(side='left')
        self._toggle_color()
        self.field(self,'Gurus in one packet',self.gurus_packet)
        self.field(self,'Number of full packets added',self.packets)
        self.field(self,'Loose Gurus added',self.gurus)
        self.field(self,'Note (optional)',self.note)
        ttk.Label(self,text='Required: LCT, Shadow, White, or Colored. If Colored is selected, enter the colour. Packet size is material-specific, so enter how many Gurus are in one packet.',foreground=MUTED,wraplength=680).pack(anchor='w',padx=15,pady=5)
        self.loaded_note=ttk.Label(self,text='',style='Sub.TLabel',wraplength=680); self.loaded_note.pack(anchor='w',padx=15,pady=3)
        b=ttk.Frame(self,padding=15); b.pack(fill='x',side='bottom'); ttk.Button(b,text='Cancel',command=self.destroy).pack(side='right'); ttk.Button(b,text='Add Stock',style='Accent.TButton',command=self.save).pack(side='right',padx=8)
    def _toggle_color(self):
        if self.rtype.get()=='Colored':
            if not self.color_row.winfo_manager(): self.color_row.pack(fill='x',pady=5,padx=15,after=self.type_box.master)
        else:
            self.color.set('')
            self.color_row.pack_forget()
    def _load_existing(self):
        item=self.app.db.get_rhinestone_item(self.name.get())
        if item:
            if item.get('rhinestone_type'):
                self.rtype.set(item['rhinestone_type'])
                self.color.set(item.get('color') or '')
                self.gurus_packet.set(str(item.get('gurus_per_packet') or ''))
                self._toggle_color()
                self.loaded_note.configure(text='Saved material details loaded automatically.')
            else:
                self.loaded_note.configure(text='This material exists from older data. Enter its type and Gurus-per-packet once to complete its inventory details.')
        else:
            self.loaded_note.configure(text='')
    def save(self):
        try:
            self.app.db.add_rhinestone_stock(self.name.get(),self.rtype.get(),self.color.get(),float(self.gurus_packet.get() or 0),float(self.packets.get() or 0),float(self.gurus.get() or 0),self.note.get()); self.app.refresh_all(); self.destroy()
        except Exception as e: messagebox.showerror('Cannot save',str(e),parent=self)

class SheetStockWindow(InventoryFormBase):
    def __init__(self, app):
        super().__init__(app,'Add Sheet Stock','720x500')
        ttk.Label(self,text='Add Sheet Stock',font=('TkDefaultFont',16,'bold')).pack(anchor='w',padx=15,pady=(15,5))
        self.name=tk.StringVar(); self.sheets=tk.StringVar(); self.lines=tk.StringVar(); self.note=tk.StringVar()
        self.field(self,'Sheet / material name',self.name)
        self.field(self,'Number of sheets added',self.sheets)
        self.field(self,'Lines in one sheet',self.lines)
        ttk.Label(self,text='Enter the number of sheets and the number of lines contained in each sheet. Example: 100 sheets × 60 lines = 6,000 lines added.',foreground=MUTED,wraplength=650).pack(anchor='w',padx=15,pady=5); self.field(self,'Note (optional)',self.note)
        b=ttk.Frame(self,padding=15); b.pack(fill='x',side='bottom'); ttk.Button(b,text='Cancel',command=self.destroy).pack(side='right'); ttk.Button(b,text='Add Stock',style='Accent.TButton',command=self.save).pack(side='right',padx=8)
    def save(self):
        try:
            self.app.db.add_sheet_stock(self.name.get(),float(self.sheets.get() or 0),float(self.lines.get() or 0),1,self.note.get()); self.app.refresh_all(); self.destroy()
        except Exception as e: messagebox.showerror('Cannot save',str(e),parent=self)

class PackingStockWindow(InventoryFormBase):
    def __init__(self, app):
        super().__init__(app,'Add Packing Stock','650x340')
        ttk.Label(self,text='Add Packing Stock',font=('TkDefaultFont',16,'bold')).pack(anchor='w',padx=15,pady=(15,5))
        self.item=tk.StringVar(value='12-Churi Dibbi'); self.qty=tk.StringVar(); self.note=tk.StringVar()
        row=ttk.Frame(self); row.pack(fill='x',pady=5,padx=15); ttk.Label(row,text='Packing item',width=24).pack(side='left'); ttk.Combobox(row,textvariable=self.item,values=['12-Churi Dibbi','Lunchbox'],state='readonly',width=22).pack(side='left')
        self.field(self,'Quantity added (pieces)',self.qty); self.field(self,'Note (optional)',self.note)
        b=ttk.Frame(self,padding=15); b.pack(fill='x',side='bottom'); ttk.Button(b,text='Cancel',command=self.destroy).pack(side='right'); ttk.Button(b,text='Add Stock',style='Accent.TButton',command=self.save).pack(side='right',padx=8)
    def save(self):
        try:
            self.app.db.add_packing_stock(self.item.get(),float(self.qty.get() or 0),1,self.note.get()); self.app.refresh_all(); self.destroy()
        except Exception as e: messagebox.showerror('Cannot save',str(e),parent=self)

class DetailEditWindow(tk.Toplevel):
    def __init__(self, app, d):
        super().__init__(app)
        self.app = app; self.d = d; self.model = dict(d['model'])
        self.title(f'Design Details - {d["name"]}'); self.geometry('1040x720'); self.minsize(900, 620)
        self.name_var = tk.StringVar(value=d['name'])
        self.sheet_var = tk.StringVar(value=str(self.model.get('sheet_material_cost_per_bangle', self.model.get('sheet_price_per_bangle', 0))))
        self.materials = []
        self.build(); self.load_materials(); self.refresh()

    def build(self):
        main = ttk.Frame(self, padding=15); main.pack(fill='both', expand=True)
        ttk.Label(main, text=f'{self.d["name"]}', font=('TkDefaultFont', 17, 'bold')).pack(anchor='w')
        ttk.Label(main, text=f'{self.d["design_type"]} • {self.d["bangle_type"]}', foreground=MUTED).pack(anchor='w', pady=(3, 8))
        readonly = ttk.Frame(main, style='Card.TFrame', padding=10); readonly.pack(fill='x')
        ttk.Label(readonly, text='Common prices used for this saved design (read-only here)', font=('TkDefaultFont', 11, 'bold'), style='Card.TLabel').pack(anchor='w')
        g = self.app.db.globals(); key = 'chaupela_toda' if self.d['bangle_type'] == 'Chaupela' else 'panali_toda'
        self.readonly_text = ttk.Label(readonly, text='', style='Card.TLabel', justify='left'); self.readonly_text.pack(anchor='w', pady=(5, 0))

        name_row = ttk.Frame(main); name_row.pack(fill='x', pady=(12, 5))
        ttk.Label(name_row, text='Design name', width=28).pack(side='left'); ttk.Entry(name_row, textvariable=self.name_var, width=32).pack(side='left')

        if self.d['design_type'] == 'Rhinestone Sheet Design':
            ttk.Label(main, text='Only design-specific editable value', font=('TkDefaultFont', 12, 'bold')).pack(anchor='w', pady=(10, 4))
            r = ttk.Frame(main); r.pack(fill='x'); ttk.Label(r, text='Material cost per bangle (₹)', width=32).pack(side='left'); ttk.Entry(r, textvariable=self.sheet_var, width=22).pack(side='left')
        else:
            ttk.Label(main, text='Only design-specific material values', font=('TkDefaultFont', 12, 'bold')).pack(anchor='w', pady=(10, 4))
            count = len(self.d.get('materials', [])); ttk.Label(main, text=f'This design currently uses {count} material(s). Edit their names/costs below.', foreground=MUTED).pack(anchor='w', pady=(0, 6))
            ttk.Label(main, text='Thekedari and Karigari are taken from Global Prices and are read-only for this design.', foreground=MUTED).pack(anchor='w', pady=(0, 6))
            header = ttk.Frame(main); header.pack(fill='x', pady=(2, 0))
            ttk.Label(header, text='Name', width=20).pack(side='left', padx=2)
            ttk.Label(header, text='Pieces / bangle', width=12).pack(side='left', padx=2)
            ttk.Label(header, text='Sample pieces', width=12).pack(side='left', padx=2)
            ttk.Label(header, text='Sample weight (g)', width=13).pack(side='left', padx=2)
            ttk.Label(header, text='Price / kg', width=12).pack(side='left', padx=2)
            ttk.Label(header, text='Calculated / Katta', width=18).pack(side='left', padx=2)
            self.mat_frame = ttk.Frame(main); self.mat_frame.pack(fill='both', expand=True)
            ttk.Button(main, text='+ Add material', command=lambda:self.add_material_row()).pack(anchor='w', pady=5)

        self.result = ttk.Label(main, text='', justify='left'); self.result.pack(anchor='w', pady=10)
        actions = ttk.Frame(main); actions.pack(fill='x'); ttk.Button(actions, text='Close', command=self.destroy).pack(side='right'); ttk.Button(actions, text='Save changes', style='Accent.TButton', command=self.save).pack(side='right', padx=8)
        common_lines = [
            f'Toda source at time of design: {money(self.model.get("source_toda_price", 0))} / Toda',
            f'Katta price stored for this design: {money(self.model.get("katta_price", 0))} / Katta',
        ]
        if self.d['design_type'] == 'Hand Made Design':
            common_lines.append(
                f'Hand Made making charges from Global Prices: Thekedari {money(self.model.get("dhekedari_cost",0))} / Katta • Karigari {money(self.model.get("karigari_per_piece",0))} / piece'
            )
            common_lines.append(
                f'Karigari applied: {money(self.model.get("karigari_cost",0))} / Katta based on material pieces used per bangle'
            )
        else:
            common_lines.append(
                f'Making {money(self.model.get("making_cost",0))}/Katta • Colouring {money(self.model.get("colouring_cost",0))}/Katta • Other {money(self.model.get("other_expenses",0))}/Katta'
            )
        if self.d['design_type'] == 'Hand Made Design':
            common_lines.append(
                f'Colouring {money(self.model.get("colouring_cost",0))}/Katta • Other {money(self.model.get("other_expenses",0))}/Katta'
            )
        common_lines.append(
            f'12-Churi packing {money(self.model.get("dibbi_packing",0))}/box • Lunchbox {money(self.model.get("lunchbox_packing",0))}/lunchbox'
        )
        self.readonly_text.configure(text='\n'.join(common_lines))

        calc = ttk.Frame(main, style='Card.TFrame', padding=10)
        calc.pack(fill='x', pady=(12, 4))
        ttk.Label(calc, text='Saved calculation breakdown', font=('TkDefaultFont', 11, 'bold'), style='Card.TLabel').pack(anchor='w')
        ttk.Label(calc, text='', style='Card.TLabel', justify='left').pack(anchor='w')
        self.breakdown_label = calc.winfo_children()[-1]
        self.update_breakdown()

    def load_materials(self):
        if self.d['design_type'] == 'Hand Made Design':
            for m in self.model.get('materials', self.d.get('materials', [])): self.add_material_row(m)

    def add_material_row(self, data=None):
        data = data or {}
        r = ttk.Frame(self.mat_frame); r.pack(fill='x', pady=3)
        name = tk.StringVar(value=str(data.get('material_name', '')))
        units = tk.StringVar(value=str(data.get('units_per_bangle', '')))
        sample_units = tk.StringVar(value=str(data.get('sample_units', 20 if data.get('weight_20_units_g') else '')))
        sample_weight = tk.StringVar(value=str(data.get('sample_weight_g', data.get('weight_20_units_g', ''))))
        pricekg = tk.StringVar(value=str(data.get('price_per_kg', data.get('price', ''))))
        cost_label=tk.StringVar(value='Cost/Katta: —')
        ttk.Entry(r, textvariable=name, width=20).pack(side='left', padx=2)
        ttk.Entry(r, textvariable=units, width=10).pack(side='left', padx=2)
        ttk.Entry(r, textvariable=sample_units, width=10).pack(side='left', padx=2)
        ttk.Entry(r, textvariable=sample_weight, width=12).pack(side='left', padx=2)
        ttk.Entry(r, textvariable=pricekg, width=12).pack(side='left', padx=2)
        ttk.Label(r, textvariable=cost_label, width=18).pack(side='left', padx=2)
        ttk.Button(r, text='Load saved', command=lambda: self.load_saved_measurement(name, sample_units, sample_weight, pricekg)).pack(side='left', padx=2)
        ttk.Button(r, text='Remove', command=lambda:self.remove_material(r)).pack(side='left', padx=4)
        row={'frame':r,'name':name,'units':units,'sample_units':sample_units,'sample_weight':sample_weight,'pricekg':pricekg,'cost_label':cost_label}; self.materials.append(row)
        def update(*_):
            try:
                c=calc_weighted_material_cost(float(units.get() or 0),float(sample_units.get() or 0),float(sample_weight.get() or 0),float(pricekg.get() or 0))
                cost_label.set(f'Cost/Katta: {money(c["derived_cost"])}')
            except Exception:
                # Preserve a readable fallback for pre-v1.6 legacy rows until converted.
                legacy=float(data.get('derived_cost',0)) if data and data.get('derived_cost') is not None else 0.0
                cost_label.set(f'Legacy: {money(legacy)} / Katta' if legacy and not units.get() else 'Cost/Katta: —')
            self.refresh()
        for v in (name,units,sample_units,sample_weight,pricekg): v.trace_add('write', update)
        update()

    def load_saved_measurement(self, name_var, sample_units_var, sample_weight_var, pricekg_var):
        saved = self.app.db.get_material_measurement(name_var.get().strip())
        if not saved:
            messagebox.showinfo('No saved measurement', 'No saved measurement was found for this material name.', parent=self)
            return
        sample_units_var.set(str(saved['sample_units']))
        sample_weight_var.set(str(saved['sample_weight_g']))
        pricekg_var.set(str(saved['price_per_kg']))

    def remove_material(self, row):
        self.materials = [x for x in self.materials if x['frame'] is not row]; row.destroy(); self.refresh()

    def make_model(self):
        m = dict(self.model); m['name'] = self.name_var.get().strip()
        if not m['name']: raise ValueError('Design name cannot be empty.')
        if self.d['design_type'] == 'Rhinestone Sheet Design':
            value = float(self.sheet_var.get() or 0)
            if value < 0: raise ValueError('Material cost per bangle cannot be negative.')
            m['sheet_material_cost_per_bangle'] = value; m['sheet_price_per_bangle'] = value
            # Katta/common global values remain fixed to this saved design unless explicitly changed by global update.
        else:
            mats = []
            total_units_per_bangle = 0.0
            for idx, r in enumerate(self.materials, 1):
                name = r['name'].get().strip()
                if not name: raise ValueError(f'Enter a material name for Material {idx}.')
                try:
                    units=float(r['units'].get() or 0); sample_units=float(r['sample_units'].get() or 0); sample_weight=float(r['sample_weight'].get() or 0); pricekg=float(r['pricekg'].get() or 0)
                    calc=calc_weighted_material_cost(units,sample_units,sample_weight,pricekg)
                except Exception as e:
                    # Legacy rows can be viewed but must be converted before editing/saving.
                    raise ValueError(f'Enter valid weighted material details for Material {idx}: {e}')
                total_units_per_bangle += units
                existing_source = r.get('material_price_source') if isinstance(r, dict) else None
                if existing_source is None:
                    saved = self.app.db.get_material_measurement(name)
                    existing_source = 'global_material' if saved and abs(float(saved['price_per_kg'])-pricekg)<1e-9 and abs(float(saved['sample_units'])-sample_units)<1e-9 and abs(float(saved['sample_weight_g'])-sample_weight)<1e-9 else 'design_specific'
                mats.append({'material_name':name,'material_price_source':existing_source,'cost_method':'Weighted by measured sample','units_per_bangle':units,'sample_units':sample_units,'sample_weight_g':sample_weight,'weight_20_units_g':sample_weight,'price_per_kg':pricekg,'weight_per_unit_g':calc['weight_per_unit_g'],'weight_per_bangle_g':calc['weight_per_bangle_g'],'kg_per_bangle':calc['kg_per_bangle'],'cost_per_bangle':calc['cost_per_bangle'],'price':pricekg,'usage':units,'derived_cost':calc['derived_cost']})
            m['materials']=mats
            g=self.app.db.globals()
            m['dhekedari_cost']=float(g['dhekedari_cost']['value'])
            m['karigari_per_piece']=float(g['karigari_per_piece']['value'])
            m['karigari_cost']=total_units_per_bangle*m['karigari_per_piece']*BANGLES_PER_KATTA
            for mat in mats:
                if mat.get('material_price_source') == 'global_material':
                    self.app.db.save_material_measurement(mat['material_name'], mat['sample_units'], mat['sample_weight_g'], mat['price_per_kg'])
        return recalc_model(m)

    def update_breakdown(self):
        m = dict(self.model)
        try:
            m = recalc_model(m)
        except Exception:
            return
        lines = [
            f'Katta price: {money(m.get("katta_price",0))}',
        ]
        if self.d['design_type'] == 'Rhinestone Sheet Design':
            per_bangle = float(m.get('sheet_material_cost_per_bangle', m.get('sheet_price_per_bangle', 0)))
            lines.append(f'Material: {money(per_bangle)} per bangle × {BANGLES_PER_KATTA} bangles = {money(m.get("sheet_material_total",0))} / Katta')
        else:
            lines.append(f'Materials total: {money(m.get("material_total",0))} / Katta')
            for mat in m.get('materials', []):
                lines.append(f'  • {mat["material_name"]}: {money(mat.get("derived_cost",0))} / Katta (₹{money(mat.get("price_per_kg",0))}/kg)')
        if self.d['design_type'] == 'Hand Made Design':
            lines.extend([
                f'Dhekedari: {money(m.get("dhekedari_cost",0))} / Katta',
                f'Karigari: {money(m.get("karigari_cost",0))} / Katta',
            ])
        if self.d['design_type'] != 'Hand Made Design':
            lines.append(f'Making / designing: {money(m.get("making_cost",0))}')
        lines.extend([
            f'Colouring: {money(m.get("colouring_cost",0))}',
            f'Other expenses: {money(m.get("other_expenses",0))}',
            f'Manufacturing price / Katta: {money(m.get("manufacturing_cost",0))}',
            f'Katta 15% Profit: {money(m.get("katta_profit",0))} → Selling: {money(m.get("katta_selling_price",0))}',
            '',
            f'12-Churi ({CHURI_BOXES_PER_KATTA} boxes/Katta): Manufacturing {money(m.get("churi_manufacturing_price",0))} + 15% {money(m.get("churi_profit",0))} = Selling {money(m.get("churi_selling_price",0))}',
            f'Lunchbox ({LUNCHBOX_PACKETS} × 12-Churi): [{money(m.get("churi_manufacturing_price",0))} − {money(m.get("dibbi_packing",0))}] × {LUNCHBOX_PACKETS} + {money(m.get("lunchbox_packing",0))} packing = Manufacturing {money(m.get("lunchbox_manufacturing_price",0))}',
            f'Lunchbox 15% Profit: {money(m.get("lunchbox_profit",0))} → Selling: {money(m.get("lunchbox_selling_price",0))}',
        ])
        self.breakdown_label.configure(text='\n'.join(lines))

    def refresh(self):
        try:
            m = self.make_model(); self.update_breakdown(); self.result.configure(text=(
                f'Katta — Manufacturing {money(m["manufacturing_cost"])} • 15% Profit {money(m["katta_profit"])} • Selling {money(m["katta_selling_price"])}\n'
                f'12-Churi — Manufacturing {money(m["churi_manufacturing_price"])} • 15% Profit {money(m["churi_profit"])} • Selling {money(m["churi_selling_price"])}\n'
                f'Lunchbox ({LUNCHBOX_PACKETS} × 12-Churi) — Manufacturing {money(m["lunchbox_manufacturing_price"])} • 15% Profit {money(m["lunchbox_profit"])} • Selling {money(m["lunchbox_selling_price"])}'
            ))
        except Exception as e:
            self.result.configure(text=f'Calculation incomplete: {e}')

    def save(self):
        try:
            m = self.make_model(); self.app.db.save_design(m, self.d['id']); self.app.refresh_all(); messagebox.showinfo('Saved', 'Only design-specific price/material changes were saved and recorded in Price History.', parent=self); self.destroy()
        except sqlite3.IntegrityError:
            messagebox.showerror('Duplicate name', 'Another design already uses this name.', parent=self)
        except Exception as e:
            messagebox.showerror('Save failed', str(e), parent=self)


class SheetMaterialPriceWindow(tk.Toplevel):
    def __init__(self, app, design, old_price):
        super().__init__(app); self.app=app; self.design=design; self.old=float(old_price)
        self.title(f'Change Sheet Material Cost - {design["name"]}'); self.geometry('620x300'); self.transient(app)
        ttk.Label(self,text=f'Change Sheet Material Cost: {design["name"]}',font=('TkDefaultFont',16,'bold')).pack(anchor='w',padx=15,pady=(15,5))
        ttk.Label(self,text='This value is the material cost per bangle used by this Sheet Design.',foreground=MUTED,wraplength=560).pack(anchor='w',padx=15,pady=5)
        row=ttk.Frame(self); row.pack(fill='x',padx=15,pady=14)
        ttk.Label(row,text='Current cost / bangle',width=24).pack(side='left'); ttk.Label(row,text=money(self.old),font=('TkDefaultFont',11,'bold')).pack(side='left')
        ttk.Label(row,text='  New cost / bangle',width=20).pack(side='left',padx=(15,0)); self.new_var=tk.StringVar(value=f'{self.old:.2f}'); ttk.Entry(row,textvariable=self.new_var,width=18).pack(side='left')
        ttk.Label(self,text='Saved design prices will be recalculated only after you confirm.',foreground=MUTED).pack(anchor='w',padx=15,pady=5)
        b=ttk.Frame(self,padding=15); b.pack(fill='x',side='bottom'); ttk.Button(b,text='Cancel',command=self.destroy).pack(side='right'); ttk.Button(b,text='Update Design',style='Accent.TButton',command=self.apply).pack(side='right',padx=8)
    def apply(self):
        try: new=float(self.new_var.get() or 0)
        except Exception: messagebox.showerror('Invalid value','Enter a valid non-negative cost.',parent=self); return
        if new < 0: messagebox.showerror('Invalid value','Cost cannot be negative.',parent=self); return
        if abs(new-self.old)<1e-9: messagebox.showinfo('No change','The cost has not changed.',parent=self); return
        if not messagebox.askyesno('Confirm update',f'Update {self.design["name"]} material cost from {money(self.old)} to {money(new)} per bangle and recalculate all prices?',parent=self): return
        try:
            m=dict(self.design['model']); m['name']=self.design['name']; m['sheet_material_cost_per_bangle']=new; m['sheet_price_per_bangle']=new
            self.app.db.save_design(m,self.design['id'])
            self.app.refresh_all(); self.destroy()
            messagebox.showinfo('Update complete',f'{self.design["name"]} was recalculated successfully.',parent=self.app)
        except Exception as e:
            messagebox.showerror('Update failed',str(e),parent=self)


class MaterialPriceReviewWindow(tk.Toplevel):
    def __init__(self, app, material_name, old_price):
        super().__init__(app); self.app=app; self.material_name=material_name; self.old=old_price
        self.title(f'Change Material Price - {material_name}'); self.geometry('920x560'); self.transient(app)
        ttk.Label(self,text=f'Change price: {material_name}',font=('TkDefaultFont',17,'bold')).pack(anchor='w',padx=15,pady=(15,4))
        row=ttk.Frame(self); row.pack(fill='x',padx=15,pady=10)
        ttk.Label(row,text='Current price / kg',width=22).pack(side='left'); ttk.Label(row,text=money(old_price),font=('TkDefaultFont',11,'bold')).pack(side='left')
        ttk.Label(row,text='  New price / kg',width=18).pack(side='left',padx=(20,0)); self.new_var=tk.StringVar(value=f'{old_price:.2f}'); ttk.Entry(row,textvariable=self.new_var,width=18).pack(side='left')
        self.tree=ttk.Treeview(self,columns=('design','field','old','new'),show='headings')
        for c,h,w in [('design','Design',330),('field','Material',200),('old','Old cost / Katta',160),('new','New cost / Katta',160)]: self.tree.heading(c,text=h); self.tree.column(c,width=w)
        self.tree.pack(fill='both',expand=True,padx=15,pady=8)
        ttk.Label(self,text='Only designs whose material price is linked to the saved material are listed. A design-specific material price is protected.',foreground=MUTED,wraplength=850).pack(anchor='w',padx=15,pady=5)
        b=ttk.Frame(self,padding=15); b.pack(fill='x'); ttk.Button(b,text='Cancel',command=self.destroy).pack(side='right'); ttk.Button(b,text='Review Changes',style='Accent.TButton',command=self.review).pack(side='right',padx=8)

    def review(self):
        try: new=float(self.new_var.get() or 0)
        except Exception: messagebox.showerror('Invalid value','Enter a valid non-negative price.',parent=self); return
        if new<0: messagebox.showerror('Invalid value','Price cannot be negative.',parent=self); return
        if abs(new-self.old)<1e-9: messagebox.showinfo('No change','The price has not changed.',parent=self); return
        rows=self.app.db.affected_by_material_price_change(self.material_name,new)
        for i in self.tree.get_children(): self.tree.delete(i)
        for d,m,display_name,old_price,new_price,old_cost,calc in rows:
            self.tree.insert('', 'end', values=(d['name'],display_name,money(old_cost),money(calc['derived_cost'])))
        MaterialApplyPriceWindow(self.app,self,self.material_name,self.old,new,rows)

class MaterialApplyPriceWindow(tk.Toplevel):
    def __init__(self, app, parent, name, old, new, rows):
        super().__init__(app); self.app=app; self.parent_window=parent; self.name=name; self.old=old; self.new=new; self.rows=rows
        self.title('Confirm Material Price Update'); self.geometry('720x360'); self.transient(app)
        ttk.Label(self,text='Confirm material price update',font=('TkDefaultFont',16,'bold')).pack(anchor='w',padx=15,pady=(15,4))
        ttk.Label(self,text=f'{name}: {money(old)}/kg → {money(new)}/kg\nAffected designs: {len(set(r[0]["id"] for r in rows))}',justify='left').pack(anchor='w',padx=15,pady=10)
        ttk.Label(self,text='No saved design is changed until you press Update All. Design-specific material prices remain protected.',foreground=MUTED,wraplength=650).pack(anchor='w',padx=15,pady=8)
        b=ttk.Frame(self,padding=15); b.pack(fill='x',side='bottom'); ttk.Button(b,text='Cancel',command=self.destroy).pack(side='right'); ttk.Button(b,text='Update All',style='Accent.TButton',command=self.apply).pack(side='right',padx=8)
    def apply(self):
        if not messagebox.askyesno('Confirm update','Update the saved material price and recalculate all listed designs?',parent=self): return
        try:
            self.app.db.apply_material_price_update(self.name,self.new); self.app.refresh_all(); self.parent_window.destroy(); self.destroy(); messagebox.showinfo('Update complete',f'{len(set(r[0]["id"] for r in self.rows))} saved design(s) updated.',parent=self.app)
        except Exception as e: messagebox.showerror('Update failed',str(e),parent=self)

class GlobalReviewWindow(tk.Toplevel):
    def __init__(self, app, key, old, new, rows):
        super().__init__(app); self.app=app; self.key=key; self.old=old; self.new=new; self.rows=rows; self.title('Review Global Price Change'); self.geometry('850x520')
        ttk.Label(self, text='Review Changes', font=('TkDefaultFont',17,'bold')).pack(anchor='w',padx=15,pady=(15,4))
        ttk.Label(self, text=f'{app.db.globals()[key]["label"]}\nOld: {money(old)}    New: {money(new)}', justify='left').pack(anchor='w',padx=15,pady=(0,10))
        tree=ttk.Treeview(self,columns=('design','field','old','new'),show='headings')
        for c,h,w in [('design','Design',330),('field','Changed field',190),('old','Old',120),('new','New',120)]: tree.heading(c,text=h); tree.column(c,width=w)
        tree.pack(fill='both',expand=True,padx=15,pady=5)
        for d,m,f,o,n in rows: tree.insert('', 'end',values=(d['name'],f,money(o),money(n)))
        if key in ('chaupela_toda','panali_toda'):
            note='Only designs whose Katta price came from the global Toda value are listed. Manual Katta values are protected.'
        else:
            note='Only designs still using this common global value are listed. Design-specific overrides are protected.'
        ttk.Label(self, text=note, foreground=MUTED, wraplength=790).pack(anchor='w',padx=15,pady=5)
        b=ttk.Frame(self,padding=15); b.pack(fill='x'); ttk.Button(b,text='Cancel',command=self.destroy).pack(side='right'); ttk.Button(b,text='Update All',style='Accent.TButton',command=self.apply).pack(side='right',padx=8)

    def apply(self):
        if not messagebox.askyesno('Confirm update', 'Apply this global price and recalculate the listed saved designs?', parent=self): return
        try:
            self.app.db.apply_global_update(self.key, self.new); self.app.refresh_all(); messagebox.showinfo('Update complete', f'{len(self.rows)} saved design(s) updated.', parent=self); self.destroy()
        except Exception as e: messagebox.showerror('Update failed', str(e), parent=self)


class GlobalBatchReviewWindow(tk.Toplevel):
    def __init__(self, app, changes):
        super().__init__(app); self.app=app; self.changes=changes; self.title('Review All Global Price Changes'); self.geometry('920x560')
        ttk.Label(self,text='Review Global Price Changes',font=('TkDefaultFont',17,'bold')).pack(anchor='w',padx=15,pady=(15,4))
        ttk.Label(self,text='No saved design is changed until Update All. Manual design-specific values are protected.',wraplength=820).pack(anchor='w',padx=15,pady=(0,12))
        tree=ttk.Treeview(self,columns=('price','old','new','affected'),show='headings')
        for c,h,w in [('price','Global price',330),('old','Old',140),('new','New',140),('affected','Affected designs',160)]: tree.heading(c,text=h); tree.column(c,width=w)
        tree.pack(fill='both',expand=True,padx=15,pady=5)
        for k,old,new in changes:
            rows=app.db.affected_by_global_change(k,new)
            tree.insert('', 'end',values=(app.db.globals()[k]['label'],money(old),money(new),len(rows)))
        b=ttk.Frame(self,padding=15); b.pack(fill='x'); ttk.Button(b,text='Cancel',command=self.destroy).pack(side='right'); ttk.Button(b,text='Update All',style='Accent.TButton',command=self.apply).pack(side='right',padx=8)

    def apply(self):
        if not messagebox.askyesno('Confirm update','Apply all reviewed global price changes and recalculate eligible saved designs?',parent=self): return
        try:
            for k,_old,new in self.changes: self.app.db.apply_global_update(k,new)
            self.app.refresh_all(); messagebox.showinfo('Update complete','All reviewed global changes were applied safely.',parent=self); self.destroy()
        except Exception as e: messagebox.showerror('Update failed',str(e),parent=self)


if __name__ == '__main__':
    try:
        App().mainloop()
    except Exception:
        traceback.print_exc()
        raise
