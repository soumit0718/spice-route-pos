# Spice Route POS

Order and billing app for restaurant chains — counter (QSR) and table service — set up for client **Karak Chaa**.

**Live app:** https://soumit0718.github.io/spice-route-pos/

## Environments (v1.3)
| | App link | Supabase project |
|---|---|---|
| **Production** (stores use this) | https://soumit0718.github.io/spice-route-pos/ | `gsflsotnedbfnepsgxpp` (org: Spice Route Production) |
| **Test** (developers only, yellow TEST strip) | https://soumit0718.github.io/spice-route-pos/test/ | `ymemrbmxpjhxwgcknmip` |

Both links serve the same `index.html`; the app picks the database from the link. Device data for each environment is stored separately.
Release flow: change → copy to `test/` and check against the test database → copy to the root for production. Run `supabase/schema.sql` on **both** projects whenever it changes.

## v1.2 — error handling and support
- Every server call has a time limit (15–25 s); a stuck sync or action is reset automatically.
- Warnings on the store screen: rejected bills, bills not synced for 2 hours, wrong device clock, storage problems, and a safe "Something went wrong — Reload app" banner for unexpected errors.
- Devices log network, sync, storage, print, crash and freeze problems, upload them with each sync, and report their health (version, bills waiting, rejected, last problem).
- A bill the server can't save is set aside and logged; the rest keep syncing.
- Admin **Support** page: device health and a 7-day problem log with details. Logs are kept 90 days in `app_logs`.
- Store **Today** page: support info, Sync now, Retry rejected bills, Copy support info, Reload app.
- Devices keep only 3 days of synced bills; unsynced bills are never deleted.
- Expired admin logins return to the login screen.

## v1.1 — owner and outlet logins, cloud sync
- **Admin login** (email + password): dashboard across all stores, add/edit stores, register devices with one-time pairing codes, deactivate lost devices, one central menu, sales reports with CSV export, cancel bills, business rules (discount limit, manager cancellations).
- **Store login** (manager PIN on a registered device): counter billing, tables, KOTs, day-end report.
- **Offline first:** bills save on the device instantly and upload to Supabase in the background. Works without internet after the first login.
- GST bill numbers per outlet and financial year (`CODE/YYYY/00001`), CGST + SGST.

## Backend
Supabase (Postgres) — run `supabase/schema.sql` in the SQL Editor (safe to re-run).
Security: row level security per owner; devices only use `device_*` functions with a secret device token; PINs stored as bcrypt hashes.
