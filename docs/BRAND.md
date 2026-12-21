# Solarbeam — Brand Brief (v0, locked 2026-12-21)

Status: mark, palette and voice are locked. There is no product UI yet, so the exports wait for a page. Icon artwork is AI-drawn direction; redraw professionally before a public launch.

## Settled decisions
- **Market and language:** developers who deploy their own apps to bulbasaur, mostly the owner and coding agents. English.
- **Name:** Solarbeam. Domain and trademark checks: not done, since it is an internal tool (see open items).
- **Emoji:** 🌱 a sprout firing a beam of sunlight. Why it fits: Solar Beam gathers sunlight and then fires; Solarbeam waits for CI to pass and then fires the deploy.
- **Personality:** bright and fearless, wrapped in sunlight. Serious states (a failed deploy, a missing secret, a held lock) stay calm and plain; brand moments (the README header, a green deploy summary) carry the beam.
- **Theme base:** dark.

## Palette
Base colour: `#FFB627` (owner's pick; the icon's beam gold reads `#FBAF06`). Ink, Night, Deep, Beam and Glow come from `brandkit.mjs palette`. Leaf is sampled from the sprout's leaves, which cover 5.9% of the icon, too little for the palette's top twelve.

| Token | Hex | Role |
| --- | --- | --- |
| Base | `#FFB627` | the beam: brand moments, links and highlights on dark, chart fills |
| Deep | `#6A2D01` | buttons and badges on dark that carry Beam text |
| Ink | `#040100` | the night ground: page background; text on Base, Leaf and Flare |
| Night | `#2F1300` | raised panels and code blocks on Ink |
| Beam | `#FEFEF8` | body text and headings on Ink, Night and Deep |
| Leaf (accent) | `#7CB20B` | the one accent: success and live states, never body text |
| Flare | `#FF5E3A` | failed deploys and alerts only |
| Glow (mascot) | `#DF7C05` | the halo around the beam and the sprout; artwork only |

Contrast: Beam on Ink = 20.6:1, Beam on Night = 17.1:1, Beam on Deep = 10.4:1, Base on Ink = 11.9:1, Ink on Base = 11.9:1, Base on Night = 9.9:1, Base on Deep = 6.0:1, Leaf on Ink = 8.2:1, Ink on Leaf = 8.2:1, Flare on Ink = 6.8:1, Ink on Flare = 6.8:1, Flare on Night = 5.7:1. Every pair clears 4.5:1. Status colours (Leaf OK, Base running, Flare failed) always come with text: `✓ live`, `● deploying`, `✗ failed`.

## Icon and mascot
- **Mark:** a two-leaf sprout at the bottom centre firing a vertical beam of sunlight to the top edge, with golden sparks drifting up. The leaves are Leaf green, the beam is white-hot at its core with solar gold edges, and the full-bleed ground is Ink. No face. Style: Glow on dark (`styles.md` #2).
- **Files:** `brand/icon-master.png` (1024 px master), `brand/solarbeam-icon.png` (512 px with transparent squircle corners, for the README), `brand/variants/` (the four drafts and their board, #4 chosen), exports in `brand/export/`.
- **Where it appears:** the README header at 160 px, the repo's social preview, and a deploy summary if it ever carries an image. **Never:** without its dark ground (the glow disappears on light), recoloured, with a face added, or beside Pokémon art.

## Wordmark
`solarbeam.` lowercase, extrabold, tight tracking. Base on Ink; Ink on Base for the rare light surface.

## Typography
No product UI yet; GitHub sets the README in its system stack. For any page: one geometric sans (Inter, or the system UI stack) with tabular numbers for durations and counts, and a monospace for commands, logs and secret names. Required glyphs: `·` for the stack line, `→`, `✓`, `✗`, `●`.

## Layout vibe
Reference: the README headers of bulto, liquida and toro (a centred 160 px icon, the name as a centred h1, one bold promise, a stack line, then a rule). Solarbeam keeps that header. For any future page: one dark hero where the beam rises behind the headline, and deploy history that reads like a CI log (app, commit, state, duration) in rows on Night panels.

## Copy tone
Readers are developers, often coding agents, at the moment a deploy matters. Short, active and plain: name the next step, no exclamation marks. The brand voice lives in the promise line; everything else is calm.

- Promise: "Merge to `main`, and the app is live on bulbasaur."
- Failure: "`RESEND_API_KEY` is empty. Add it as a repo secret, then re-run the deploy."

## Open items
1. Redraw the mark as a vector before any public launch, which also gives a true SVG favicon.
2. The name nods to a Pokémon move. Fine for a personal deploy tool; check the trademark before Solarbeam becomes a public product.
3. Nothing uses `brand/export/` yet. Wire `web/` in if Solarbeam ever gets a page.
4. Upload a 1280 × 640 social preview in the repo settings (GitHub has no API for it).
5. A light-ground version of the mark, if it ever has to sit on a light page.
