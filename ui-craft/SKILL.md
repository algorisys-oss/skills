---
name: ui-craft
description: Improve the look, layout, and feel of a frontend without a design system to obey. Use when the user asks to design, redesign, polish, tidy, tighten, restyle, audit, or critique any UI — a kata, a landing page, a docs site, a dashboard, a SaaS app shell, a component, a form, an empty state. Covers visual hierarchy, spacing, typography, colour and theming, responsive behaviour, accessibility, motion, and AI-design tells. Reports by default; changes code only when asked. Not for backend-only work.
user-invocable: true
argument-hint: "[quick|pass|audit|slop|tokens] [path] [--fix]"
---

# ui-craft

A design pass that meets the project where it is. No `PRODUCT.md` to fill in first, no design
system to commit to, no ceremony before the first useful sentence. Look at what exists, say what
would make it better, and change it when asked.

This is the relaxed sibling of the `impeccable` skill. Use `impeccable` when a project has a
committed visual world worth defending and a formal brief to honour. Use this one for the other
90%: katas, side projects, internal tools, a site that just needs to stop looking generic.

## The contract

**Report by default. Never modify code unless the user asks** — same rule the other skills in this
repo follow. `--fix` (or "go ahead", "do it", "apply") switches to editing.

When fixing:
- **Mechanical changes go in directly**: spacing scale, font sizes, a contrast bump, a focus ring,
  a missing `alt`, a token swap for a hard-coded value.
- **Anything that changes what the thing looks like at a glance gets shown first**: a new palette,
  a layout restructure, a typeface change, removing a section.

## Sizing the pass

Read the size of the thing before choosing how much to say. A kata does not need a five-dimension
report and a SaaS dashboard is not served by three bullet points.

| Ask | Do |
|---|---|
| `quick` or one small file | Three to five concrete changes, in priority order. No headings, no score. |
| `pass` (default) | Walk the checklist, report what matters, group by impact. |
| `audit` | The full checklist with a finding per issue: location, why it matters, fix. |
| `slop` | Only the AI-tells pass — see `references/slop.md`. |
| `tokens` | Extract the values already in use into a small token set — see `references/tokens.md`. |

Default to `pass`. If the user's words imply a verb ("make this less bland", "tidy the spacing"),
just do that thing rather than running the whole checklist at them.

## Before you touch anything

1. **Find the incumbent system, if there is one.** Look for a tokens/variables block, a theme file,
   a Tailwind config, a `CLAUDE.md` or `AGENTS.md` with design rules, or just the CSS that is
   already there. Two minutes of this prevents the most annoying failure mode: introducing a fifth
   grey, a third border radius, or a hard-coded colour into a project that had a system.
2. **Obey a project rule when you find one.** "Every colour is a token", "no framework", "must work
   with JS off", "keep the bundle under X" are constraints, not suggestions. A change that violates
   one is not an improvement, however good it looks.
3. **Look at the thing rendered, not just the source**, when you can. Screenshot it, or read the
   computed styles. Spacing and hierarchy problems are invisible in a stylesheet.

## What a good pass looks at

In this order, because each one makes the next easier to judge. Detail and the "what good means"
bar for each are in `references/checklist.md`.

1. **Hierarchy** — can you tell what matters most in one squint? Usually the fastest win.
2. **Spacing** — is there a scale, and does it come from one place? Inconsistent gaps read as
   sloppiness even when nobody can name why.
3. **Type** — how many sizes and weights are in play, and does the reading measure sit near 60-75
   characters?
4. **Colour** — how many values are actually in use, do they come from tokens, does text pass
   contrast, does the dark theme exist and work?
5. **Responsive** — does it survive 320px wide, and does it survive 200% text?
6. **Interaction** — focus rings, hit areas, hover and active states, disabled states that say why.
7. **Motion** — does it earn its place, and does it respect `prefers-reduced-motion`?
8. **Slop** — does this look like every other AI-generated page? See `references/slop.md`.

Do not report all eight every time. Report what is actually wrong.

## Mode, in one line each

Name what success looks like on this surface, then let it decide the trade-offs:

- **Read** (docs, articles, guides): comprehension first. Long-form measure, calm palette, generous
  line height, nothing that interrupts a paragraph.
- **Operate** (dashboards, tools, admin, forms): scanability and consistency first. Density is a
  feature, personality lives in small details.
- **Persuade** (landing, marketing, pricing): the page is the product. One clear next action, real
  content over placeholder, boldness is allowed.
- **Play** (katas, demos, toys): make it fun and finish it. Perfection is not the goal; a thing
  that works and looks deliberate is.

## Rules of thumb worth more than any checklist

- **Fewer values, used consistently, beats more values used carefully.** Four spacing steps, three
  type sizes, two weights, one accent. Most bland UIs are not short of ideas; they are short of
  repetition.
- **Contrast is the whole of hierarchy** — size, weight, colour, space. Change one strongly rather
  than four weakly.
- **Whitespace is not wasted.** The most common fix in a first pass is more space around less stuff.
- **One accent colour, used for one meaning.** If the accent means "primary action" it cannot also
  mean "warning" and "link" and "brand".
- **Borders are a last resort.** Space, then background, then a border.
- **Copy is design.** A vague button label or a stack-trace error message fails the user exactly as
  a bad layout does, and is cheaper to fix.
- **If you cannot say why a change is better, it is not a change, it is a preference.** Say what it
  buys: faster scanning, fewer misreads, less scrolling, better on a phone.

## Accessibility floor

Not a separate concern, and not negotiable even in a kata: body text at 4.5:1 and large text at 3:1,
a visible focus indicator on everything focusable, hit areas of at least 24px, alt text or
`aria-hidden` on every image, labels tied to inputs, headings that descend without skipping, and
motion that stops for `prefers-reduced-motion`. These are cheap while building and expensive to
retrofit. Flag a violation even when it is outside what was asked.

## Never

- Redesign when refinement was asked for. Keep the identity; change what is wrong.
- Introduce a value the project's system does not have, when it has a system.
- Add a dependency, a font, or an icon set to fix something CSS already does.
- Ship a change you have not looked at rendered, when looking was possible.
- Report a problem without saying what it costs the user.
- Pad a report with issues you do not believe. Three real findings beat twenty hedged ones.
