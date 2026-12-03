import { Host, expect, test, hudText } from './harness.mjs';

const relay = process.env.VERRA_TEST_RELAY;
test.skip(!relay || !/^http:\/\/127\.0\.0\.1:\d+$/.test(relay), 'A local Verra Worker is required');

test('signed signaling pairs an iPad viewport, reopens its PWA entry, and revokes the device', async ({ browser }) => {
  const host = await new Host({ env: { VERRA_RELAY_URL: relay } }).start();
  try {
    const page = await (await browser.newContext({ viewport: { width: 1180, height: 820 }, deviceScaleFactor: 2 })).newPage();
    await page.goto(relay);
    await expect(page.getByRole('heading', { name: '澄镜' })).toBeVisible();

    host.cli('remote', 'on');
    await expect.poll(async () => {
      const status = JSON.parse(host.cli('status', '--json'));
      return status.status?.remote;
    }, { timeout: 12_000 }).toBe('ready');
    const paired = JSON.parse(host.cli('link', '--anywhere', '--owner', '--json'));
    const pairedUrl = new URL(paired.url);
    expect(pairedUrl.pathname).toBe('/app/');
    expect(pairedUrl.searchParams.get('r')).toHaveLength(87);
    await page.goto(paired.url);
    await expect.poll(() => hudText(page), { timeout: 20_000 }).toContain('640×360');
    await page.locator('#btn-displays').dispatchEvent('click');
    await page.getByRole('menuitemradio', { name: /随窗口自动适配/ }).dispatchEvent('click');
    await expect.poll(async () => (await host.get('/test/fit')).requests).toContainEqual([2360, 1640]);

    await page.goto(pairedUrl.origin + pairedUrl.pathname + pairedUrl.search);
    await expect.poll(() => hudText(page), { timeout: 20_000 }).toContain('640×360');
    const { passes } = JSON.parse(host.cli('link', '--list', '--json'));
    expect(passes.map(({ scope }) => scope.owner)).toEqual([true]);
    host.cli('link', '--revoke', passes[0].id);
    await expect.poll(() => JSON.parse(host.cli('link', '--list', '--json')).passes).toHaveLength(0);
    await expect.poll(() => hudText(page), { timeout: 12_000 }).not.toContain('640×360');
  } finally {
    await host.stop();
  }
});
