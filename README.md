# Spice Route POS

Order and billing app for restaurant chains — counter (QSR) and table service — set up for client **Karak Chaa**.

**Live app:** https://soumit0718.github.io/spice-route-pos/

## v1.1 — owner and outlet logins, cloud sync
- **Owner login** (email + password): dashboard across all outlets, add/edit outlets, register devices with one-time pairing codes, deactivate lost devices, one central menu, sales reports with CSV export, cancel bills, business rules (discount limit, manager cancellations).
- **Outlet login** (manager PIN on a registered device): counter billing, tables, KOTs, day-end report.
- **Offline first:** bills save on the device instantly and upload to Supabase in the background. Works without internet after the first login.
- GST bill numbers per outlet and financial year (`CODE/YYYY/00001`), CGST + SGST.

## Backend
Supabase (Postgres) — run `supabase/schema.sql` in the SQL Editor (safe to re-run).
Security: row level security per owner; devices only use `device_*` functions with a secret device token; PINs stored as bcrypt hashes.
