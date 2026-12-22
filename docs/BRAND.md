# Solarbeam — Brand Brief (v1, locked 2026-12-22)

Status: mark, palette and voice are locked. There is no product UI yet, so the exports wait for a page. Icon artwork is AI-drawn direction; redraw as vector before a public launch.

## Settled decisions
- **Market and language:** developers who deploy their own apps to bulbasaur, mostly the owner and coding agents. English.
- **Name:** Solarbeam. Domain and trademark checks: not done, since it is an internal tool (see open items).
- **Mark concept:** a luminous horizon orb — deep twilight cobalt at the top transitioning through a bright horizon line of light into warm solar amber and tangerine below, on a clean mist-white ground. No mascot, no face, no eyes. Why it fits: calm before the deploy, bright solar horizon when `main` ships.
- **Personality:** bright and fearless, wrapped in sunlight. Serious states (a failed deploy, a missing secret, a held lock) stay calm and plain; brand moments (the README header, a green deploy summary) carry the beam.
- **Theme base:** dark (with a light-ground squircle mark that reads cleanly on both light and dark GitHub READMEs).

## Palette
Extracted from `brand/icon-master.png` via `brandkit.py palette` (dominant colours: Mist `#F6F6F9`, Horizon `#FD8617`, Twilight `#3475E2`, Sky Mist `#8FB2EA`, Sunlit `#FBD06E`, Base `#FDB332`).

| Token | Hex | Role |
| --- | --- | --- |
| Base | `#FDB332` | solar amber: brand moments, links and highlights on dark, chart fills |
| Horizon (artwork) | `#FD8617` | lower orb glow and warm accents in artwork |
| Twilight | `#3475E2` | upper orb sky; artwork and light-surface accents |
| Sky | `#6BA1F5` | links and secondary highlights on dark surfaces |
| Deep | `#1F3B73` | buttons and badges on dark that carry Beam text |
| Ink | `#0D111A` | the night ground: page background; text on Base, Leaf and Flare |
| Night | `#171D2B` | raised panels and code blocks on Ink |
| Beam | `#F6F6F9` | body text and headings on Ink, Night and Deep; the icon's mist ground |
| Leaf (accent) | `#7CB20B` | success and live states, never body text |
| Flare | `#FF6A3D` | failed deploys and alerts only |

Contrast: Beam on Ink = 17.5:1, Beam on Night = 15.6:1, Beam on Deep = 10.1:1, Base on Ink = 10.5:1, Ink on Base = 10.5:1, Base on Night = 9.4:1, Sky on Ink = 7.2:1, Sky on Night = 6.4:1, Leaf on Ink = 7.4:1, Ink on Leaf = 7.4:1, Flare on Ink = 6.6:1, Ink on Flare = 6.6:1. Every pair clears 4.5:1. Status colours (Leaf OK, Base running, Flare failed) always come with text: `✓ live`, `● deploying`, `✗ failed`.

## Icon and mark
- **Mark:** a sculptural, softly airbrushed horizon orb on a clean `#F6F6F9` mist-white ground — twilight cobalt (`#3475E2`) above, blazing solar gold (`#FDB332`) to tangerine (`#FD8617`) below, divided by a crisp glowing curved horizon beam. No face, no eyes, no mascot.
- **Files:** `brand/icon-master.png` (1024 px full-bleed square master), `brand/solarbeam-icon.png` (512 px with transparent squircle corners, for the README), `brand/variants/` (the four non-mascot sculptural drafts and their board, #3 Horizon Orb chosen), exports in `brand/export/`.
- **Where it appears:** the README header at 160 px, the repo's social preview, and a deploy summary if it ever carries an image. **Never:** add eyes or a face, recolour the horizon gradient, or place beside Pokémon art.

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
5. A dark-ground variant of the mark (`icon-master-dark.png`), if a dark-mode iOS/macOS app icon is ever needed.
