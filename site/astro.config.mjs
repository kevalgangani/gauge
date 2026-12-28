// The Gauge website: static pages for GitHub Pages at https://kevalgangani.github.io/gauge/.
// Pages that come from repository docs (README, CHANGELOG, SECURITY, ACCESSIBILITY,
// CONTRIBUTING) read them at build time through src/lib/docs.mjs, so they never go stale.

import react from '@astrojs/react';
import sitemap from '@astrojs/sitemap';
import tailwindcss from '@tailwindcss/vite';
import { defineConfig } from 'astro/config';

export default defineConfig({
  site: process.env.SITE_ORIGIN || 'https://kevalgangani.github.io',
  base: process.env.SITE_BASE || '/gauge',
  trailingSlash: 'always',
  build: { format: 'directory', assets: 'assets/_astro' },
  integrations: [react(), sitemap({ filter: (page) => !page.includes('/404') })],
  vite: { plugins: [tailwindcss()] },
});
