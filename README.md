# Glass Bangle Workshop Manager

The project contains the original desktop app and a responsive web client. The web client is intended for phones and desktop browsers and uses Supabase Auth and Postgres so everyone in the workshop sees the same designs, rates, and inventory.

## Start the web app

1. Create a Supabase project (or use the workshop project already selected for this app).
2. Apply the migrations in [`supabase/migrations`](supabase/migrations) in timestamp order. With the Supabase CLI linked to the project, `supabase db push` applies any that are new.
3. In Supabase Authentication settings, enable email/password sign-in. For a private workshop, turn off public sign-ups after the owner has created their account and added the staff accounts.
4. `web-app/.env` is configured for the connected Supabase project. For another project, copy `web-app/.env.example` to `web-app/.env` and fill in that project's URL and publishable key. Do not put a service-role key in the browser app.
5. From `web-app`, install the dependencies with `npm install`, then start the local web app with `npm run dev`.
6. Open the local address shown by Vite. Create the owner account; the first signed-in account can claim the workshop. Other people create accounts and are added by the owner.

For production, deploy the `web-app` directory to a static hosting service such as Vercel or Netlify and set the same two `VITE_` environment variables there. Add the deployed site URL to Supabase Auth's allowed redirect URLs. The app is responsive and can be installed to a phone home screen by the browser.

## How the workshop flows through the app

**Production (up to Katta)** runs separately from customer orders. A stock batch records the Toda bought by size and color, the coloring parcha (partial parchas and partial returns are allowed), colored Churi received, and the conversion to Katta with its wear and tear. Pre-colored bangle types skip the two coloring stages. When the batch is converted, **Add to inventory** puts the Katta into **Katta stock**, kept per bangle type + size + color.

**Customers & orders.** Each order belongs to a customer and can mix designs:

- **12-Churi Dibbi**: 12 bangles of one design, size and color.
- **Lunchbox**: 6 dibbis (72 bangles) of one design; colors and sizes can mix.
- **Set**: 12 bangles of one size; designs and colors can mix.

An order moves through **Needs Katta → Katta ready → With karigar → Finished → Delivered**:

1. **Take Katta from stock**: the matching type, size and color comes out of Katta stock. 1 Katta is planned to give 160 designed bangles.
2. **Send to karigar**: Katta and design material (sheets, or hand-made material from stock) are handed over. The karigar's rates are fixed at this point.
3. **Receive from karigar**: enter designed bangles, broken bangles and any unworked Katta handed back. Unworked Katta returns to Katta ready for the same order.
4. **Deliver**: Dibbis are delivered by row. A Lunchbox or Set is delivered only as a complete package.

Each order shows what was quoted, what has been delivered, the estimated cost and the cost so far, what has been paid, and what is still due. The latest step for each color can be undone from the order history.

**Karigar settlement** happens on every return:

| | Sheet design | Hand-made design |
|---|---|---|
| Labour | designed bangles ÷ 164 × *Karigari per Katta (Sheet design)* | designed bangles × articles per bangle × *Karigari per article* (₹0.02) |
| Thekedari | — | designed bangles ÷ 164 × *Thekedari per Katta*, paid to the head karigar |
| Breakage | bangles broken beyond the allowance (4 per 164 processed) × cost of one colored bangle | same |
| Material | every sheet line not returned and not used on a designed bangle is deducted at cost | never deducted; leftovers are returned to stock |

The rates and the breakage allowance are on the **Global prices** page. Labour is paid only on designed bangles. The cost of a colored bangle is (Toda price × 41 ÷ 74.5 + coloring per Katta) ÷ 164.

**Units.** 1 Toda = 74.5 Ganda = 298 bangles. 1 Katta = 41 Ganda = 164 bangles. 1 Ganda = 4 bangles. 1 Dibbi = 12, 1 Lunchbox = 72, 1 Set = 12. 1 Guru = 144 rhinestones.

Also in the web app: design costing (karigari follows the same rates the karigar is paid with), saved designs, design material stock, rhinestone/sheet/packing stock, bangle types, staff access, and price history. Workshop access is enforced by Supabase row-level security.

Backup/restore and SQLite-to-Supabase import are not part of the web client. The desktop app keeps its own local SQLite database.

The original desktop application is in [`glass-bangle-manager-2.6.1-source`](glass-bangle-manager-2.6.1-source/README.md).
