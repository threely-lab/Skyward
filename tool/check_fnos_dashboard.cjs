const assert = require('node:assert/strict');
const fs = require('node:fs/promises');
const path = require('node:path');
const { chromium } = require('playwright');

const root = path.resolve(__dirname, '..');
const base = 'http://skyward.test/app/skyward';
const names = ['香港 01', '新加坡 02', '日本 03', '未连通节点', '香港 05', '新加坡 06', '日本 07', '美国 08'];
const delayValues = [121, 65, 202, -1, 158, 74, 220, 282];

async function main() {
  await fs.mkdir(path.join(root, 'test-results'), { recursive: true });
  const html = await fs.readFile(path.join(root, 'fnos/app/www/index.html'), 'utf8');
  const config = JSON.parse(await fs.readFile(path.join(root, 'fnos/app/ui/config'), 'utf8'));
  const entry = new URL(config['.url']['skyward.Application'].url, base);
  const browser = await chromium.launch();
  try {
    for (const width of [390, 320, 1280]) {
      const page = await browser.newPage({ viewport: { width, height: 900 } });
      const errors = [], modeRequests = [];
      let core = false, tun = true;
      let routeDestination = '192.0.2.1';
      let networkSaved;
      const networkSettings = {
        tunEnabled: true, stack: 'gvisor', interfaceNameMode: 'clear', interfaceName: '',
        bypassPrivateRoute: true, webrtcGuard: 'block', disableKeepAlive: false,
        keepAliveIdle: 15, keepAliveInterval: 30, routingMark: 0,
        tunOverride: { 'route-address': ['10.0.0.0/8'] }
      };
      let localIp = '192.168.1.10', exitIp = '203.0.113.8', failProbe = false;
      let selected = names[0], mode = 'rule', failedEndpoint = '', rejectMode = false;
      let active = 0, maximumActive = 0, delayStarted = 0, delayFinished = 0, delayWait = 30;
      let holdSelection, selectionRequested, heldRefresh, holdProbe, probeRequested;
      let savedScript, failScript = false;
      page.on('pageerror', error => errors.push(error.message));
      await page.route('http://skyward.test/**', async route => {
        const request = route.request();
        const url = new URL(request.url());
        const endpoint = decodeURIComponent(url.pathname.replace('/app/skyward', ''));
        const respond = (body, status = 200) => route.fulfill({ status, contentType: 'application/json', body: JSON.stringify(body) });
        if (url.pathname === '/favicon.ico') return route.fulfill({ status: 204 });
        if (endpoint === '/api/script/download') return failScript ? respond({error: '脚本下载失败'}, 400) : respond({
          name: 'remote', source: 'function main(config) { config.rules = ["MATCH,DIRECT"]; return config; }',
          url: request.postDataJSON().url, updated: 1800000000
        });
        if (endpoint === '/api/check' && url.searchParams.get('mode') === 'direct') return respond({ip: '198.51.100.2', country: '中国', lat: 31.23, lon: 121.47});
        if (endpoint === '/api/location') return respond(url.searchParams.get('ip') === '192.0.2.1' ?
          {ip: routeDestination, country: '美国', lat: 34.05, lon: -118.24} :
          {ip: routeDestination, country: '日本', lat: 35.68, lon: 139.69});
        if (endpoint === '/icon.png' || endpoint === '/coast.svg') return route.fulfill({ path: path.join(root, 'fnos/app/www', endpoint) });
        if (endpoint === '/api/check' && url.searchParams.get('mode') === 'proxy') {
          if (probeRequested) probeRequested();
          if (holdProbe) await holdProbe;
          return failProbe ? respond({ error: '出口检测失败' }, 502) : respond({ ip: exitIp, country: '新加坡', lat: 1.35, lon: 103.82 });
        }
        if (endpoint === '/index.html') return route.fulfill({ contentType: 'text/html', body: html });
        if (endpoint === failedEndpoint) return respond({ message: '模拟接口不可用' }, 502);
        if (heldRefresh && endpoint.startsWith('/mihomo/') && request.method() === 'GET') {
          const hold = heldRefresh;
          hold.started++;
          await hold.release;
          if (endpoint === '/mihomo/configs') return respond({ mode: hold.mode });
          if (endpoint === '/mihomo/proxies') return respond({ proxies: {
            PROXY: { name: 'PROXY', type: 'Selector', now: hold.selected, all: names }
          } });
        }
        if (endpoint === '/api/status') return respond({ core, tun, localIp, info:{upload:10,download:20,total:100}, script: {enabled:false, source:''}, subscription: 'https://example.com/subscription?' + 'token=preview'.repeat(30) });
        if (endpoint === '/api/network' && request.method() === 'GET') return respond(networkSettings);
        if (endpoint === '/api/network' && request.method() === 'POST') {
          networkSaved = request.postDataJSON();
          return route.fulfill({ status: 204 });
        }
        if (endpoint === '/api/tun') {
          tun = request.postDataJSON().enable;
          return route.fulfill({ status: 204 });
        }
        if (endpoint === '/api/core/start' || endpoint === '/api/core/stop') {
          assert.equal(request.method(), 'POST');
          core = endpoint.endsWith('/start');
          return route.fulfill({ status: 204 });
        }
        if (endpoint === '/api/subscription/script') {
          savedScript = request.postDataJSON().script;
          assert.equal(request.postDataJSON().script.enabled, true);
          assert.match(request.postDataJSON().script.source, /function main/);
          return route.fulfill({ status: 204 });
        }
        if (endpoint === '/mihomo/proxies') {
          const proxies = { PROXY: { name: 'PROXY', type: 'Selector', now: selected, all: names } };
          names.forEach(name => { proxies[name] = { name, type: 'Shadowsocks', history: [] }; });
          return respond({ proxies });
        }
        if (endpoint === '/mihomo/proxies/PROXY' && request.method() === 'PUT') {
          if (selectionRequested) selectionRequested();
          if (holdSelection) await holdSelection;
          selected = request.postDataJSON().name;
          return route.fulfill({ status: 204 });
        }
        if (endpoint.endsWith('/delay')) {
          delayStarted++;
          active++;
          maximumActive = Math.max(maximumActive, active);
          await new Promise(resolve => setTimeout(resolve, delayWait));
          const name = endpoint.split('/')[3];
          const delay = delayValues[names.indexOf(name)];
          try {
            await respond(delay < 0 ? { message: 'request timeout' } : { delay }, delay < 0 ? 504 : 200);
          } finally { active--; delayFinished++; }
          return;
        }
        if (endpoint === '/mihomo/configs' && request.method() !== 'GET') {
          modeRequests.push({ method: request.method(), body: request.postDataJSON() });
          if (rejectMode) return respond({ message: '模式切换被拒绝' }, 400);
          mode = request.postDataJSON().mode;
          return route.fulfill({ status: 204 });
        }
        if (endpoint === '/mihomo/configs') return respond({ mode, tun: { enable: tun } });
        if (endpoint === '/mihomo/version') return respond({ version: 'mihomo-preview' });
        if (endpoint === '/mihomo/connections') return respond({ uploadTotal: 117802, downloadTotal: 18764212,
          connections: [
            { id: 'local', metadata: { host: 'local.example.com', sourceIP: 'fdfe:dcba:9876::1', network: 'tcp' }, chains: ['DIRECT'], rule: 'GeoIP' },
            { id: 'sample', metadata: { host: 'very-long-destination.example.com', sourceIP: '127.0.0.1', destinationIP: routeDestination, network: 'tcp' }, chains: [names[0], 'PROXY'], rule: 'MATCH', download: 18764212, upload: 117802 }] });
        if (endpoint === '/mihomo/rules') return respond({ rules: [{ type: 'MATCH', payload: '', proxy: 'PROXY' }] });
        if (endpoint === '/api/config') return respond({ error: 'admin only' }, 403);
        if (endpoint === '/api/logs') return route.fulfill({ contentType: 'text/plain', body: 'preview core ready' });
        throw new Error('Unexpected dashboard request: ' + request.method() + ' ' + endpoint);
      });

      await page.goto(entry.href);
      assert.equal(await page.locator('header small').textContent(), 'v' + entry.searchParams.get('v'));
      assert.equal(await page.locator('nav [aria-current]').textContent(), '仪表盘');
      await page.waitForFunction(() => !document.getElementById('power').disabled);
      assert.equal(core, false);
      assert.equal(await page.locator('header #power').count(), 1);
      assert.equal(await page.locator('#refresh').count(), 0);
      assert.equal(await page.locator('#probe').getAttribute('data-running'), 'false');
      await page.locator('#tunSwitch').click();
      await page.locator('#tunSwitch[aria-checked="false"]').waitFor();
      assert.equal(core, false);
      assert.equal(await page.locator('[data-mode="rule"]').isDisabled(), true);
      await page.locator('#power').click();
      await page.locator('#power[aria-checked="true"]').waitFor();
      await page.locator('#power').click();
      await page.locator('#power[aria-checked="false"]').waitFor();
      assert.equal(await page.locator('#error').textContent(), '');
      await page.locator('#power').click();
      await page.waitForFunction(() => document.querySelectorAll('.node').length === 8);
      await page.waitForFunction(() => !document.getElementById('updatedAt').hasAttribute('aria-busy'));
      assert.equal(await page.locator('#status').textContent(), '内核运行中');
      assert.equal(await page.locator('#downloadTotal').textContent(), '累计 17.9 MB');
      assert.equal(tun, false);
      await page.locator('#tunSwitch').click();
      await page.locator('#tunSwitch[aria-checked="true"]').waitFor();
      await page.locator('#probe').click();
      await page.waitForFunction(() => document.getElementById('exitIp').textContent === '203.0.113.8');
      assert.equal(await page.locator('#localIp').textContent(), '192.168.1.10');
      assert.equal(await page.locator('#proxyExitIp').textContent(), '203.0.113.8');
      await page.waitForFunction(() => document.querySelectorAll('#points circle[data-role]').length === 3);
      assert.equal(await page.locator('#points path').count(), 2);
      assert.match(await page.locator('#mapLabel').textContent(), /本机.*中国.*代理.*香港.*目标.*美国/);
      const targetBefore = await page.locator('#points [data-role="目标"]').getAttribute('cx');
      routeDestination = '192.0.2.2';
      await page.evaluate(() => document.dispatchEvent(new Event('visibilitychange')));
      await page.waitForFunction(() => document.getElementById('mapLabel').textContent.includes('目标 · 日本'));
      assert.notEqual(await page.locator('#points [data-role="目标"]').getAttribute('cx'), targetBefore);
      assert.equal(await page.locator('#via').textContent(), names[0]);
      assert.equal(await page.locator('#routeSummary').textContent(), '代理 1 · 直连 1');
      assert.equal(await page.locator('[data-mode="rule"]').getAttribute('aria-pressed'), 'true');
      assert.equal(await page.evaluate(() => document.documentElement.scrollWidth <= innerWidth), true, 'Page overflows at ' + width);
      if (await page.locator('#noticeClose').isVisible()) await page.locator('#noticeClose').click();
      await page.screenshot({ path: path.join(root, 'test-results', `fnos-${width}.png`), fullPage: true });
      await page.locator('.map').screenshot({ path: path.join(root, 'test-results', `fnos-route-${width}.png`) });
      assert.equal(await page.locator('#points circle[data-role]').count(), 3);
      failProbe = true;
      await page.locator('#probe').click();
      await page.waitForFunction(() => document.getElementById('proxyExitIp').textContent === '检测失败');
      assert.equal(await page.locator('#exitIp').textContent(), '检测失败');
      assert.equal(await page.locator('#localIp').textContent(), localIp);
      assert.equal(await page.locator('#points circle[data-role]').count(), 3);
      failProbe = false;
      localIp = 'fd12:3456:789a:bcde:1234:5678:9abc:def0';
      exitIp = '2001:db8:1234:5678:9abc:def0:1234:5678';
      await page.evaluate(() => document.dispatchEvent(new Event('visibilitychange')));
      await page.waitForFunction(ip => document.getElementById('localIp').textContent === ip, localIp);
      await page.locator('#probe').click();
      await page.waitForFunction(ip => document.getElementById('proxyExitIp').textContent === ip, exitIp);
      for (const selector of ['#localIp', '#proxyExitIp']) {
        assert.equal(await page.locator(selector).evaluate(el => el.scrollWidth <= el.clientWidth && getComputedStyle(el).whiteSpace === 'normal'), true, `IP is clipped at ${width}px`);
      }
      await page.screenshot({ path: path.join(root, 'test-results', `fnos-ipv6-${width}.png`), fullPage: true });
      const visit = async name => {
        await page.locator(`nav a[href="#${name}"]`).click();
        await page.locator(`[data-page="${name}"]`).waitFor();
        assert.equal(await page.evaluate(() => document.documentElement.scrollWidth <= innerWidth), true, `${name} overflows at ${width}`);
      };
      await visit('profile');
      assert.equal(await page.locator('#subUrl').textContent(), 'example.com');
      assert.equal(await page.locator('#quota').evaluate(el => el.position), 0.3);
      await page.locator('#changeSub').click();
      await page.locator('#subInput').fill('https://example.org/preview');
      await page.locator('#changeSub').click();
      assert.equal(await page.locator('#subInput').inputValue(), '');
      await page.locator('#policyEditor summary').click();
      await page.locator('#policyExample').click();
      assert.equal(await page.locator('#extendMode').inputValue(), 'script');
      await page.locator('#policyName').fill('skyward');
      await page.locator('#policySave').click();
      await page.waitForFunction(() => document.getElementById('noticeText').textContent.includes('分流脚本已应用'));
      await page.waitForFunction(() => !document.getElementById('updatedAt').hasAttribute('aria-busy'));
      assert.match(await page.locator('#policySource').inputValue(), /DOMAIN-SUFFIX/);
      assert.equal(await page.locator('#policySelect').inputValue(), 'skyward');
      page.on('dialog', dialog => dialog.accept());
      await page.locator('#policyUrl').fill('https://example.com/remote.js');
      await page.locator('#policyImport').click();
      await page.waitForFunction(() => document.getElementById('policyName').value === 'remote');
      await page.waitForFunction(() => !document.getElementById('policySave').disabled);
      await page.locator('#policySave').click();
      await page.waitForFunction(() => !document.getElementById('updatedAt').hasAttribute('aria-busy') && !document.getElementById('policySave').disabled);
      assert.equal(savedScript.scripts.find(item => item.name === 'remote').url, 'https://example.com/remote.js');
      await page.locator('#policySelect').selectOption('skyward');
      assert.equal(await page.locator('#policyUrl').inputValue(), '');
      await page.locator('#policySelect').selectOption('remote');
      assert.equal(await page.locator('#policyUrl').inputValue(), 'https://example.com/remote.js');
      failScript = true;
      const previousSource = await page.locator('#policySource').inputValue();
      await page.locator('#policySync').click();
      await page.waitForFunction(() => document.getElementById('noticeText').textContent.includes('脚本下载失败'));
      assert.equal(await page.locator('#policySource').inputValue(), previousSource);
      failScript = false;
      await visit('connections');
      await page.locator('#connSearch').fill(routeDestination);
      await page.locator('#conns summary').click();
      await page.evaluate(() => document.dispatchEvent(new Event('visibilitychange')));
      await page.waitForFunction(() => !document.getElementById('updatedAt').hasAttribute('aria-busy'));
      assert.equal(await page.locator('#conns details[open]').count(), 1);
      await page.locator('#connSearch').fill('missing');
      assert.equal(await page.locator('.connection').count(), 0);
      await visit('home');

      await page.locator('#modes [data-mode="global"]').click();
      await page.waitForFunction(() => document.querySelector('[data-mode="global"]').getAttribute('aria-pressed') === 'true');
      assert.deepEqual(modeRequests[0], { method: 'PATCH', body: { mode: 'global' } });
      await page.waitForFunction(() => !document.getElementById('updatedAt').hasAttribute('aria-busy'));
      rejectMode = true;
      await page.locator('#modes [data-mode="direct"]').click();
      await page.waitForFunction(() => document.getElementById('noticeText').textContent.includes('模式切换被拒绝'));
      assert.equal(await page.locator('[data-mode="global"]').getAttribute('aria-pressed'), 'true');
      assert.equal(await page.locator('[data-mode="direct"]').isEnabled(), true);
      rejectMode = false;
      await page.locator('#noticeClose').click();

      let releaseRefresh;
      const stale = { mode, selected, started: 0, release: new Promise(resolve => { releaseRefresh = resolve; }) };
      heldRefresh = stale;
      await page.evaluate(() => document.dispatchEvent(new Event('visibilitychange')));
      const staleDeadline = Date.now() + 3000;
      while (stale.started < 5 && Date.now() < staleDeadline) await new Promise(resolve => setTimeout(resolve, 20));
      assert.equal(stale.started, 5);
      await page.locator('#modes [data-mode="direct"]').click();
      await page.waitForFunction(() => document.querySelector('[data-mode="direct"]').getAttribute('aria-pressed') === 'true');
      heldRefresh = null;
      releaseRefresh();
      await page.waitForFunction(() => !document.getElementById('updatedAt').hasAttribute('aria-busy'));
      assert.equal(await page.locator('[data-mode="direct"]').getAttribute('aria-pressed'), 'true', 'A stale refresh must not undo a mode change');

      await page.locator('#shortcuts button').first().click();
      await page.locator('#group').waitFor();
      await page.screenshot({ path: path.join(root, 'test-results', `fnos-proxy-${width}.png`), fullPage: true });
      const selectionSeen = new Promise(resolve => { selectionRequested = resolve; });
      let releaseSelection;
      holdSelection = new Promise(resolve => { releaseSelection = resolve; });
      await page.locator('[data-act="select"]').nth(1).click();
      await selectionSeen;
      assert.equal(await page.locator('#modes button:enabled').count(), 0);
      await page.locator('#nodeSearch').fill('新加坡');
      assert.equal(await page.locator('[data-act="select"]:enabled').count(), 0);
      releaseSelection();
      holdSelection = null;
      await page.waitForFunction(() => document.getElementById('groupNow').textContent.includes('新加坡 02'));
      assert.equal(await page.locator('.node.cur .name').textContent(), '新加坡 02');
      await page.locator('#nodeSearch').fill('不存在的节点');
      assert.match(await page.locator('#nodes').textContent(), /没有匹配的节点/);
      assert.equal(await page.locator('#testAll').isDisabled(), true);
      await page.locator('#nodeSearch').fill('shadowsocks');
      assert.equal(await page.locator('.node').count(), 8);
      await page.locator('#nodeSearch').fill('');

      await page.locator('#noticeClose').click();
      await page.locator('#testAll').click();
      await page.waitForFunction(() => document.getElementById('noticeText').textContent.includes('测速完成'));
      assert.equal(maximumActive <= 4 && maximumActive > 1, true, 'Delay concurrency must be bounded');
      assert.equal(delayStarted, 8);
      assert.match(await page.locator('#nodes').textContent(), /未连通/);
      await page.locator('#nodeSort').selectOption('delay');
      assert.equal(await page.locator('.node .name').first().textContent(), '新加坡 02');

      await page.locator('#noticeClose').click();
      const previousFinished = delayFinished;
      delayWait = 300;
      await page.locator('#testAll').click();
      await page.waitForFunction(() => document.getElementById('testAll').textContent === '停止测速');
      await page.locator('#testAll').click();
      await page.waitForFunction(() => document.getElementById('noticeText').textContent.includes('已停止测速'));
      assert.equal(await page.locator('#noticeText').textContent().then(text => text.startsWith('测速中断')), false);
      await page.waitForFunction(() => !document.querySelector('[data-act="test"]:disabled'));
      await assert.doesNotReject(async () => {
        const deadline = Date.now() + 3000;
        while (delayFinished < previousFinished + 4 && Date.now() < deadline) await new Promise(resolve => setTimeout(resolve, 20));
        assert.equal(active, 0);
      });

      failedEndpoint = '/mihomo/rules';
      await page.evaluate(() => document.dispatchEvent(new Event('visibilitychange')));
      await page.waitForFunction(() => document.getElementById('error').textContent.includes('部分数据未更新'));
      assert.equal(await page.locator('#status').textContent(), '内核运行中');
      assert.equal(await page.locator('.node').count(), 8);
      assert.match(await page.locator('#noticeText').textContent(), /已停止测速/);

      await visit('mine');
      await page.locator('[data-panel="network"]').click();
      await page.locator('#network').waitFor();
      assert.equal(await page.locator('#settings').evaluate(node => node.scrollWidth <= node.clientWidth), true, 'Network dialog overflows at ' + width);
      await page.locator('#netBypassDomains').fill('*.example.org\nexample.net');
      await page.locator('#settings').screenshot({ path: path.join(root, 'test-results', `fnos-network-${width}.png`) });
      assert.match(await page.locator('#network').innerText(), /没有可供应用控制的系统代理接口/);
      assert.equal(await page.locator('#netStack').inputValue(), 'gvisor');
      assert.equal(await page.locator('[data-tun-key="route-address"]').inputValue(), '10.0.0.0/8');
      await page.locator('[data-tun-key="route-address"]').fill('10.0.0.0/8\n192.168.0.0/16');
      await page.locator('[data-tun-key="route-address"]').dispatchEvent('change');
      await page.locator('#netStack').selectOption('system');
      await page.locator('#networkSave').click();
      await page.waitForFunction(() => /网络设置已(保存|应用)/.test(document.getElementById('noticeText').textContent));
      assert.equal(networkSaved.stack, 'system');
      assert.deepEqual(networkSaved.bypassDomain, ['*.example.org', 'example.net']);
      assert.deepEqual(networkSaved.tunOverride['route-address'], ['10.0.0.0/8', '192.168.0.0/16']);
      await page.locator('#settings form button').click();
      await page.locator('[data-panel="appearance"]').click();
      await page.selectOption('#theme', 'dark');
      await page.selectOption('#interval', '0');
      await page.reload();
      await page.waitForFunction(() => document.getElementById('coreVersion').textContent === 'mihomo-preview');
      assert.equal(await page.locator('html').getAttribute('data-theme'), 'dark');
      assert.equal(await page.locator('#interval').inputValue(), '0');
      await page.locator('[data-panel="about"]').click();
      assert.equal(await page.locator('#panelVersion').innerText(), await page.locator('#appVersion').textContent());
      await page.locator('#settings form button').click();
      await page.locator('[data-panel="advanced"]').click();
      await page.locator('#configEdit').click();
      await page.waitForFunction(() => document.getElementById('noticeText').textContent.includes('管理员账号'));
      assert.equal(await page.locator('#configSave').isDisabled(), true);
      assert.equal(await page.locator('#configEdit').isEnabled(), true);
      assert.equal(await page.evaluate(() => document.documentElement.scrollWidth <= innerWidth), true, 'Expanded maintenance overflows at ' + width);
      await page.locator('#settings form button').click();
      await visit('home');
      let releaseProbe;
      holdProbe = new Promise(resolve => { releaseProbe = resolve; });
      const probeSeen = new Promise(resolve => { probeRequested = resolve; });
      const probeResponse = page.waitForResponse(response => response.url().includes('/api/check?mode=proxy'));
      await page.locator('#probe').click();
      await probeSeen;
      assert.equal(await page.locator('#probe').getAttribute('data-running'), 'true');
      assert.equal(await page.locator('#probe').getAttribute('data-busy'), 'true');
      assert.equal(await page.locator('#proxyExitIp').textContent(), '检测中…');
      assert.equal(await page.locator('#localIp').textContent(), localIp);
      await page.locator('#power').click();
      await page.locator('#power[aria-checked="false"]').waitFor();
      await page.waitForFunction(() => document.getElementById('proxyExitIp').textContent === '—');
      releaseProbe();
      await probeResponse;
      await page.waitForFunction(() => document.getElementById('probe').dataset.busy === 'false');
      assert.equal(await page.locator('#exitIp').textContent(), '—');
      assert.equal(await page.locator('#probe').getAttribute('data-running'), 'false');
      assert.equal(await page.locator('#localIp').textContent(), localIp);
      assert.equal(await page.locator('#via').textContent(), '—');
      assert.equal(await page.locator('#points circle').count(), 0);
      assert.deepEqual(errors, []);
      await page.close();
      console.log(`Dashboard interactions passed at ${width}px`);
    }
  } finally { await browser.close(); }
}

main().catch(error => { console.error(error); process.exitCode = 1; });
