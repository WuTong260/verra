// "用作第二块屏幕": the viewer asks for a display in its screen's shape (test mode
// records the request instead of adding a real one), and turning it off asks for it to go.

import { Host, expectVideo, test, expect } from './harness.mjs';

const it = test.extend({
  host: async ({}, use) => {
    const host = await new Host().start();
    await use(host);
    await host.stop();
  },
});

async function requests(host) {
  return (await host.get('/test/records?kind=extend')).records;
}

it('asks for a display in this screen\'s shape, then removes it', async ({ browser, host }) => {
  const page = await (await browser.newContext({ viewport: { width: 1180, height: 820 }, deviceScaleFactor: 2 })).newPage();
  await page.goto(host.url());
  await expectVideo(page);
  await page.locator('#btn-displays').dispatchEvent('click');
  const item = page.locator('.panel:not(.hidden) button', { hasText: '用作第二块屏幕' });
  await expect(item).toHaveAttribute('aria-checked', 'false');
  await item.dispatchEvent('click');
  await expect.poll(() => requests(host)).toEqual([{ size: [2360, 1640], hidpi: true }]);

  await page.locator('#btn-displays').dispatchEvent('click');
  await expect(item).toHaveAttribute('aria-checked', 'true');
  await item.dispatchEvent('click');
  await expect.poll(() => requests(host)).toEqual([{ size: [2360, 1640], hidpi: true }, { size: null, hidpi: false }]);
});

it('is the owner\'s alone: a guest link doesn\'t offer it', async ({ browser, host }) => {
  const made = JSON.parse(host.cli('link', '--json', '--for', '1h'));
  const page = await (await browser.newContext()).newPage();
  await page.goto(`${host.base}/#l=${made.url.match(/#l=([0-9a-f]{32})$/)[1]}`);
  await expectVideo(page);
  await page.locator('#btn-displays').dispatchEvent('click');
  await expect(page.locator('.panel:not(.hidden) button', { hasText: '自动' })).toBeVisible();
  await expect(page.locator('.panel:not(.hidden) button', { hasText: '用作第二块屏幕' })).toHaveCount(0);
});

it('fits the owner’s full viewport and follows height, rotation and split-view changes', async ({ browser, host }) => {
  const page = await (await browser.newContext({ viewport: { width: 1180, height: 820 }, deviceScaleFactor: 2 })).newPage();
  await page.goto(host.url());
  await expectVideo(page);
  const fitRequests = async () => (await host.get('/test/fit')).requests;
  const sizes = [[2360, 1640]];

  await page.locator('#btn-displays').dispatchEvent('click');
  await page.getByRole('menuitemradio', { name: /随窗口自动适配/ }).dispatchEvent('click');
  await expect.poll(fitRequests).toEqual(sizes);

  for (const { viewport, size } of [
    { viewport: { width: 1180, height: 900 }, size: [2360, 1800] },
    { viewport: { width: 820, height: 1180 }, size: [1640, 2360] },
    { viewport: { width: 636, height: 1180 }, size: [1272, 2360] },
  ]) {
    await page.setViewportSize(viewport);
    sizes.push(size);
    await expect.poll(fitRequests).toEqual(sizes);
  }
  await page.reload();
  sizes.push([1272, 2360]);
  await expect.poll(fitRequests).toEqual(sizes);

  await page.locator('#btn-displays').dispatchEvent('click');
  await page.getByRole('menuitemradio', { name: /^自动/ }).dispatchEvent('click');
  await expect.poll(fitRequests).toEqual([...sizes, null]);
});

it('never applies an automatic fit carried over into a guest tab', async ({ page, host }) => {
  const made = JSON.parse(host.cli('link', '--json', '--for', '1h'));
  await page.addInitScript(() => sessionStorage.setItem('glass.fit', 'fit:screen'));
  await page.goto(made.url);
  await expectVideo(page);
  await page.locator('#btn-displays').dispatchEvent('click');
  await expect(page.getByRole('menuitemradio', { name: /随窗口自动适配/ })).toHaveCount(0);
  await expect(page.getByRole('menuitemradio', { name: /^自动/ })).toHaveAttribute('aria-checked', 'true');
  await expect.poll(async () => (await host.get('/test/fit')).requests).toEqual([]);
});

it('grants owner Fit access to a paired --owner link and revokes it individually', async ({ browser, host }) => {
  const made = JSON.parse(host.cli('link', '--json', '--for', '1h', '--owner'));
  const code = made.url.match(/#l=([0-9a-f]{32})$/)[1];
  const page = await (await browser.newContext({ viewport: { width: 1180, height: 820 }, deviceScaleFactor: 2 })).newPage();
  await page.goto(`${host.base}/#l=${code}`);
  await expectVideo(page);
  await page.locator('#btn-displays').dispatchEvent('click');
  await page.getByRole('menuitemradio', { name: /随窗口自动适配/ }).dispatchEvent('click');
  await expect.poll(async () => (await host.get('/test/fit')).requests).toEqual([[2360, 1640]]);

  const { passes } = JSON.parse(host.cli('link', '--list', '--json'));
  expect(passes).toHaveLength(1);
  expect(passes[0].scope.owner).toBe(true);

  host.cli('link', '--revoke', passes[0].id);
  await expect.poll(() => JSON.parse(host.cli('link', '--list', '--json')).passes).toEqual([]);
  await expect.poll(() => page.locator('#hud > div').first().textContent(), { timeout: 10_000 }).not.toContain('connected');
});
