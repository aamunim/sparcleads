# Admission Tracker: screen mockups

Mockups of every screen in the spec, for review before any app code is written.

- **Printable book:** [`Admission-Tracker-Mockups-A4.pdf`](Admission-Tracker-Mockups-A4.pdf): 169 screens, 91 A4 pages, with a numbered contents list. Give corrections by screen number (for example `#42`).
- **Browsable site with a corrections box on every screen:** https://claude.ai/artifact/MYevmHYeA5YCLv2fv7NHwP (private until shared). Corrections written there are shared with everyone who opens the page and Claude reads them.
- **Same site, offline copy:** [`site/`](site/). Serve the folder (for example `python3 -m http.server`) and open `index.html`; corrections there stay in that browser only.
- **Live canvas (private until shared):** https://claude.ai/artifact/JxYB8YMowV4Kdb47V389nf
- **Spec these follow:** [`../spec/Admission-Tracker-SPEC.md`](../spec/Admission-Tracker-SPEC.md)

| Part | Screens |
|---|---|
| App (Android) | 79 |
| Onboarding wizard and Settings | 59 |
| Public pages for applicants | 15 |
| Platform console (web) | 16 |

Sample data only: names, institutions and phone numbers are made up. Phone numbers use the reserved fake range `0130000xxxx`.

## Folders

- `source/`: the canvas files. `canvas.json` is the index (pages, positions, titles). Each `*.dc.html` is one artboard. `Screen.dc.html` is the shared template the grouped artboards (`G*.dc.html`, `PExtra.dc.html`) use.
- `tools/`: what produced the PDF.
  - `support.js`: a small offline renderer for the `.dc.html` format (holes, `sc-for`, `sc-if`, `dc-import`).
  - `capture.js`: opens every artboard in Chromium (Playwright) and saves one image per screen plus `manifest.json`.
  - `pdf.js`: prints the assembled `book.html` to `Admission-Tracker-Mockups-A4.pdf`.
  - `prerender.js`: renders every screen to a standalone HTML file for `site/screens/` and writes `site/screens.json` (same numbering as the PDF).
  - `link.js`: makes the site clickable: maps buttons, rows, tabs, menus and back arrows on each screen to the screen they lead to (`data-goto`).

## Rebuilding the PDF

1. Copy `source/*` and `tools/support.js` into one folder and serve it on port 8765 (for example `python3 -m http.server 8765`).
2. Run `node tools/capture.js <that folder> <images folder>`.
3. Lay the images out in an HTML page (two screens per A4 page, contents list from `manifest.json`) saved as `book.html`, then run `node tools/pdf.js` in that folder.
