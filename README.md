# Glass Bangle Workshop Manager

The project contains the original desktop app and a responsive web client. The web client is intended for phones and desktop browsers and uses Supabase Auth and Postgres so everyone in the workshop sees the same designs, rates, and inventory.

## Start the web app

1. Create a Supabase project (or use the workshop project already selected for this app).
2. The connected workshop Supabase project already has the migrations in [`supabase/migrations`](supabase/migrations) applied. For another project, apply the migration files in timestamp order.
3. In Supabase Authentication settings, enable email/password sign-in. For a private workshop, turn off public sign-ups after the owner has created their account and added the staff accounts.
4. `web-app/.env` is configured for the connected Supabase project. For another project, copy `web-app/.env.example` to `web-app/.env` and fill in that project's URL and publishable key. Do not put a service-role key in the browser app.
5. From `web-app`, install the dependencies with `npm install`, then start the local web app with `npm run dev`.
6. Open the local address shown by Vite. Create the owner account; the first signed-in account can claim the workshop. Other people create accounts and are added by the owner.

For production, deploy the `web-app` directory to a static hosting service such as Vercel or Netlify and set the same two `VITE_` environment variables there. Add the deployed site URL to Supabase Auth's allowed redirect URLs. The app is responsive and can be installed to a phone home screen by the browser.

## Current web features

- Email/password sign-in and first-owner workshop setup.
- Responsive overview, design costing and saved-design management.
- Shared global prices with a price-change history.
- Stock purchases for rhinestones, sheets, and packing, with stock totals and activity.
- Workshop access enforced by Supabase row-level security.

Coloring batch management, colored-bangle receipts, material sample maintenance, backup/restore, and SQLite-to-Supabase import are not part of this first web client yet. The desktop app continues to use its local SQLite database until data is imported or entered into the shared system.

The original desktop application is in [`glass-bangle-manager-2.6.1-source`](glass-bangle-manager-2.6.1-source/README.md).
