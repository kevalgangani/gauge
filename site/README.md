# Gauge website

The site at <https://kevalgangani.github.io/gauge/>, built with [Astro](https://astro.build) and Tailwind CSS in a light style after Apple's own pages: white and light grey sections, semibold headlines, blue pill buttons.

- `src/pages/`: one file per page. Changelog, Download, Privacy, Security, Accessibility and Contributing read the repository docs at build time (`src/lib/docs.mjs`), so they never go stale. A renamed `##` section in README.md fails the build.
- `src/components/liquid-glass/`: GlassCard, GlassTabs, GlassAccordion and GlassBadge (and what they need), copied unchanged from [liquid-glass](https://github.com/bilalgursen/liquid-glass) (MIT; see its `LICENSE` for the commit). They draw with WebGL2 and fall back to plain CSS without it.
- `src/components/glass/`: the home page's glass parts: `GlassMenuBar` (the hero's menu bar), `FeatureTour` (glass tabs and caption over Gauge's screens), `GlassNew` (the badge) and `GlassFaq`. Glass needs colour behind it, so they sit on `.pastel` panels. Buttons are the plain CSS `.pill`, links the `.more` class (`src/styles/global.css`).
- `src/assets/`: pictures of the app, converted to WebP at build time. `python3 scripts/draw-docs-pictures.py --scratch DIR` draws them again when the app's look changes, together with the README's.
- `public/`: files served as they are (icons, `robots.txt`, `llms.txt`, the social image).

```bash
pnpm install
pnpm dev          # http://localhost:4321/gauge/
pnpm build        # into dist/
pnpm check        # format and lint, with Biome; fails on warnings too
pnpm format       # formats, sorts imports and fixes what is safe to fix
pnpm test         # helpers, then the built pages: titles, descriptions, canonical links, broken links
```

The rules are in `biome.jsonc`. Biome formats and checks only the script of an `.astro` page, not its markup, and leaves `liquid-glass` alone.

Needs Node 22.23.4 or later. `.github/workflows/pages.yml` checks, builds, tests and deploys it when `site/` or one of the docs changes on main.
