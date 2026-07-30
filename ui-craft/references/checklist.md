# The checklist

Eight passes, in the order the main skill lists them. Each has the question to ask, what "good"
means concretely, and the fix that usually applies. Skip a pass when it is obviously fine; the point
is to find real problems, not to fill in a form.

## 1. Hierarchy

**Ask:** squint at it (or blur the screenshot). What do you see first, second, third? Is that the
order the user needs?

**Good:** one clear focal point per screen, and a visible break between levels. A heading is not
"slightly bigger than the paragraph"; it is unmistakably a different level.

**Usual fixes:** raise the contrast of the primary thing rather than lowering everything else;
increase the size jump between levels (1.25x is a scale, 1.06x is an accident); demote everything
that is chrome (metadata, timestamps, breadcrumbs) to a muted colour and a smaller size; delete a
competing call to action.

**Tell:** three things on the page are all bold, all coloured, and all fighting.

## 2. Spacing

**Ask:** are the gaps from a scale, and is related content closer together than unrelated content?

**Good:** a four to six step scale (e.g. 4, 8, 12, 16, 24, 32, 48) and nothing outside it. Vertical
rhythm where a heading sits closer to its own paragraph than to the one above it. Proximity does the
grouping work so borders and boxes do not have to.

**Usual fixes:** replace one-off pixel values with scale steps; increase the space *between* groups
before decreasing it inside them; give the page more outer margin on mobile than feels necessary;
set a single `gap` on a flex/grid parent instead of margins on children.

**Tell:** margins like `13px`, `7px`, `22px`, and a heading equidistant from the text above and
below it.

## 3. Type

**Ask:** how many sizes, weights, and families are in play? How long is a line of body text?

**Good:** one family (two at most, and only with a reason), three to five sizes, two weights.
Measure between 60 and 75 characters for long-form reading, line height around 1.5 for body and
1.1-1.25 for headings. Numbers in tables use tabular figures.

**Usual fixes:** cap the reading column (`max-width: 65ch`); pick a type scale and round every size
onto it; drop the third weight; increase body line height before increasing body size; left-align
body text (centred paragraphs are hard to read past two lines).

**Tell:** 15 distinct font sizes, a 100%-width paragraph on a 27-inch monitor, or a display font
used for body copy.

## 4. Colour

**Ask:** how many colours are actually used, where do they come from, and does the text pass?

**Good:** a neutral ramp (three to five steps of surface and text), one accent, and semantic colours
only where meaning demands them. Values live in one place — CSS custom properties, a theme file, a
Tailwind config — and nothing hard-codes a hex outside it. Both themes exist if the project claims
to support both.

**Usual fixes:** collect every literal colour and replace with tokens (see `tokens.md`); darken an
accent that fails as link text on white (a brand colour is often unusable for text without
adjustment); use one accent for one meaning; check contrast on the *rendered* page, since
translucent fills composite against whatever is behind them.

**Tell:** a purple-to-blue gradient nobody asked for, six greys within 3% of each other, or text at
`#888` on white (2.9:1 — fails).

## 5. Responsive

**Ask:** does it work at 320px wide, at 200% text, and on a short landscape phone?

**Good:** no horizontal page scroll at any width. Wide content (tables, code blocks, diagrams)
scrolls inside its own `overflow-x: auto` container while the body does not. Layout comes from
`flex-wrap`, `grid` with `auto-fit`/`minmax`, and `clamp()` rather than a breakpoint per device.
Touch targets stay reachable when the layout compresses.

**Usual fixes:** replace fixed widths with `min()`/`max-width`; let a header row wrap instead of
overflowing; move the breakpoint to where the content actually breaks rather than to a device size;
test with the browser's font size set to 200%, which is where most headers fall apart.

**Tell:** a 3px horizontal scrollbar nobody notices, or a nav bar whose last item slides off screen
at 200% text.

## 6. Interaction

**Ask:** can you use it entirely from the keyboard, and does every state say what it is?

**Good:** a visible focus indicator on every focusable element (2px, offset, and not the same colour
as the background); hover and active states that differ; disabled states that explain *why* they are
disabled; hit areas of at least 24px and ideally 44px on touch; forms with real labels, inline
validation, and errors that name the fix rather than the failure.

**Usual fixes:** `:focus-visible` with an outline and `outline-offset`, never `outline: none` with
nothing to replace it; increase button padding rather than font size to reach a hit target; add
`cursor: pointer` only to things that are actually buttons or links; replace "Invalid input" with
"Card number should be 16 digits".

**Tell:** `outline: none` anywhere in the stylesheet with no replacement, or a 16px icon-only button.

## 7. Motion

**Ask:** does each animation tell the user something, and can it be turned off?

**Good:** transitions in the 120-250ms range for state changes, ease-out for things entering.
Movement that explains a relationship (where a panel came from, what just changed). A
`prefers-reduced-motion` rule that removes movement while preserving the state change — not a global
`animation: none` that also kills the feedback.

**Usual fixes:** animate `transform` and `opacity`, not `width`/`height`/`top`/`left`; drop
animation on anything that appears on every page load after the first; cap loops — an infinite pulse
in a header is noise by the third page.

**Tell:** a 600ms ease-in-out on a hover state, or a spinner that animates a box-shadow.

## 8. Slop

See `slop.md`. Ask: if you saw this page with no branding, could you tell which product it belongs
to? If not, that is the finding.

## Writing the report

Group by impact, not by category, and lead with the thing you would fix first. For each finding:

- **What** is wrong, in one sentence, naming the file or component.
- **Why it matters** to a user — slower scanning, a misread, unreachable on a phone, unreadable at
  night. If you cannot name a cost, drop the finding.
- **The fix**, concretely enough to act on: the value, the property, the direction.

Then offer to apply them: all, some, or one at a time.
