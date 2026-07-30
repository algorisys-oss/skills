# A small design system, after the fact

For a project that has values scattered through its stylesheets and wants them in one place, and for
a new project that wants the smallest system that will not need replacing. This is deliberately
minimal: the goal is *fewer values used consistently*, not a design system to maintain.

## Extracting what is already there

1. **Collect every literal.** Every colour, every spacing value, every radius, every font size, in
   use across the project. `grep -rhoE '#[0-9a-fA-F]{3,8}\b'` and sort by frequency for a start.
2. **Cluster and cut.** Fourteen greys become three surfaces and two text colours. Twenty spacing
   values become six. Ten font sizes become five. The frequency count tells you which member of each
   cluster to keep — usually the most-used one.
3. **Name by role, never by value.** `--surface`, `--raised`, `--sunken`, `--text`, `--muted`,
   `--accent`, `--border`. Not `--grey-100`, and never `--blue` for something that stops being blue
   the moment a theme changes.
4. **Replace, then check nothing moved.** A screenshot before and after is the cheapest possible
   test. Anything that shifted was a value you rounded too far.
5. **Leave a rule behind**, one line in `CLAUDE.md` or the stylesheet header: no colour outside the
   token block. Without it the literals come back within a month.

## A starting set

Nine colour roles, six spaces, five type sizes, two radii, two shadows. Most projects need nothing
more, and every addition should have to justify itself.

```css
:root {
  /* Surfaces, from furthest back to nearest front. */
  --bg: #ffffff;
  --surface: #f6f8fa;
  --raised: #eaeef2;

  /* Text, and the line between things. */
  --text: #1f2328;
  --muted: #59636e;
  --border: #d0d7de;

  /* One accent, and what text sits on it. */
  --accent: #0969da;
  --on-accent: #ffffff;

  /* Semantic, only where meaning demands it. */
  --ok: #1a7f37;
  --err: #cf222e;

  /* One scale. Nothing outside it. */
  --s1: 0.25rem;
  --s2: 0.5rem;
  --s3: 0.75rem;
  --s4: 1rem;
  --s5: 1.5rem;
  --s6: 2.5rem;

  /* Type, 1.25 ratio, rounded to something readable. */
  --t-sm: 0.875rem;
  --t-base: 1rem;
  --t-lg: 1.25rem;
  --t-xl: 1.5rem;
  --t-2xl: 2rem;

  --radius: 8px;
  --radius-sm: 4px;
  --shadow: 0 1px 3px rgb(31 35 40 / 0.12);
  --shadow-lg: 0 12px 32px rgb(31 35 40 / 0.16);
}
```

## Two themes without duplicating the block

`light-dark()` picks a column from the used `color-scheme`, so each value is written once and
switching themes is one line rather than a second block that drifts out of sync:

```css
:root {
  color-scheme: light dark;             /* follow the system by default */
  --bg: light-dark(#ffffff, #0d1117);
  --surface: light-dark(#f6f8fa, #161b22);
  --text: light-dark(#1f2328, #e6edf3);
  --accent: light-dark(#0969da, #58a6ff);
}
[data-theme="light"] { color-scheme: light; }
[data-theme="dark"]  { color-scheme: dark; }
```

Three things this gets wrong if you are not careful:

- **A brand colour usually cannot be link text on white.** Check it: many fail 4.5:1 badly and need
  a darkened variant for the light column. The dark column often needs the opposite.
- **`--on-accent` inverts rather than tracking the theme.** It is whatever reads on the accent fill,
  which may be near-black in one theme and near-white in the other.
- **A shadow that reads on white does not read on near-black.** Tint the dark one toward the text
  colour instead of making it blacker.

If a theme toggle is progressive enhancement, persist the choice in an inline `<head>` script.
A deferred module runs after first paint and the page visibly flashes the other theme.

## Checking it

Contrast has to be measured on the **rendered page**, not on the stylesheet: only the browser
resolves `light-dark()`, composites translucent fills against what is behind them, and knows what a
syntax highlighter emitted per token. A dozen lines of Playwright reading `getComputedStyle` and
computing the ratio will catch a palette edit that drops below AA, which is otherwise invisible to
everyone except the readers already struggling to read it.

## When not to do this

A kata with one stylesheet and forty lines of CSS does not need a token block. Use plain values,
keep them consistent, and extract only when a second surface appears or a theme is asked for.
