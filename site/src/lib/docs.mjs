// What each website page is made of, and the repository docs it reads at build time.
// Text on the doc pages comes from the docs; the few sentences written here only frame it.

import { readFileSync } from 'node:fs';
import { join } from 'node:path';
import {
  escapeHtml,
  extractSection,
  formatDate,
  slugify,
  splitChangelog,
  splitSections,
} from './content.mjs';
import { createRenderer } from './markdown.mjs';

export const SITE_NAME = 'Gauge';
export const REPO_URL = 'https://github.com/kevalgangani/gauge';

// Astro builds from site/, so the repository root is its parent. (A path from import.meta.url
// would point into the bundled output instead.)
const ROOT = join(process.cwd(), '..');

/** A repository file, read at build time. */
export function readDoc(file) {
  return readFileSync(join(ROOT, file), 'utf8');
}

/** Repository files that have their own page, mapped to the page path. */
export const REPO_PAGES = {
  'README.md': '',
  'CHANGELOG.md': 'changelog/',
  'SECURITY.md': 'security/',
  'ACCESSIBILITY.md': 'accessibility/',
  'CONTRIBUTING.md': 'contributing/',
};

/** Site navigation, in order. */
export const NAV = [
  { path: 'features/', label: 'Features' },
  { path: 'download/', label: 'Download' },
  { path: 'privacy/', label: 'Privacy' },
  { path: 'faq/', label: 'FAQ' },
  { path: 'changelog/', label: 'Changelog' },
];

/** Pages linked from the footer only, besides NAV. */
export const FOOTER_EXTRA = [
  { path: 'accessibility/', label: 'Accessibility' },
  { path: 'security/', label: 'Security' },
  { path: 'contributing/', label: 'Contributing' },
];

/** Questions for the FAQ page and its FAQPage structured data. Answers are plain text. */
export const FAQ = [
  {
    q: 'Is Gauge free?',
    a: 'Yes. Gauge is free and open source under the MIT licence. There is no paid tier and no account.',
  },
  {
    q: 'Which Macs does Gauge run on?',
    a: 'Apple Silicon Macs (M1 and later) running macOS 14 Sonoma or later. Intel Macs are not supported.',
  },
  {
    q: 'Does Gauge collect any data?',
    a: 'No. Gauge has no analytics and no crash reporting. Readings and history stay on your Mac. Its only network requests are update checks, an optional public IP lookup and optional link previews, which open the links you copy. Each needs your consent.',
  },
  {
    q: 'Can Gauge show CPU temperature and fan speed on an M-series Mac?',
    a: "Yes. Gauge shows the hottest CPU, GPU or SoC temperature and the fastest fan's speed, and lists the temperatures by part and every fan in its Sensors dropdown. Click a part to see each of its sensors.",
  },
  {
    q: 'Can I see network upload and download speed in the menu bar?',
    a: 'Yes. The Network item shows download and upload speeds, and its dropdown adds a history graph, each adapter, your addresses and the apps that move the most data.',
  },
  {
    q: 'Can Gauge control the volume of each app?',
    a: "Yes. The Sound module sets each app's volume from 0% to 200%, can send an app to a different output, and mutes every microphone at once with Mic Mute. App volumes need macOS 14.2 or later and hold while Gauge runs.",
  },
  {
    q: 'How long does Gauge keep history?',
    a: 'Up to 30 days of readings of the modules shown in the menu bar, in a file on your Mac only. You can clear it or turn history off in Settings.',
  },
  {
    q: 'Does Clipboard save my passwords?',
    a: "Clipboard is off until you turn it on. It doesn't save what an app marks as private, as password managers usually do, or what you copy in Passwords, Keychain Access and 1Password. Copies from your other devices are saved too, and the list of apps may not keep them out. It hides other text that looks like a password, but can't recognise every one, such as one within a longer text, a link or an image. Gauge doesn't encrypt the history, which is kept on your Mac only.",
  },
  {
    q: 'How do I update Gauge?',
    a: 'Gauge checks for updates with Sparkle once you allow it, on its second launch. You can change this, or check now, in Settings › About.',
  },
  {
    q: 'Which languages does Gauge speak?',
    a: "English, German, French, Spanish, Brazilian Portuguese, Hindi, Japanese and Simplified Chinese. It follows your Mac's language. If a word is wrong, you can report it in Settings › About.",
  },
  {
    q: 'Is Gauge signed and notarized?',
    a: 'Yes. Releases are signed with an Apple Developer ID and notarized by Apple, and every release is built from the tagged source by a public GitHub Actions workflow.',
  },
  {
    q: 'Does Gauge work with VoiceOver?',
    a: 'Every menu bar item has a label and a live value for VoiceOver, and the history charts can be played as sound with Audio Graphs. The accessibility page has the details and known limits.',
  },
];

/** The newest release in the changelog, or null when there is none. */
export function latestRelease(changelog = readDoc('CHANGELOG.md')) {
  return (
    splitChangelog(changelog).releases.find(
      (release) => release.version.toLowerCase() !== 'unreleased',
    ) ?? null
  );
}

function requireSection(markdown, title, file) {
  const body = extractSection(markdown, title, 2);
  if (body === null) throw new Error(`${file} has no "## ${title}" section`);
  return body;
}

function renderer() {
  return createRenderer({ repoUrl: REPO_URL, pages: REPO_PAGES, base: '../' });
}

function section(md, title, id, markdown) {
  return `<section>${md.heading(2, escapeHtml(title), id)}${md.render(markdown)}</section>`;
}

/** A doc without its `# Title` line and without the named `##` sections. */
function renderDoc(md, markdown, skip = [], extra = []) {
  const { preamble, sections } = splitSections(markdown.replace(/^#\s+.*\n/, ''), 2);
  return [
    preamble ? md.render(preamble) : '',
    ...sections
      .filter(({ title }) => !skip.includes(title))
      .map(({ title, body }) => section(md, title, slugify(title), body)),
    ...extra.map((build) => build(md)),
  ].join('\n');
}

function result(md, html) {
  return { html, headings: md.headings().filter((heading) => heading.level === 2) };
}

/** The Download page body: README's Install and Build from source sections. */
export function downloadPage() {
  const readme = readDoc('README.md');
  const md = renderer();
  return result(
    md,
    [
      section(md, 'Install', 'install', requireSection(readme, 'Install', 'README.md')),
      section(
        md,
        'Build from source',
        'build-from-source',
        requireSection(readme, 'Build from source', 'README.md'),
      ),
      section(
        md,
        'Updates',
        'updates',
        'Gauge checks for updates with [Sparkle](https://sparkle-project.org) once you allow it, and installs one when you say so. See [what changed in each version](site:changelog/).',
      ),
    ].join('\n'),
  );
}

/** The Privacy page body: README's Privacy section. */
export function privacyPage() {
  const md = renderer();
  return result(
    md,
    [
      md.render(requireSection(readDoc('README.md'), 'Privacy', 'README.md')),
      section(
        md,
        'Security',
        'security',
        'To report a security problem privately, follow the [security policy](site:security/).',
      ),
    ].join('\n'),
  );
}

/** The Changelog page body: every release, newest first. */
export function changelogPage() {
  const { intro, releases, links } = splitChangelog(readDoc('CHANGELOG.md'));
  const md = renderer();
  const definitions = Object.entries(links)
    .map(([label, url]) => `[${label}]: ${url}`)
    .join('\n');
  const parts = releases.map((release) => {
    const unreleased = release.version.toLowerCase() === 'unreleased';
    const tagUrl = `${REPO_URL}/releases/tag/v${release.version}`;
    const meta = unreleased
      ? '<p class="release-meta">Changes not in a release yet.</p>'
      : `<p class="release-meta">${release.date ? `Released ${escapeHtml(formatDate(release.date))}. ` : ''}<a href="${escapeHtml(tagUrl)}">Release ${escapeHtml(release.version)} on GitHub</a></p>`;
    const title = unreleased ? 'Unreleased' : `Version ${escapeHtml(release.version)}`;
    return `<section class="release">${md.heading(2, title, unreleased ? 'unreleased' : release.version)}${meta}${md.render(`${release.body}\n\n${definitions}`)}</section>`;
  });
  return result(md, `${md.render(intro)}\n${parts.join('\n')}`);
}

export function securityPage() {
  const md = renderer();
  return result(
    md,
    renderDoc(
      md,
      readDoc('SECURITY.md'),
      ['Privacy'],
      [
        (r) =>
          section(
            r,
            'Privacy',
            'privacy',
            'Gauge has no telemetry. The [privacy page](site:privacy/) lists every network request it makes.',
          ),
      ],
    ),
  );
}

export function accessibilityPage() {
  const md = renderer();
  return result(md, renderDoc(md, readDoc('ACCESSIBILITY.md')));
}

export function contributingPage() {
  const md = renderer();
  return result(
    md,
    renderDoc(
      md,
      readDoc('CONTRIBUTING.md'),
      ['Maintainer note: social preview'],
      [
        (r) =>
          section(
            r,
            'Code of conduct',
            'code-of-conduct',
            'Everyone taking part is expected to follow the [code of conduct](CODE_OF_CONDUCT.md).',
          ),
      ],
    ),
  );
}
