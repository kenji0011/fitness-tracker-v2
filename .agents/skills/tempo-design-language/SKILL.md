---
name: tempo-design-language
description: >-
  Tempo's official iOS 27 / HyperOS 3 Liquid Glass & Motion Design Language
  (calibrated with BitChord's optical glass & spring physics). Read this skill
  before designing, building, or updating any screen, button, sheet, popover,
  navigation bar, workout logger, or animation in the Tempo Fitness app.
---

# Tempo Design Language (iOS 27 / HyperOS 3 Liquid Glass)

Tempo pairs an **iOS 27 / HyperOS 3 Liquid Glass** chrome layer with **Apple Health / Mi Fitness** data clarity and **BitChord-calibrated spring physics**. Every screen must support **Light Mode (default)** and **Dark Mode** cleanly at **120Hz**.

---

## 1. Color Tokens & Contrast Rules (`lib/theme/app_colors.dart`)

Always read colors via `final c = AppColors.of(context);` — never hardcode page backgrounds or single-theme hexes.

| Category | Token | Light Mode | Dark Mode | Usage |
| :--- | :--- | :--- | :--- | :--- |
| **Surfaces** | `c.scaffold` / `c.appBar` | `#F2F2F7` | `#000000` | Page & header canvas |
| | `c.card` (`c.cardGradient`) | `#FFFFFF` (`→ #FBFBFD`) | `#1C1C1E` (`#222226 → #171719`) | Grouped `AppleCard` surfaces |
| | `c.cardAlt` | `#F7F7FA` | `#2C2C2E` | Subtle inset panels, skeleton fills |
| | `c.navBar` | `#FFFFFF` | `#161618` | Non-glass nav fallback surface |
| **Inputs & Lines** | `c.inputFill` / `c.searchBg` | `#E9E9EE` / `#E5E5EA` | `#2C2C2E` / `#2C2C2E` | Recessed fields, pills, steppers |
| | `c.cardBorder` / `c.divider` | `black 6%` / `black 7%` | `white 10%` / `white 10%` | 1px card edges & row hairlines |
| | `c.inputBorder` / `c.shadow` | `black 8%` / `black 8%` | `white 12%` / `black 45%` | Field borders & soft ground shadows |
| **Text & Icons** | `c.textPrimary` / `c.icon` | `#1C1C1E` | `#FFFFFF` | Headings, values, active icons |
| | `c.textSecondary` / `c.iconSecondary` | `#636366` | `#AEAEB2` | Subtitles, units, secondary labels |
| | `c.textTertiary` | `#8E8E93` | `#8E8E93` | Timestamps & non-essential metadata |
| | `c.textHint` | `#AEAEB2` | `#636366` | Empty input placeholders only |
| | `c.navInactive` | `#1C1C1E` | `#D1D1D6` | Inactive navbar icon & label ink |
| **Glass** | `c.glassBg` / `c.glassPillBg` | `white 72%` / `white 90%` | `#1C1C1E 72%` / `white 16%` | Frosted chrome & active pill base |
| | `c.glassBorder` / `c.glassHighlight` | `black 8%` / `white 95%` | `white 18%` / `white 22%` | Hairline contour & top rim glint |
| **Accents** | `c.accent` (**Tempo Orange**) | `#FF6A24` | `#FF7A33` | Primary CTAs, active tab, toggles, focus, PR rings |
| | `c.accentSoft` | `accent 12%` | `accent 18%` | Subtle selected chips & tint washes |
| | `c.moveRed` | `#FF3B30` | `#FF453A` | Destructive actions & error states |
| | Semantic Accents | `exerciseGreen` `#34C759`, `energyOrange` `#FF9500`, `sleepPurple` `#AF52DE`, `bodyCyan` `#32ADE6` | `#30D158`, `#FF9F0A`, `#BF5AF2`, `#64D2FF` | Rings, charts & filled metric badges |
| | Per-Metric Badges | Calories `#F36432`, Steps `#93DC2A`, Activity `#56B7FF`, Weight `#4CD964`, Sleep `#6B63F6`, Waist `#3CC29E`, Water `#38BDF8` | Same | Circular icon badges & sparklines only |

### Contrast Guardrails (Light & Dark)
- **Tempo Orange on Light surfaces/glass (`#FF6A24` on `#FFFFFF` is ~2.9:1):** Never use `c.accent` for small body text (`<16pt`) on white cards or frosted light glass. On light glass, keep text in `c.textPrimary`; reserve `c.accent` for ≥18–22dp active icons, ring strokes, active indicators, or solid primary CTAs with ≥16pt Semibold/Bold white labels.
- **Bright Light Mode metric accents (`Steps #93DC2A` ~1.6:1, `exerciseGreen #34C759` ~2.1:1, `energyOrange #FF9500` ~2.3:1, `bodyCyan #32ADE6` ~2.6:1, `Weight #4CD964`, `Water #38BDF8`):** Strictly for filled circular icon badges, rings, and chart strokes — **never** as text or thin icons directly on `#FFFFFF` or light glass.
- **Readable ink floor:** Essential copy and data must use `c.textPrimary` or `c.textSecondary` (≥5.9:1 Light / ≥8.2:1 Dark). Restrict `c.textTertiary` to non-critical metadata and `c.textHint` strictly to input placeholders.
- **Dark Mode elevation:** Shadows fade on `#000000` canvases — rely on `c.cardBorder`, `c.divider`, and specular rims for separation.

---

## 2. Typography, Spacing & Layout Grid

### Typography Scale (`lib/theme/app_typography.dart` — `TempoTypography.of(context)`)

| Role | Size / Weight | Tracking / Color | Usage |
| :--- | :--- | :--- | :--- |
| **Large Screen Title** | `28–32pt` Bold (`w700`) | `-0.6` · `c.textPrimary` | Expanded `TempoSliverHeader` title |
| **Compact Nav Title** | `17pt` Semibold (`w600`) | `-0.2` · `c.textPrimary` | Collapsed header & modal titles |
| **Section Header** | `18–20pt` Bold (`w700`) | `-0.3` · `c.textPrimary` | Major dashboard/screen groups |
| **Card Title** | `15–16pt` Semibold (`w600`) | `-0.1` · `c.textPrimary` | `AppleCard` headers, exercise names |
| **Hero Metric Value** | `28–34pt` Bold (`w700`) | `-0.5` · `c.textPrimary` | Primary KPIs, PR totals, live timers |
| **Inline Metric Unit** | `13–15pt` Medium (`w500`) | `0` · `c.textSecondary` | Baseline-aligned beside hero value (`kg`, `kcal`, `min`) |
| **Body** | `15pt` Regular (`w400`) | `0` · `c.textPrimary` | Notes, descriptions, list labels |
| **Secondary / Meta** | `13pt` Regular/Medium | `0` · `c.textSecondary` | Dates, subtitles, previous-set ghost values |
| **Micro-Label** | `10–11pt` Semibold (`w600`) | `+0.8–1.0` UPPERCASE · `c.textSecondary` | Table columns (`SET`, `PREV`, `KG`, `REPS`), eyebrows |

- **Mandatory Tabular Numerals:** Apply `fontFeatures: [FontFeature.tabularFigures()]` on **every** live metric, rest timer, stopwatch, chart axis, set-log input, and drum wheel so digits never jitter during updates.
- **Minimalist Copy:** Skip redundant subheadings under self-explanatory headers and multi-word boilerplate filler. Let titles, icons, and live numbers speak directly.

### Spacing, Radii & Scroll Clearance (4/8pt Grid)
- **Scale:** `4 / 8 / 12 / 16 / 20 / 24 / 32dp`.
- **Page & Cards:** Horizontal page padding `16–20dp`; `AppleCard` internal padding `16dp` and radius `22–26dp`; `12dp` gap between cards; `20–24dp` between sections.
- **No Box-in-Box Clutter:** Separate stat cells and workout set rows with `1px` `c.divider` hairlines (`TempoHairlineStatGrid`) instead of nesting bordered cards inside cards; use `TempoInvertedPill` (`c.textPrimary` fill + `c.card` ink) for high-contrast editorial emphasis that does not compete with Tempo Orange CTAs.
- **Restrained Texture (`TempoSubtleHalftoneOverlay`):** Radial-masked `1px` dot field (`9dp` cell, ultra-low alpha) may frame at most **one** hero focal element per screen (e.g., Activity Rings or Workout Complete seal) — seasoning, never wallpaper.
- **Ground-Contact Elevation (`AppleCard`):** Light Mode uses soft negative-spread ground-contact shadows (`offset (0,8)`, `blur 22`, `spread -10`, `8%` black) + `1px` `c.cardBorder`; Dark Mode relies strictly on `1px` `c.cardBorder` hairlines (zero dark drop shadows).
- **Mandatory Bottom Scroll Clearance:** Every scrollable screen hosted inside the shell must reserve bottom clearance of **`58dp` (`LiquidGlassNavBar`) + `MediaQuery.paddingOf(context).bottom` + `28dp` buffer** (`~104–120dp` typical) so the bottom card or action button never hides behind the floating dock.

---

## 3. Liquid Glass Material & Restraint Rules

- **Optically Neutral iOS 27 / HyperOS 3 Glass:** Pair `BackdropFilter` (`sigma 20–26`) inside `ClipRRect`/`ClipOval` with neutral translucent fills (`c.glassBg`, no blue wash) and `LiquidGlassRimPainter` specular rims so glass edges remain crisp even over pure `#FFFFFF` cards.
- **Floating Chrome Only:** Restrict Liquid Glass to floating controls — `LiquidGlassNavBar`, `TempoGlassCircleButton` top header bubbles (always translucent even at scroll `0`), `showTempoPopoverMenu`, `showTempoToast`, and hero `TempoLiquidButton` CTAs.
- **No Glass-on-Glass Stacking:** Never nest a blurred glass surface inside another blurred glass container.
- **No `BackdropFilter` in Scrolling Lists:** Never place `BackdropFilter` inside scrolling list tiles or repeatable rows — use `c.card` / `c.cardAlt` + `c.cardBorder` for 120Hz scroll headroom.
- **Never Wrap `BackdropFilter` in `Opacity`:** Impeller allocates a `saveLayer` per frame and stutters/pops blur during transitions. Animate blur sigma, surface alpha, rim intensity, and child content opacity directly.

---

## 4. Iconography Standard (`TempoJiggIcon`)

Standardize on **`TempoJiggIcon`** (`jiggicons`) as Tempo's signature icon system, with **Material Rounded** (`Icons.*_outlined` / `Icons.*_rounded`) strictly as the single fallback for standard UI chrome where no `jiggicons` glyph exists. **Ban mixing arbitrary Material Sharp/Two-Tone or ad-hoc Cupertino icons** on new or updated screens.

| Surface | Icon Source | Inactive State | Active / Emphasis State |
| :--- | :--- | :--- | :--- |
| **`LiquidGlassNavBar` tabs** | `TempoJiggIcon` (`heart`, `dumbbell`, `trophy`) + `Icons.eco_*` (Nutrition) | Outlined glyph (`22dp`) in `c.navInactive` | Filled glyph + jiggle tick in `c.accent` inside domed active glass pill |
| **Top glass buttons (`TempoGlassCircleButton`)** | `TempoJiggIcon` (`camera`, etc.) or Material Rounded (`+`, `⋮`, back, search, edit) | Crisp `20–22dp` glyph in `c.icon` | Droplet press squish + optional `c.accent` tint when toggled active |
| **Circular metric badges** | `TempoJiggIcon` (`drop`, `weather-moon`, `flash`, `confetti`, etc.) or Material Rounded | `16–18dp` high-contrast glyph centered in `32–36dp` semantic accent circle (or `accentSoft` circle with readable ink) | Same geometry; never bare low-contrast colored glyph on white |

---

## 5. Workout Logging UX (Distraction-Free Active Session)

Inspired by fast, clutter-free gym trackers (like Kabi) — optimize for sweaty hands, one-thumb reach, and zero mid-set friction:

- **Hierarchy — Weight, Reps & Rest First; Chrome Second:** Inside an exercise card, surface the exercise name + inline demo trigger on one compact header line, followed immediately by uppercase micro-label columns (`SET · PREV · KG · REPS`) and hairline-divided set rows.
- **Adaptive Inputs by Exercise Type:** Match row inputs to the exercise (`weight_reps`, `bodyweight_reps`, `assisted_bodyweight`, `duration`, `distance_duration`) rather than forcing irrelevant kg/rep columns on planks or cardio.
- **Fast, Low-Tap Set Logging:**
  - Pre-fill or display previous-session ghost targets (`PREV`) in `c.textSecondary` so lifters can confirm a set in **1 tap**.
  - Use **borderless inline numeric inputs** with `FontFeature.tabularFigures()` inside set rows (not bulky boxed `TextField`s).
  - Trigger `HapticFeedback.selectionClick()` on set check and `HapticFeedback.mediumImpact()` on PRs or exercise completion.
- **Inline Rest Timer (Never Modal):** Completing a set automatically launches a compact docked rest pill in the lower thumb zone (`-15s` · live tabular countdown · `+15s` · `Skip`) so users can keep editing sets or scrolling exercises without dismissing a dialog.
- **Compact Inline Exercise Demo Previews:** Tapping the exercise thumbnail/info button expands a lightweight inline demo (e.g., 3-frame monochrome pose loop tinted to `c.textPrimary` / `c.accent` or compact preview strip) directly inside the exercise card — **never navigate away** from the active workout screen just to check form.
- **Thumb-Friendly Controls:** Keep `+ Add Set`, set checkmarks, rest controls, and `Finish Workout` within comfortable lower-screen reach with `44–48dp` hit targets and zero nested sub-cards.

---

## 6. Core Components, Edge States & Motion

> For 120Hz Impeller route architecture, GPU snapshot close flights, interruptibility, and spring preset curves, also read the **`tempo-fluid-motion`** skill (`.agents/skills/tempo-fluid-motion/SKILL.md`).

### Core Patterns & Domain Boundaries
- **Headers & Buttons:** Use `TempoSliverHeader` (collapsing large → compact title), `TempoGlassCircleButton` (header actions), and `TempoLiquidButton` (`primary: true` Tempo Orange glass for primary actions; `primary: false` clear glass for secondary actions).
- **Minimal Craft Primitives (`lib/widgets/tempo_minimal_primitives.dart`):** Use `TempoSectionEyebrow`, `TempoHairlineStatGrid`, `TempoInvertedPill`, `TempoSubtleHalftoneOverlay` (max 1 focal hero per screen), and `TempoEntranceFadeUp` (auto-disables under reduced motion).
- **Modals, Popovers & Toasts:** Standardize **all** sheets on `showTempoSheet`, header menus on `showTempoPopoverMenu`, and feedback on top-floating `showTempoToast` (**never bottom `SnackBar`** — it collides with `LiquidGlassNavBar`).
- **Inputs & Units:** Use `TempoWheelColumn` / `TempoWheelStage` 5-row drum wheels with permanent live unit labels for metric logging, and always format/parse weights via `WeightUnitHelper` (`kg` / `lb` per profile). Use `TempoSpotlightTour.showIfNeeded(...)` for one-time hints.
- **Tab Transitions:** Always place `TickerMode(enabled: active)` **inside** `AnimatedOpacity`/`AnimatedScale` in `_AnimatedTabPane` so exiting tabs finish fading instead of freezing.
- **Zero Duplicate Modules:** Keep each feature in its home tab — **Summary** (daily rings, vitals, burn, sleep, weight, water), **Workout** (Workouts, Journeys, Custom folders, History), **Nutrition** (7-day rings, calories, macros, fasting, meals), **Progress** (`Overview | Recovery | PRs` + top-right Camera for Photos), **Profile** (settings, data/media, security, Support & Info).

### Standard Edge States & Accessibility
- **Empty State:** Single icon + concise title + direct CTA (no multi-sentence placeholder prose).
- **Loading State:** Calm geometry-matched skeleton (`c.cardAlt` / `c.searchBg`); avoid blocking full-screen spinners for local SQLite reads.
- **Error State:** Inline card callout or top `showTempoToast` with `c.moveRed` indicator + 1-tap retry.
- **Touch Targets:** Minimum `44×44dp` across all interactive controls (`48×48dp` preferred for primary workout and header controls).
- **Reduced Motion (App-Wide):** Check `MediaQuery.disableAnimationsOf(context)` across routes, sheets, popovers, tab switches, counters, and splash — replace springs/morphs with `150–200ms` crossfades or instant settles. Every screen must look complete when still.

### Implementation Ownership (Keep Tuning Internals in Dart Comments)
Do not duplicate per-widget tuning constants here — maintain them as brief inline comments in their owning files:
- `lib/widgets/tempo_startup_splash.dart` — splash beat timings, optical zoom curve, `evenOdd` portal, and Android 12+ icon parity.
- `lib/widgets/liquid_glass_surface.dart` — `LiquidGlassRimPainter` specular light direction, meniscus glint, and stroke widths.
- `lib/widgets/liquid_glass_nav_bar.dart` — dock stretch/squash factors, GPU refraction shader trigger, and scroll/hover physics.
- `lib/widgets/reorderable_summary_grid.dart` — long-press lift scale, tile glide timing, and persistence wiring.
- `lib/widgets/muscle_recovery_body_map.dart` & `lib/screens/progress_tracking_screen.dart` — 3D turntable angles, mesh cache pre-warming, and keep-alive tab paging.
- `lib/screens/add_data_screen.dart` — per-metric drum-wheel formatting rules.

---

## 7. Screen Craft Order & UI Verification Checklist

**Restyling / Audit Order:** (1) Ground all colors in `AppColors.of(context)` and `TempoTypography.of(context)`; (2) replace nested stat boxes with `1px` `c.divider` hairlines (`TempoHairlineStatGrid`); (3) cast table/section eyebrows into uppercase tracked `microLabel`; (4) enforce Light/Dark contrast rules (`TempoInvertedPill` over low-contrast `#FF6A24` small text); (5) keep Liquid Glass on floating chrome only; (6) add at most one `TempoSubtleHalftoneOverlay` focal accent if a hero needs quiet depth — stop before it gets busy.

1. **Light & Dark Contrast:** Verify text readability, `c.accent` legibility on light glass, metric badge contrast, and specular rim edges in both modes.
2. **Layout & Clearances:** Confirm `FontFeature.tabularFigures()` on live numbers, ≥44–48dp touch targets, and bottom scroll clearance above `LiquidGlassNavBar`.
3. **Impeller Performance:** Confirm **zero** `BackdropFilter` inside `Opacity`, **zero** `BackdropFilter` inside scrolling list tiles, **zero** glass-on-glass stacking, and `TickerMode` placed inside `AnimatedOpacity`.
4. **Reduced Motion & Edge States:** Check empty/loading/error states and `disableAnimationsOf(context)` fallback.
5. **Static Analysis & Tests:** Run `flutter analyze` (**0 issues**) and `flutter test` (**all green**) for code changes.
