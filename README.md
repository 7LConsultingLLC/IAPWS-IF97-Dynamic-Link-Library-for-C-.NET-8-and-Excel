# IAPWS IF-97 Steam Properties Library

A Fortran implementation of the IAPWS Industrial Formulation 1997 (IF-97) for
the thermodynamic and transport properties of water and steam, packaged as a
Windows dynamic-link library (`IAPWSDLLLibrary`) with three independent
lookup tools built on it: a native Fortran console driver
(`TestIAWPSLibrary`), a C# WinForms equivalent (`../IAPWSSteamTableLookup`)
that calls the DLL via P/Invoke, and an Excel/VBA equivalent
(`Excel spreadsheet/`) that calls the same DLL via VBA `Declare` statements.

The goal is to provide a single, reusable, IAPWS-compliant properties engine
that other programs — a Fortran solver, a C/C++ tool, or a .NET application —
can call against, rather than re-implementing steam property correlations in
each consumer.

## Repository layout

```
library files - DLL/
├── README.md
├── iapws_overview.txt          Narrative technical summary
├── .gitignore
├── iapws_common.f90             Shared types & constants
├── iapws_r283.f90               Critical-point constants, surface tension
├── iapws_r797.f90               IF-97 core: Regions 1, 2, 4
├── iapws_g704.f90               Gas solubility
├── iapws_r1124.f90              Ionization constant of water
├── iapws_visc.f90               Viscosity (R12-08)
├── iapws_thcond.f90             Thermal conductivity (R15-11)
├── iapws_api.f90                Public Fortran API (single entry point)
├── steam_saturation_mix.f90     Two-phase (quality-mixed) helpers
├── iapws_capi.f90               C-callable (bind(C)) wrappers -- full API surface
├── steam_table_lookup.f90       Source for the TestIAWPSLibrary console tool
├── IAPWSDLLLibrary/             DLL project (builds IAPWSDLLLibrary.dll)
├── TestIAWPSLibrary/            Fortran console validation program
│   └── iapws_validation_report.pdf   NIST comparison — see Validation section
└── Excel spreadsheet/           Excel/VBA equivalent of ../IAPWSSteamTableLookup
    ├── README.md                 Requirements (64-bit Excel, macros enabled, input ranges)
    ├── IAPWS_Steam_Table_Lookup.xlsm
    └── IAPWSDLLLibrary.dll       Copy of the Release build -- must stay alongside the .xlsm
```

All ten `iapws_*`/`steam_*` source files are compiled into a single DLL
project, `IAPWSDLLLibrary`, whose `.vfproj` references them via relative
paths (`..\iapws_api.f90`, etc.) — the sources live one level up from the
project file, in this directory.

## Units convention

Every function in the library works exclusively in SI units:

| Quantity              | Unit          |
|------------------------|---------------|
| Pressure                | MPa (absolute) |
| Temperature             | K              |
| Specific volume         | m³/kg          |
| Enthalpy, internal energy | kJ/kg        |
| Entropy, cp, cv          | kJ/(kg·K)     |
| Speed of sound          | m/s           |
| Dynamic viscosity        | μPa·s         |
| Thermal conductivity     | mW/(m·K)      |
| Surface tension          | N/m           |

Unit conversion to any other system (e.g. US customary/imperial) is strictly
a display-boundary concern for the calling program — it never happens inside
the library itself. `steam_table_lookup.f90` (Fortran) and
`../IAPWSSteamTableLookup/UnitConversions.cs` (C#) are the reference examples
of doing this conversion correctly at the display boundary.

## The DLL: `IAPWSDLLLibrary`

### Build order

The modules have a strict dependency chain and must be compiled in this
order (enforced by the `.vfproj` file list and documented in each module's
header comment):

| # | Module | Depends on | Purpose |
|---|--------|-----------|---------|
| 01 | `iapws_common` | — | Precision kinds (`dp`), physical constants, IEEE NaN helpers, C interop kinds |
| 02 | `iapws_r283` | common | IAPWS R2-83 critical-point constants (Tc, pc, ρc) for H₂O/D₂O; IAPWS R1-76 (rev. 2014) surface tension |
| 03 | `iapws_r797` | common, r283 | IAPWS-IF97 core: Region 1 (compressed liquid), Region 2 (steam/vapour), Region 4 (saturation curve `psat`/`Tsat`) |
| 04 | `iapws_g704` | common, r283 | IAPWS G7-04 gas solubility (Henry's constant, vapour-liquid distribution constant) for dissolved gases in H₂O/D₂O |
| 05 | `iapws_r1124` | common | IAPWS R11-24 ionization constant of water (Bandura-Lvov model) |
| 06 | `iapws_visc` | common, r283 | IAPWS R12-08 dynamic viscosity |
| 07 | `iapws_thcond` | common, r283 | IAPWS R15-11 thermal conductivity |
| 08 | `iapws_api` | all of the above | Public API — single entry point re-exporting every function above through a stable interface |
| 09 | `steam_saturation_mix` | api | Two-phase (quality-mixed) property helpers — solver-side convenience logic, not part of any IAPWS release |
| 10 | `iapws_capi` | api, steam_saturation_mix | C-callable (`bind(C)`) wrapper layer — the library's entire public surface, 55 exported symbols |

### Validity ranges

| Region | Coverage | Range |
|--------|----------|-------|
| Region 1 (liquid) | Compressed/subcooled liquid | 0–350 °C, up to 100 MPa |
| Region 2 (vapour) | Steam/superheated vapour | 0–800 °C, low pressure |
| Region 4 (saturation) | `psat(T)` / `Tsat(p)` | 0.01–374.14 °C (up to the critical point) |
| Region 3 (near-critical liquid/gas) | **Not implemented** | — |
| Region 5 (high-temperature steam, >800 °C) | **Not implemented** | — |

Calls into unimplemented regions, or with out-of-range inputs, return IEEE
NaN rather than raising an error, so callers can check with
`ieee_is_nan()` (Fortran) or `double.IsNaN()` (C#).

### Public Fortran API (`iapws_api`)

This is the only module Fortran callers should `use`. It re-exports
everything needed for steam property calculations through one stable
interface:

- **Saturation curve (Region 4):** `psat(Ts, ps)`, `Tsat(ps, Ts)`
- **Saturated liquid (Region 1):** `r1_v, r1_h, r1_u, r1_s, r1_cp, r1_cv, r1_w`
- **Saturated vapour (Region 2):** `r2_v, r2_h, r2_u, r2_s, r2_cp, r2_cv, r2_w`
- **Transport properties:** `mu_liq`, `mu_vap` (viscosity, R12-08);
  `thcond_liq`, `thcond_vap` (thermal conductivity, R15-11);
  `sigma_H2O` (surface tension, R1-76)
- **General-purpose dispatcher:** `wp(p, T, prop, res)` — auto-selects
  Region 1 or 2 based on `(p, T)` and computes the requested property;
  `wr(p, T, res)` returns the region number; `wph(p, T, res)` returns the
  phase (`'l'`, `'v'`, `'c'`, `'s'`, `'n'`)
- **Gas solubility (G7-04):** `kd`, `gases`, `gases2`, `ngases`, `gas_type`
- **Ionization constant (R11-24):** `Kw`

All scalar property functions (`r1_v`, `r2_h`, `mu_liq`, …) are `elemental`
and therefore work transparently on arrays. `psat`/`Tsat`/`wp`/`wr`/`wph`
are explicitly array-valued subroutines, so a single call can evaluate many
state points at once. `gases`/`gases2` allocate directly into the caller's
own argument and hold no module-level state, so they're safe to call
concurrently from multiple threads.

**Saturation-boundary caveat:** `wp`/`wr`/`wph` are ambiguous exactly on the
saturation curve (`p == psat(T)`). The region classifier tests Region 1 then
Region 2 in sequence, so at that boundary the Region 2 (vapour) result
always wins — `wp` cannot return saturated-liquid properties there. For
saturation or two-phase (quality-mixed) properties, use
`steam_saturation_mix` instead, which calls `r1_*`/`r2_*` directly and
sidesteps the ambiguity.

### Two-phase helpers (`steam_saturation_mix`)

Solver-side convenience module, not an IAPWS release module in its own
right. Provides:

- `sat_props(P, T, vf, vg, hf, hg, uf, ug, sf, sg)` — saturated liquid/vapour
  properties at pressure `P`, also returning `T = Tsat(P)`
- `sat_transport(P, T, muf, mug, kf, kg)` — saturated liquid/vapour
  viscosity and thermal conductivity as f/g pairs
- `mix_x(propf, propg, x)` — quality-weighted mixture,
  `prop = (1-x)·propf + x·propg`. Valid only for `v, h, u, s`, which are
  linear in quality by definition. **Not** valid for `cp, cv, w`, viscosity,
  or thermal conductivity — these have no standard linear-in-x definition in
  the two-phase region.
- `quality_from_h(h, hf, hg)` — inverse of `mix_x` for enthalpy. Does not
  clamp to `[0,1]`; a result outside that range means the state is actually
  single-phase, and the caller must detect and handle that.

### C API (`iapws_capi`)

A `bind(C)`/`iso_c_binding` wrapper layer exposing the library's **entire**
public surface to non-Fortran callers (C, C++, or — as implemented today —
.NET via P/Invoke). 55 exported symbols in total, all `Cdecl`, array sizes
passed as a plain `int` (not `size_t`, which marshals awkwardly in C#):

| Category | Exported as | Count |
|---|---|---|
| Saturation curve | `iapws_r797_psat`, `iapws_r797_Tsat` (array-only) | 2 |
| Region 1/2 dispatcher | `iapws_r797_wp`, `_wr`, `_wph` (array-only) | 3 |
| Region 1/2 properties | `iapws_r797_r1_*` / `_r2_*` — scalar **and** `_arr` batch, for `v,h,u,s,cp,cv,w` | 28 |
| Transport properties | `iapws_r12_08_mu_liq`/`_mu_vap`, `iapws_r15_11_thcond_liq`/`_thcond_vap`, `iapws_r1_76_sigma_H2O` — scalar + batch | 10 |
| Gas solubility (G7-04) | `iapws_g704_kd`, `_ngases`, `_gases2` (buffer-based, see below) | 3 |
| Ionization constant | `iapws_r1124_Kw` | 1 |
| Two-phase helpers | `iapws_satmix_sat_props`, `_sat_transport`, `_mix_x`, `_quality_from_h` — scalar + batch | 8 |

Full signatures are in `iapws_capi.f90`; the C# side of the contract is in
`../IAPWSSteamTableLookup/NativeMethods.cs`.

**String output contract:** `iapws_g704_gases2` (the list of available
dissolved gases) takes a caller-supplied buffer and length, and returns the
buffer length required — the caller fills a buffer of at least that size and
calls again if the first buffer was too small. There is no module-level
cached state anywhere in this layer, so every function here is safe to call
concurrently from multiple threads.

## Lookup tools

Three independent tools exercise the same library through three different
paths, which makes it possible to tell whether a discrepancy is in the core
math, the C API/interop layer, or a particular consumer:

- **`TestIAWPSLibrary`** (this folder) — `steam_table_lookup.f90`, an
  interactive Windows console application. Links `IAPWSDLLLibrary` natively
  as Fortran (no C API involved). Menu: `P` (pressure lookup), `T`
  (temperature lookup), `M` (two-phase mixture, with a
  `quality_from_h(mix_x(...))` round-trip self-check), `Q` (quit).
- **`../IAPWSSteamTableLookup`** — a WinForms C# port of the same tool,
  calling `IAPWSDLLLibrary.dll` via P/Invoke instead. Same three input
  modes, same properties, same US customary display units.
- **`Excel spreadsheet/`** — an Excel/VBA port of the same tool: one
  worksheet, one "Calculate" button, VBA `Declare` statements calling
  `IAPWSDLLLibrary.dll` directly. Same three modes and properties; see its
  own [README](Excel%20spreadsheet/README.md) for setup requirements
  (64-bit Excel, enabling macros) and valid input ranges.

All three display specific volume, enthalpy, internal energy, entropy, cp,
cv, speed of sound, dynamic viscosity, and thermal conductivity for
saturated liquid and vapour, plus latent heat and surface tension.
Pressures outside 0–3200 psia and temperatures outside 32–705.1 °F are
rejected with an explicit range error, since these fall outside the Region
1/2/4 validity range implemented by the library.

## Building

`IAPWSDLLLibrary` and `TestIAWPSLibrary` are Intel Fortran (`.vfproj`)
projects for Visual Studio 2022, targeting the `ifx` compiler on x64 only.
Build order:

1. Build `IAPWSDLLLibrary` first — produces `IAPWSDLLLibrary.dll` under
   `IAPWSDLLLibrary/x64/Debug/` (or `Release/`). The Fortran runtime is
   statically linked, so the Release DLL depends on no Intel Fortran
   redistributable DLLs (verified — see Validation below).
2. `TestIAWPSLibrary` links the same sources directly (not the DLL) as a
   separate console executable.
3. `../IAPWSSteamTableLookup` and `../IAPWSValidation` (C#, `dotnet build`
   or Visual Studio) each copy the matching-configuration
   `IAPWSDLLLibrary.dll` into their own output directory automatically via
   their `.csproj`.
4. `Excel spreadsheet/IAPWS_Steam_Table_Lookup.xlsm` needs no build step —
   it already has its own copy of the Release DLL alongside it. If you
   rebuild the DLL, copy the new `IAPWSDLLLibrary.dll` into
   `Excel spreadsheet/` to match.

Both Fortran projects build clean (Debug and Release, x64, ifx) with no
compiler errors.

## Validation

`TestIAWPSLibrary/iapws_validation_report.pdf` documents the original
spot-check of the library's saturation-state output against NIST Chemistry
WebBook (IAPWS-95 basis) at ten states spanning 15–350 psig. Two real bugs
were found and fixed during that process (both now reflected in the source,
with `CORRECTED 2026-07-11` comments at the fix sites):

- **Region 2 specific volume:** a coefficient exponent in the Region 2
  residual table (`r2_IJn_gr` in `iapws_r797.f90`) was off by 10× — this
  produced vapour specific volume errors growing to -4.6% at 350 psig.
  Fixed; now agrees with NIST to within 0.01% at every point checked.
- **Liquid viscosity / thermal conductivity:** `iapws_visc.f90` (R12-08) and
  `iapws_thcond.f90` (R15-11) used the wrong reference density constant
  (317.763 kg/m³ instead of the 322.0 kg/m³ specified by both release
  documents, which is the same value as `rhoc_H2O`). This produced a ~3%
  high bias in liquid viscosity and 1.5–2.3% in thermal conductivity. Fixed;
  both now agree with the official release documents' verification points to
  9 significant figures.

All other checked quantities (`Tsat`, `vf`, `hf`, `hg`, `sf`, surface
tension) agreed with NIST to within 0.03% before any fix was needed.

`../IAPWSDLLLibrary_validation_report.html` extends this comparison to every
property the DLL exposes (entropy, Cp, Cv, speed of sound, internal energy,
surface tension, vapor-side viscosity/conductivity — none of which had
published reference values before), via `../IAPWSValidation`, an automated
C# regression harness that reruns the same 10-state NIST sweep against the
compiled DLL. All 200 checks (20 properties × 10 pressures) pass within
0.5%. It also confirms the Release DLL's import table lists only two
standard Windows system DLLs — no Intel Fortran runtime dependency.

## License

MIT — see `../LICENSE`.
