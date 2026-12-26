import assert from 'node:assert/strict';
import {readFileSync} from 'node:fs';
import {setImmediate} from 'node:timers/promises';
import {test} from 'node:test';
import {isMainThread,parentPort,Worker,workerData} from 'node:worker_threads';
import siteLanguage from '../site/api/site-language.mjs';

const sourceSite = new URL('../site/', import.meta.url);

async function standalonePage({route,saved,source:copyKey}) {
  const html = readFileSync(new URL(route + 'index.html', sourceSite), 'utf8');
  const script = html.match(/src="(\/standalone-language\.js(?:\?[^"]+)?)"/)?.[1];
  assert.ok(script);
  assert.doesNotMatch(html, /class="[^"]*\bisland\b/);
  assert.ok(html.includes(copyKey));

  const textNode = {data: copyKey};
  const main = {dir: 'ltr', querySelectorAll: () => []};
  const document = {
    title: html.match(/<title>([^<]+)<\/title>/)[1],
    documentElement: {lang: 'en', dir: 'ltr'},
    querySelector: selector => selector === '#main' ? main : null,
    querySelectorAll: () => [],
    addEventListener() {},
    createTreeWalker() {
      let remaining = textNode;
      return {nextNode() {const next = remaining; remaining = null; return next;}};
    }
  };
  const window = new EventTarget();
  const localeRequests = [];
  let regionalRequests = 0;
  let events = 0;
  window.addEventListener('hadithly:language', () => events++);

  const globals = {
    document, window,
    navigator: {languages: ['fr-FR', 'en-US'], language: 'fr-FR'},
    localStorage: {getItem(key) {assert.equal(key, 'hadithly.site-language'); return saved;}},
    matchMedia: () => ({matches: true}),
    NodeFilter: {SHOW_TEXT: 4},
    MutationObserver: class {observe() {}},
    async fetch(path) {
      if (path === '/api/site-language') {
        regionalRequests++;
        const response = {
          setHeader() {},
          status(code) { this.code = code; return this; },
          json(body) { this.body = body; }
        };
        siteLanguage({method: 'GET', headers: {'x-vercel-ip-country': 'KZ', 'accept-language': 'fr-FR,en-US'}}, response);
        return {ok: response.code === 200, json: async () => response.body};
      }
      const locale = /^\/locales\/([^/]+)\.json(?:\?[^#]+)?$/.exec(path)?.[1];
      assert.ok(locale, 'unexpected local request: ' + path);
      localeRequests.push(locale);
      const body = JSON.parse(readFileSync(new URL('locales/' + locale + '.json', sourceSite), 'utf8'));
      return {ok: true, json: async () => body};
    }
  };
  for (const [key, value] of Object.entries(globals)) {
    Object.defineProperty(globalThis, key, {configurable: true, writable: true, value});
  }
  await import(new URL(script.slice(1), sourceSite));
  await setImmediate();
  return {
    title: document.title, lang: document.documentElement.lang,
    direction: document.documentElement.dir, mainDirection: main.dir,
    copy: textNode.data, regionalRequests, localeRequests, events
  };
}

function coldStandalonePage(entry) {
  return new Promise((resolve, reject) => {
    const worker = new Worker(new URL(import.meta.url), {workerData: entry});
    let result;
    worker.once('message', value => {result = value;});
    worker.once('error', reject);
    worker.once('exit', code => {
      if (code === 0 && result) resolve(result);
      else reject(new Error('standalone fixture exited without a result: ' + code));
    });
  });
}

if (!isMainThread) parentPort.postMessage(await standalonePage(workerData));
else {
  test('standalone entry keeps a saved language without requesting regional suggestions', async t => {
    const cases = [
      {route: 'support/', saved: 'kk', source: 'Get help with Hadithly.',
        expected: {title: 'Қолдау · Hadithly', lang: 'kk', direction: 'ltr', copy: 'Hadithly бойынша көмек алыңыз.'}},
      {route: 'status/', saved: 'en', source: 'Incident updates',
        expected: {title: 'Status · Hadithly', lang: 'en', direction: 'ltr', copy: 'Incident updates'}},
      {route: 'hadith/', saved: 'ar', source: 'Hadith link',
        expected: {title: 'Open a hadith · Hadithly', lang: 'ar', direction: 'rtl', copy: 'رابط الحديث'}}
    ];
    for (const entry of cases) await t.test(entry.route + entry.saved, async () => {
      assert.deepEqual(await coldStandalonePage(entry), {
        ...entry.expected, mainDirection: entry.expected.direction, regionalRequests: 0,
        localeRequests: entry.saved === 'en' ? [] : [entry.saved], events: 1
      });
    });
  });

  test('standalone entry still uses regional language for missing or invalid saved choices', async t => {
    for (const saved of [null, 'invalid']) await t.test(String(saved), async () => {
      assert.deepEqual(await coldStandalonePage({route: 'support/', saved, source: 'Get help with Hadithly.'}), {
        title: 'Қолдау · Hadithly', lang: 'kk', direction: 'ltr', mainDirection: 'ltr',
        copy: 'Hadithly бойынша көмек алыңыз.', regionalRequests: 1,
        localeRequests: ['kk'], events: 1
      });
    });
  });
}
