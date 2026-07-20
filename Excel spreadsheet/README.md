# IAPWS Steam Table Lookup — Excel/VBA

A single-worksheet Excel equivalent of the
[`IAPWSSteamTableLookup`](../../IAPWSSteamTableLookup) WinForms tool. VBA
macros call `IAPWSDLLLibrary.dll` directly (via `Declare PtrSafe`, VBA's
P/Invoke equivalent) — no compiler, no .NET runtime, no Visual Studio needed
on the machine that runs it.

## Requirements

- **64-bit Excel.** `IAPWSDLLLibrary.dll` is x64-only (no 32-bit build
  exists) — 32-bit Office cannot load it, and the `Declare PtrSafe`
  statements will fail on open.
- **Macros must be enabled.** This is a macro-enabled workbook (`.xlsm`)
  containing unsigned VBA code. Excel will show its default "Enable
  Content" / "Enable Macros" security prompt on open — accept it, or none
  of the calculations will run. (This is separate from, and does not
  require, the "Trust access to the VBA project object model" setting —
  that setting only matters for *writing* VBA code programmatically, not
  for a user simply running macros that are already in the file.)
- **Keep `IAPWSDLLLibrary.dll` next to the `.xlsm`.** The workbook's
  `Workbook_Open` macro points the DLL search path at its own folder
  (`SetDllDirectory(ThisWorkbook.Path)`) so the bare `IAPWSDLLLibrary.dll`
  name in the `Declare` statements resolves correctly. Moving the
  spreadsheet without the DLL will break every calculation.

## Files

| File | Purpose |
|---|---|
| `IAPWS_Steam_Table_Lookup.xlsm` | The workbook — one worksheet ("Steam Lookup"), two buttons: **Calculate** and **Clear Inputs & Outputs** |
| `IAPWSDLLLibrary.dll` | Copy of the Release build — must stay in this folder |

## A note on cell references in this document

Deliberately, nothing below cites a specific cell address (`C11`, row `22`,
etc.). The workbook's own VBA code doesn't either — every cell it touches
is reached through a **Named Range** (open Excel's Name Manager,
`Formulas` → `Name Manager`, to see the full list: `ModeCell`,
`PressureCell`, `TemperatureCell`, `QualityCell`, `StatusCell`, and so on).
This is the direct result of a real bug: an earlier version hardcoded
literal addresses, and they silently broke the first time rows got
inserted above them (Excel doesn't move a plain address string the way it
moves a real named reference). If you ever insert or delete rows on this
sheet, the named ranges — and this document, since it refers to things by
name — stay correct; only literal addresses would go stale again.

## Usage

1. Open the workbook and enable macros when prompted.
2. Set the **Mode** dropdown: `Pressure`, `Temperature`, or `Mixture`.
   Changing it immediately does two things, before you even click
   Calculate:
   - Yellow-highlights whichever input cell(s) that mode actually uses
     (just Pressure; just Temperature; or Pressure **and** Quality for
     Mixture) — the other input cell(s) lose their highlight.
   - Clears out whichever input cell(s) don't belong to the new mode, so a
     leftover value from a previous lookup can't be mistaken for a current
     one.
3. Fill in the highlighted input cell(s):
   - **Pressure** mode — Pressure, in psig.
   - **Temperature** mode — Temperature, in deg F.
   - **Mixture** mode — Pressure (psig) **and** Quality `x`. The "Two-Phase
     Mixture Results" section only appears in this mode — it hides/shows
     automatically the moment you change the Mode dropdown.

   Typing directly into an input cell (without touching the Mode dropdown
   first) also clears whichever *other* cell doesn't belong alongside it —
   e.g. typing a Temperature clears both Pressure and Quality, but typing a
   Pressure only clears Temperature and leaves Quality alone, since
   Mixture mode needs Pressure and Quality together.
4. Click **Calculate**.
5. Read the **Status** cell first:
   - **Green** — calculated successfully.
   - **Amber** — a warning was issued (currently only for quality `x`
     outside 0–1) but the calculation still ran.
   - **Red** — an error; no results were (re)computed this click.
6. Results appear in the saturation-state cells, the liquid/vapor property
   grid (specific volume, enthalpy, internal energy, entropy, Cp, Cv,
   speed of sound, viscosity, thermal conductivity), latent heat and
   surface tension, and — in Mixture mode only — the mixed-property panel
   plus a round-trip self-check (`quality_from_h(mix_x(hf,hg,x))` should
   reproduce the input `x`).
7. Click **Clear Inputs & Outputs** at any point to reset the sheet: Mode
   goes back to Pressure, every input and every output cell is blanked,
   and the highlight/mixture-panel visibility update to match. Useful
   before starting a fresh lookup, and it also closes a gap Calculate
   doesn't cover on its own — an error or a cleared input otherwise leaves
   the previous run's results sitting on screen looking current when
   they're not.

## Valid input ranges

| Input | Valid range | Outside range |
|---|---|---|
| Pressure (psig) | roughly −14.696 to 3185.304 psig (0 to 3200 psia absolute) | Red error, no calculation |
| Temperature (deg F) | 32 to 705.1 °F | Red error, no calculation |
| Quality x | nominally 0.0 to 1.0 | Amber warning; calculation still proceeds (not a physically meaningful two-phase state outside this range) |

These bounds match the IAPWS-IF97 Region 1/2/4 saturation-curve coverage
implemented by the library (see `../README.md`) — they are not arbitrary UI
limits.

## Known VBA quirks worth knowing if you edit the macros

- **Hardcoded cell addresses will break again if you're not careful.**
  This workbook already broke once from literal `"C4"`-style address
  strings not surviving a row insertion (see the note above). Every cell
  the code touches goes through a Named Range instead
  (`ws.Range("PressureCell")`, not `ws.Range("C11")`) specifically so this
  can't recur — if you add new output cells or inputs, give them a Named
  Range too rather than a literal address.
- **`Attribute VB_Name = "..."`** lines (visible when you export a module
  from the VBE) are import/export metadata, not valid VBA statements —
  don't paste them back in as literal code.
- **`Type ... End Type` blocks must appear before any `Sub`/`Function` in
  their module.** `NativeMethods`' `IsNaNVBA` helper depends on
  `DoubleBits`/`DoubleOverlay` being declared at the top of that module for
  exactly this reason.
- **`IsNumeric(Empty)` returns `True` in VBA.** A genuinely blank input
  cell is `Empty`, not an empty string, so checking `IsNumeric()` alone on
  a blank cell silently treats it as `0` instead of flagging an error —
  every input validation here checks `IsEmpty(...) Or Not IsNumeric(...)`
  for that reason.
- **Comparing a `Double` holding NaN with `<>` can raise "Run-time error 6:
  Overflow"** instead of evaluating `True` — classic VBA is not reliably
  IEEE-754-compliant for direct NaN comparisons. `IsNaNVBA` inspects the
  raw bytes via `LSet` type-punning instead of comparing the value
  directly, specifically to avoid this.

## License

MIT — see `../../LICENSE`.
