# Glass Bangle Manager v2.5.2

## Inventory addition phase
- This release records inventory additions only. Usage, consumption, designer issue, and stock deduction are intentionally not exposed yet.
- Raw bangle colouring is now a **two-step entry**:
  1. Save the total purchased Toda **size-wise**.
  2. Open the saved batch and enter the colour list with Toda for each **size + colour** combination.
- Main sizes are 2-2, 2-4, 2-6, 2-8; any other size can be entered when needed.
- Colour allocation is entered colour-first: each colour is one row and every saved bangle size is a column (for example Red → 2-8, 2-6, 2-4, 2-2).
- Blank cells mean that colour is not used for that size.
- The Toda total for each size must exactly equal the Toda purchased for that size.
- Step 1 starts with 2-8, 2-6, 2-4, 2-2 and provides Add size for custom sizes.
- The same colour can be used across multiple sizes, but is entered only once as a row.
- Coloured bangles are received after physical counting, but the user enters the resulting **Katta count**, not an individual bangle count. The software internally converts 1 Katta = 164 bangles for storage arithmetic.
- 1 Toda = 74.5 ganda = 298 bangles.
- Rhinestones are tracked in Gurus. Each material stores its own **Gurus per packet** value.
- Rhinestone type must be one of **LCT, Shadow, White, Colored**. Colored requires a colour name.
- 1 Guru = 144 Rhinestones.
- Sheet stock is tracked in Lines. The user enters sheets and lines per sheet.
- Packing stock is tracked as pieces for 12-Churi Dibbi and Lunchbox.
- Ordinary hand-made decorating materials such as figures and metal balls are not warehouse inventory; they remain spot-purchased for production.

## Pricing model retained
- New Design uses Katta, never Toda, as the design price input.
- 1 Katta = 41 ganda = 164 bangles.
- Selling price is manufacturing price + 15% markup.
- Hand Made making charge = Thekedari + Karigari only.
- Lunchbox = 6 × (12-Churi price − ₹3 dibbi packing) + ₹22 lunchbox packing.

## Install
`sudo apt install ./glass-bangle-manager_2.5.2_all.deb`

## v2.5.2 repair
- Repairs databases marked schema v15 that are missing the coloring_batch_allocations table.
- No saved data is deleted; the migration creates the missing table and indexes idempotently.
- Schema version is now 16.

