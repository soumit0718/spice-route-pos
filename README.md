# Spice Route POS

Order and billing app for restaurants — counter (QSR) and table service — set up for client **Karak Chaa**.

**Live app:** https://soumit0718.github.io/spice-route-pos/

## v1.0 features
- Counter billing with tokens, discounts, cash / UPI / card, bill + KOT printing (80 mm)
- Table service: floor plan with status colours, re-order KOTs, bills, bookings
- GST invoices: unique bill numbers per outlet and financial year (PREFIX/YYYY/00001), CGST + SGST
- Menu manager: add, edit, hide or delete items; export / import menu JSON to copy it across outlets
- Reports: day-end report, payment split, top items, cancelled bills; CSV export
- Manager PIN for menu, settings and cancellations (default `1234` — change it on first use)
- Works offline after the first visit; can be installed to the home screen (Chrome → Install app)
- Backup / restore of all data on the device

## Notes
- Data is stored in the browser on each device. Download a backup daily.
- Printing uses the browser print dialog; set up the thermal printer's print service on the tablet.
