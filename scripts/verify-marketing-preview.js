// Run with playwright-cli -s=hadithly-d run-code --filename scripts/verify-marketing-preview.js.
// Start the local preview on 127.0.0.1:8787 first.
async (page) => {
  const base = 'http://127.0.0.1:8787';
  const paths = ['/', '/waitlist/', '/release-notes/', '/credits/', '/privacy/', '/terms/',
    '/support/', '/delete-account/', '/status/', '/hadith/'];
  const results = [];
  const errors = [];
  page.on('pageerror', error => errors.push(error.message));
  await page.route('https://**/*', route => route.abort());
  await page.route('**/operations-config.js', route => route.fulfill({
    contentType: 'text/javascript', body: 'window.HADITHLY_OPERATIONS={enabled:false};'
  }));
  await page.emulateMedia({reducedMotion: 'reduce'});
  for (const width of [1440, 768, 390, 320]) {
    await page.setViewportSize({width, height: 1000});
    for (const path of paths) {
      const response = await page.goto(base + path);
      if (!response.ok()) throw new Error(path + ': HTTP ' + response.status());
      await page.locator('main').waitFor();
      const faults = await page.evaluate(() => {
        const issues = [];
        if (document.documentElement.scrollWidth > innerWidth) issues.push('horizontal overflow');
        if (document.querySelectorAll('main').length !== 1) issues.push('main landmark');
        if ([...document.querySelectorAll('h1')].filter(heading => heading.getClientRects().length).length !== 1) {
          issues.push('page heading');
        }
        for (const img of document.images) if (!img.hasAttribute('alt')) issues.push('missing image alternative');
        for (const field of document.querySelectorAll('input:not([type=hidden]),textarea,select')) {
          if (field.closest('[hidden],[aria-hidden=true]')) continue;
          if (!field.labels?.length && !field.getAttribute('aria-label')) issues.push('unlabelled input');
        }
        for (const link of document.querySelectorAll('a[href^="#"]')) {
          if (link.getClientRects().length && !document.getElementById(link.hash.slice(1))) {
            issues.push('missing anchor ' + link.hash);
          }
        }
        return issues;
      });
      if (faults.length) throw new Error(width + ' ' + path + ': ' + faults.join(', '));
      results.push({width, path, result: 'passed'});
    }
  }
  await page.setViewportSize({width: 390, height: 844});
  await page.goto(base + '/');
  await page.keyboard.press('Tab');
  if (await page.locator(':focus').innerText() !== 'Skip to content') {
    throw new Error('Skip link is not first in keyboard order');
  }
  await page.keyboard.press('Enter');
  if (await page.locator(':focus').getAttribute('id') !== 'main') throw new Error('Skip link did not move focus to main');
  if (await page.locator('.home-preloader').getAttribute('data-active') !== null) {
    throw new Error('Reduced motion did not skip the preloader');
  }
  const nav = page.getByRole('navigation', {name: 'Main navigation'});
  for (const [label, path] of [['Waitlist', '/waitlist/'], ['Release notes', '/release-notes/'], ['Home', '/']]) {
    await nav.getByRole('link', {name: label, exact: true}).click();
    await page.waitForURL(base + path);
    if (await nav.getByRole('link', {name: label, exact: true}).getAttribute('aria-current') !== 'page') {
      throw new Error('Dock selection does not match ' + path);
    }
  }
  await page.goto(base + '/privacy/');
  const consent = page.getByRole('checkbox', {name: 'Send page error reports'});
  await consent.check();
  if (!await consent.isChecked()) throw new Error('Consent control did not check');
  await consent.uncheck();
  if (await consent.isChecked()) throw new Error('Consent control did not clear');
  const analytics = page.getByRole('button', {name: /website analytics/i});
  await analytics.click();
  if (await page.locator('#website-analytics-opt-out-status').innerText() !== 'Website analytics is off in this browser.') {
    throw new Error('Website analytics opt-out did not persist');
  }
  for (const path of ['/privacy/', '/terms/', '/credits/', '/support/', '/delete-account/', '/status/', '/hadith/']) {
    await page.goto(base + path);
    await page.evaluate(() => { document.documentElement.style.fontSize = '200%'; });
    if (await page.evaluate(() => document.documentElement.scrollWidth > innerWidth)) {
      throw new Error('Text scaling overflow: ' + path);
    }
  }
  if (errors.length) throw new Error(errors.join('\n'));
  return {results, keyboard: 'passed', navigation: 'passed', consentControls: 'passed',
    reducedMotion: 'passed', textScaling: 'passed', pageErrors: errors};
}
