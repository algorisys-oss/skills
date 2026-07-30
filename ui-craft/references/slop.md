# AI-design tells

The failure mode of a generated interface is not ugliness. It is anonymity: a page that could belong
to any product, assembled from the same handful of moves that every model reaches for first. This
list is what to look for and what to do instead.

The test: **cover the logo and the copy. Could you tell which product this is?** If not, that is the
finding, and the fixes below are where to start.

## Colour

| Tell | Instead |
|---|---|
| Purple-to-blue (or teal-to-indigo) gradient on the hero, the button, and the icon | One flat brand colour; a gradient only if the brand has one |
| "AI beige": `#fafafa` surfaces, `#e5e5e5` borders, `#666` text, everywhere | Commit to a real neutral ramp with a temperature (warm or cool), and let surfaces differ enough to read |
| Six greys within 3% of each other | Three surface steps and two text steps, named by role |
| Accent used for links, buttons, warnings, and decoration at once | One accent, one meaning |
| Glassmorphism (`backdrop-filter` + translucent white) as the default panel | Solid surfaces; save translucency for something actually layered over content |

## Type

| Tell | Instead |
|---|---|
| Inter (or the framework default) at three weights and nothing else | Any deliberate choice, including Inter *chosen* rather than defaulted, with a second family for a real reason |
| Italic serif pull-quote dropped into a sans page | Either commit to the serif in the type system or do not use it |
| Gradient text on a heading | Solid colour; gradient text usually fails contrast and always dates |
| Centred paragraphs of body copy | Left-aligned body, centred only for short display lines |
| `text-4xl font-bold` on every heading level | A real scale with distinct steps |

## Layout

| Tell | Instead |
|---|---|
| Everything centred in a `max-w-4xl` column with equal vertical gaps | Vary rhythm: tight groups, generous breaks between sections |
| Three feature cards, each with an icon, a three-word title, and two lines of filler | Content that says something specific, in whatever shape it needs |
| Cards inside cards inside a bordered section | Space and background, then a border only if grouping still is not clear |
| `shadow-xl` on everything raised | One or two elevation levels, subtle, consistent |
| Rounded corners on absolutely everything including the page container | Pick a radius, apply it to controls and surfaces, leave the page alone |
| A 12-column grid used to place three items | Flex with a gap |

## Content and copy

| Tell | Instead |
|---|---|
| "Get Started" / "Learn More" as the only two buttons | Say what happens: "Create an account", "Read the docs" |
| Lorem ipsum, or worse, plausible fake data left in | Real content, or content that admits it is a placeholder |
| Emoji as section icons (🚀 ✨ 🎯) | An icon set, or no icons |
| "Seamlessly", "powerful", "unlock", "elevate", "supercharge" | Say the specific thing the product does |
| A hero headline that describes a category, not this product | The one sentence a user would repeat to a colleague |
| Stat blocks with invented numbers (99.9%, 10x, 5000+) | Numbers you can source, or no stat block |

## Interaction

| Tell | Instead |
|---|---|
| Hover states that only change opacity | Change something structural: background, border, elevation, colour |
| Everything transitions at 300ms ease-in-out | 120-250ms, ease-out for entrances, and only where it says something |
| Skeleton loaders on content that arrives in 40ms | Show the content |
| Toast for every action including successful ones the user can already see | Toast for what is off-screen or asynchronous |
| A modal for something that fits inline | Inline it |

## Structure

| Tell | Instead |
|---|---|
| Hero, features, testimonials, pricing, CTA, in that order, on a product that has no testimonials | The sections this product actually needs, in the order this audience needs them |
| An empty state that says "No items yet" and nothing else | Say what this is for and give the action that creates the first one |
| A dashboard opening with four stat tiles nobody asked for | Lead with what the user came to do |

## What this list is not

It is not a ban on any of these individually. A gradient can be right, a card grid can be right,
Inter is a good typeface. The tell is the **combination arriving by default** — every one of these
choices made because it was the first thing to hand rather than because the product needed it.

When you find a page that trips six of these, do not fix them one at a time. Say plainly that the
page reads as generic, name the two or three moves doing most of the damage, and ask what the
product actually is. One real fact about the product usually replaces four of these choices at once.
