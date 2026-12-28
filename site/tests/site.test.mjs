// Tests for the website. The helper tests run anywhere; the page tests read the built site,
// so run `npm run build` first (CI does). Run: npm test --prefix site

import assert from 'node:assert/strict';
import { existsSync, readFileSync, readdirSync } from 'node:fs';
import { join, relative } from 'node:path';
import { test } from 'node:test';
import { resolveInternalHref, rewriteHref, splitChangelog } from '../src/lib/content.mjs';
import { safeHtml } from '../src/lib/markdown.mjs';

const SITE = new URL('..', import.meta.url).pathname;
const ROOT = join(SITE, '..');
const DIST = join(SITE, 'dist');
const BASE = '/gauge/';
const changelog = readFileSync(join(ROOT, 'CHANGELOG.md'), 'utf8');
const repo = {
  repoUrl: 'https://github.com/o/r',
  pages: { 'README.md': '', 'CHANGELOG.md': 'changelog/' },
  base: '../',
};

test('rewriteHref maps repo files, GitHub-relative links and unsafe schemes', () => {
  assert.equal(rewriteHref('CHANGELOG.md', repo), '../changelog/');
  assert.equal(rewriteHref('README.md#privacy', repo), '../#privacy');
  assert.equal(
    rewriteHref('docs/ARCHITECTURE.md', repo),
    'https://github.com/o/r/blob/main/docs/ARCHITECTURE.md',
  );
  assert.equal(rewriteHref('../../releases', repo), 'https://github.com/o/r/releases');
  assert.equal(rewriteHref('site:faq/', repo), '../faq/');
  assert.equal(rewriteHref('javascript:alert(1)', repo), null);
  assert.equal(rewriteHref('https://example.com', repo), 'https://example.com');
});

test('raw HTML in the docs is escaped except the collapsible-section tags', () => {
  assert.equal(
    safeHtml('<details><summary><b>Hi</b></summary>'),
    '<details><summary><b>Hi</b></summary>',
  );
  assert.equal(safeHtml('<script>alert(1)</script>'), '&lt;script&gt;alert(1)&lt;/script&gt;');
  assert.equal(
    safeHtml('<details open onclick="x()">'),
    '&lt;details open onclick=&quot;x()&quot;&gt;',
  );
});

test('the changelog splits into releases and the latest is a real version', () => {
  const { releases } = splitChangelog(changelog);
  assert.ok(releases.length > 1);
  assert.match(releases.find((r) => r.version !== 'Unreleased').version, /^\d+\.\d+\.\d+/);
});

// The built site ---------------------------------------------------------------------------

function pages() {
  return readdirSync(DIST, { withFileTypes: true, recursive: true })
    .filter((entry) => entry.isFile() && entry.name.endsWith('.html'))
    .map((entry) => relative(DIST, join(entry.parentPath, entry.name)));
}

const built = existsSync(join(DIST, 'index.html'));
const meta = (html, name) => html.match(new RegExp(`<meta name="${name}" content="([^"]*)"`))?.[1];

test('every page has one h1, a search-sized title and description, and a canonical link', {
  skip: !built && 'run npm run build first',
}, () => {
  const titles = new Set();
  for (const file of pages()) {
    const html = readFileSync(join(DIST, file), 'utf8');
    const title = html.match(/<title>([^<]*)<\/title>/)?.[1] ?? '';
    const description = meta(html, 'description') ?? '';
    assert.equal((html.match(/<h1[\s>]/g) ?? []).length, 1, `${file}: one h1`);
    assert.ok(
      title.length > 10 && title.length <= 65,
      `${file}: title is ${title.length} characters`,
    );
    assert.ok(
      description.length >= 70 && description.length <= 160,
      `${file}: description is ${description.length} characters`,
    );
    assert.ok(!titles.has(title), `${file}: title repeats another page's`);
    titles.add(title);
    if (file === '404.html') assert.match(html, /<meta name="robots" content="noindex">/);
    else
      assert.match(
        html,
        /<link rel="canonical" href="https:\/\/[^"]+\/gauge\/[^"]*">/,
        `${file}: canonical`,
      );
  }
});

test('every internal link and anchor points at something in the built site', {
  skip: !built && 'run npm run build first',
}, () => {
  const files = pages();
  const ids = new Map(
    files.map((file) => [
      file,
      new Set(
        [...readFileSync(join(DIST, file), 'utf8').matchAll(/\sid="([^"]+)"/g)].map((m) => m[1]),
      ),
    ]),
  );
  const problems = [];
  for (const file of files) {
    const html = readFileSync(join(DIST, file), 'utf8');
    for (const [, raw] of html.matchAll(/\s(?:href|src)="([^"]*)"/g)) {
      const href = raw.replace(/&amp;/g, '&');
      if (href.startsWith('#')) {
        if (href.length > 1 && !ids.get(file).has(decodeURIComponent(href.slice(1))))
          problems.push(`${file}: ${href}`);
        continue;
      }
      const local = href.startsWith(BASE) ? href.slice(BASE.length) : href;
      const target = resolveInternalHref(href.startsWith(BASE) ? '' : file, local);
      if (!target) continue;
      if (!target.file || !existsSync(join(DIST, target.file))) problems.push(`${file}: ${href}`);
      else if (
        target.fragment &&
        ids.has(target.file) &&
        !ids.get(target.file).has(decodeURIComponent(target.fragment))
      )
        problems.push(`${file}: ${href} (no such anchor)`);
    }
  }
  assert.deepEqual(problems, []);
});

test('the home page carries the app’s structured data with the current version', {
  skip: !built && 'run npm run build first',
}, () => {
  const html = readFileSync(join(DIST, 'index.html'), 'utf8');
  const json = JSON.parse(
    html.match(/<script type="application\/ld\+json">([\s\S]*?)<\/script>/)[1],
  );
  const app = json['@graph'].find((node) => node['@type'] === 'SoftwareApplication');
  const latest = splitChangelog(changelog).releases.find((r) => r.version !== 'Unreleased').version;
  assert.equal(app.softwareVersion, latest);
  assert.ok(existsSync(join(DIST, 'sitemap-index.xml')), 'sitemap');
});
