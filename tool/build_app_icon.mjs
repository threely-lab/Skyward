// Builds every launcher icon. Desktop icons come from the site mark
// (site/mark.png); Android and the in-app icon come from the Android app icon
// (assets_source/images/icon/app_icon.png).
//
// Each source is rendered at the sizes the platforms expect: the Android
// adaptive layers (background, foreground, monochrome), the legacy and TV
// mipmaps, the macOS app icon set, the Windows .ico and the in-app icon.
//
// Usage: node tool/build_app_icon.mjs
import { readFileSync, writeFileSync, mkdirSync } from 'node:fs';
import { dirname } from 'node:path';
import { chromium } from 'playwright-core';

const root = process.cwd();
const markPath = `${root}/site/mark.png`;
const mark = readFileSync(markPath).toString('base64');
const appIconPath = `${root}/assets_source/images/icon/app_icon.png`;
const appIcon = readFileSync(appIconPath).toString('base64');

const TILE = ['#2e1608', '#150a05']; // matches the site's dark theme
const MONO = '#ffffff';
const BANNER_BG = '#eff8fd';
const APP_BG = '#fefefe';

const browser = await chromium.launch({ executablePath: '/usr/bin/chromium', args: ['--no-sandbox'] });
const page = await browser.newPage();
await page.setContent('<!doctype html><html><body></body></html>');

async function render({ size, flame = true, background = true, mono = false, glow = true, rounded = 0 }) {
  const dataUrl = await page.evaluate(
    async ({ mark, size, flame, background, mono, glow, tile, monoColor, rounded }) => {
      const img = new Image();
      await new Promise((resolve, reject) => {
        img.onload = resolve;
        img.onerror = reject;
        img.src = `data:image/png;base64,${mark}`;
      });
      const canvas = document.createElement('canvas');
      canvas.width = size;
      canvas.height = size;
      const ctx = canvas.getContext('2d');
      const ratio = img.naturalWidth / img.naturalHeight;
      ctx.save();
      if (rounded) {
        // Bake the corner radius in, so the plate reads as an app icon even
        // before whatever surface masks it.
        ctx.beginPath();
        ctx.roundRect(0, 0, size, size, rounded);
        ctx.clip();
      }
      if (background) {
        const g = ctx.createLinearGradient(0, 0, size, size);
        g.addColorStop(0, tile[0]);
        g.addColorStop(1, tile[1]);
        ctx.fillStyle = g;
        ctx.fillRect(0, 0, size, size);
        if (glow) {
          const r = ctx.createRadialGradient(size / 2, size / 2, 0, size / 2, size / 2, size * 0.62);
          r.addColorStop(0, 'rgba(255,120,50,0.22)');
          r.addColorStop(1, 'rgba(255,120,50,0)');
          ctx.fillStyle = r;
          ctx.fillRect(0, 0, size, size);
        }
      }
      if (flame) {
        const ratio = img.naturalWidth / img.naturalHeight;
        const dw = size * 0.66;
        const dh = dw / ratio;
        if (mono) {
          ctx.drawImage(img, (size - dw) / 2, (size - dh) / 2, dw, dh);
          // Keep only the flame's shape and colour it in one flat tone.
          ctx.globalCompositeOperation = 'source-in';
          ctx.fillStyle = monoColor;
          ctx.fillRect(0, 0, size, size);
          ctx.globalCompositeOperation = 'source-over';
        } else {
          ctx.drawImage(img, (size - dw) / 2, (size - dh) / 2, dw, dh);
        }
      }
      ctx.restore();
      return canvas.toDataURL('image/png').split(',')[1];
    },
    { mark, size, flame, background, mono, glow, tile: TILE, monoColor: MONO, rounded },
  );
  return Buffer.from(dataUrl, 'base64');
}

async function renderAppIcon({ size, inset = 1, background = null, rounded = 0, crop = 0 }) {
  const dataUrl = await page.evaluate(
    async ({ appIcon, size, inset, background, rounded, crop }) => {
      const img = new Image();
      await new Promise((resolve, reject) => {
        img.onload = resolve;
        img.onerror = reject;
        img.src = `data:image/png;base64,${appIcon}`;
      });
      const canvas = document.createElement('canvas');
      canvas.width = size;
      canvas.height = size;
      const ctx = canvas.getContext('2d');
      if (background) {
        ctx.fillStyle = background;
        ctx.fillRect(0, 0, size, size);
      }
      ctx.save();
      if (rounded) {
        ctx.beginPath();
        ctx.roundRect(0, 0, size, size, rounded);
        ctx.clip();
      }
      const side = size * inset;
      const sx = img.naturalWidth * crop;
      const sy = img.naturalHeight * crop;
      const sw = img.naturalWidth - sx * 2;
      const sh = img.naturalHeight - sy * 2;
      ctx.drawImage(
        img,
        sx,
        sy,
        sw,
        sh,
        (size - side) / 2,
        (size - side) / 2,
        side,
        side,
      );
      ctx.restore();
      return canvas.toDataURL('image/png').split(',')[1];
    },
    { appIcon, size, inset, background, rounded, crop },
  );
  return Buffer.from(dataUrl, 'base64');
}

async function renderForeground(size, inset) {
  const dataUrl = await page.evaluate(
    async ({ appIcon, size, inset }) => {
      const img = new Image();
      await new Promise((resolve, reject) => {
        img.onload = resolve;
        img.onerror = reject;
        img.src = `data:image/png;base64,${appIcon}`;
      });
      const canvas = document.createElement('canvas');
      canvas.width = size;
      canvas.height = size;
      const ctx = canvas.getContext('2d');
      const side = size * inset;
      ctx.drawImage(img, (size - side) / 2, (size - side) / 2, side, side);
      return canvas.toDataURL('image/png').split(',')[1];
    },
    { appIcon: appIcon1024.toString('base64'), size, inset },
  );
  return Buffer.from(dataUrl, 'base64');
}

async function renderBackground(size) {
  const dataUrl = await page.evaluate(
    async ({ appIcon, size, background }) => {
      const img = new Image();
      await new Promise((resolve, reject) => {
        img.onload = resolve;
        img.onerror = reject;
        img.src = `data:image/png;base64,${appIcon}`;
      });
      const canvas = document.createElement('canvas');
      canvas.width = size;
      canvas.height = size;
      const ctx = canvas.getContext('2d');
      ctx.fillStyle = background;
      ctx.fillRect(0, 0, size, size);
      ctx.save();
      ctx.filter = 'blur(24px)';
      const side = size * 1.25;
      ctx.drawImage(img, (size - side) / 2, (size - side) / 2, side, side);
      ctx.restore();
      return canvas.toDataURL('image/png').split(',')[1];
    },
    { appIcon, size, background: APP_BG },
  );
  return Buffer.from(dataUrl, 'base64');
}

async function renderWebp(size, round = false) {
  return page.evaluate(
    async ({ size, round }) => {
      const canvas = document.createElement('canvas');
      canvas.width = size;
      canvas.height = size;
      const ctx = canvas.getContext('2d');
      const img = new Image();
      await new Promise((resolve, reject) => {
        img.onload = resolve;
        img.onerror = reject;
        img.src = window.__iconFull;
      });
      if (round) {
        ctx.beginPath();
        ctx.arc(size / 2, size / 2, size / 2, 0, Math.PI * 2);
        ctx.clip();
        ctx.fillStyle = window.__iconBg;
        ctx.fillRect(0, 0, size, size);
        const side = size * 0.62;
        ctx.drawImage(img, (size - side) / 2, (size - side) / 2, side, side);
      } else {
        ctx.drawImage(img, 0, 0, size, size);
      }
      return canvas.toDataURL('image/webp', 0.92).split(',')[1];
    },
    { size, round },
  );
}

const out = (file) => {
  mkdirSync(dirname(file), { recursive: true });
  return file;
};

function write(file, buf) {
  writeFileSync(out(file), buf);
  console.log(`${file} ${buf.length}`);
}

// --- in-app icon and the macOS set -------------------------------------------------
// Android masks an adaptive icon itself, but a launcher (or the pre-12 splash,
// which falls back to the app icon) may show it as-is, so the plate carries its
// corner radius in the artwork; so does the Windows .ico, which the desktop
// and taskbar show directly.
const SIZES = [1024, 512, 256, 128, 64, 32, 16];
const rounded = {};
for (const size of SIZES) {
  rounded[size] = await render({ size, rounded: size * 0.22 });
}
const appIconFull = await renderAppIcon({ size: 1024 });
const appIcon1024 = await renderAppIcon({
  size: 1024,
  crop: 0.03,
  rounded: 1024 * 0.22,
});
write(`${root}/assets/images/icon.png`, appIcon1024);
for (const size of SIZES) {
  write(`${root}/macos/Runner/Assets.xcassets/AppIcon.appiconset/app_icon_${size}.png`, rounded[size]);
}

// --- Windows .ico (PNG entries, which Vista and later accept) ----------------------
// The desktop and taskbar show this artwork directly, so it needs the same
// baked-in corner radius as the other platforms -- a square plate looks
// unfinished next to Windows' own rounded tiles. Sizes not in SIZES (24, 48)
// are rendered here with the radius too.
const icoSizes = [16, 24, 32, 48, 64, 128, 256];
const images = [];
for (const size of icoSizes) {
  images.push({
    size,
    png: rounded[size] ?? (await render({ size, rounded: size * 0.22 })),
  });
}
function buildIco(list) {
  const header = Buffer.alloc(6 + 16 * list.length);
  header.writeUInt16LE(0, 0);
  header.writeUInt16LE(1, 2);
  header.writeUInt16LE(list.length, 4);
  let offset = header.length;
  list.forEach((item, i) => {
    const e = 6 + i * 16;
    header.writeUInt8(item.size >= 256 ? 0 : item.size, e);
    header.writeUInt8(item.size >= 256 ? 0 : item.size, e + 1);
    header.writeUInt8(0, e + 2);
    header.writeUInt8(0, e + 3);
    header.writeUInt16LE(1, e + 4);
    header.writeUInt16LE(32, e + 6);
    header.writeUInt32LE(item.png.length, e + 8);
    header.writeUInt32LE(offset, e + 12);
    offset += item.png.length;
  });
  return Buffer.concat([header, ...list.map((item) => item.png)]);
}
const ico = buildIco(images);
write(`${root}/assets/images/icon.ico`, ico);
write(`${root}/windows/runner/resources/app_icon.ico`, ico);

// --- Android -----------------------------------------------------------------------
// The launcher masks an adaptive icon; keep the whole artwork inside the
// safe area instead of letting the mask crop the ring and globe. The
// background is a blurred extension of the artwork so the margin around the
// foreground does not read as a white ring.
const bg432 = await renderBackground(432);
write(`${root}/android/app/src/main/res/drawable-xxxhdpi/ic_launcher_background.png`, bg432);
const fg432 = await renderForeground(432, 0.62);
write(`${root}/android/app/src/main/res/drawable-xxxhdpi/ic_launcher_foreground.png`, fg432);
// The system splash shows the app icon at 64% of its canvas, matching the
// circular window Android 12+ draws around it.
const splash432 = await renderAppIcon({ size: 432, inset: 0.64, crop: 0.03 });
write(`${root}/android/app/src/main/res/drawable-nodpi/splash_icon.png`, splash432);
const mono432 = await render({ size: 432, background: false, mono: true });
write(`${root}/android/app/src/main/res/drawable-xxxhdpi/ic_launcher_monochrome.png`, mono432);

// Legacy and TV mipmaps: full composition, and the TV banner.
await page.evaluate(async ({ b64, background }) => {
  window.__iconFull = `data:image/png;base64,${b64}`;
  window.__iconBg = background;
}, { b64: appIconFull.toString('base64'), background: APP_BG });
for (const [dir, size] of [
  ['mdpi', 48], ['hdpi', 72], ['xhdpi', 96], ['xxhdpi', 144], ['xxxhdpi', 192],
]) {
  write(`${root}/android/app/src/main/res/mipmap-${dir}/ic_launcher.webp`, Buffer.from(await renderWebp(size), 'base64'));
  write(`${root}/android/app/src/main/res/mipmap-${dir}/ic_launcher_round.webp`, Buffer.from(await renderWebp(size, true), 'base64'));
}
for (const [dir, size] of [
  ['television-mdpi', 80], ['television-hdpi', 120], ['television-xhdpi', 160],
  ['television-xxhdpi', 240], ['television-xxxhdpi', 320],
]) {
  write(`${root}/android/app/src/main/res/mipmap-${dir}/ic_launcher.webp`, Buffer.from(await renderWebp(size), 'base64'));
}
{
  const banner = await page.evaluate(async ({ appIcon, background }) => {
    const img = new Image();
    await new Promise((resolve, reject) => { img.onload = resolve; img.onerror = reject; img.src = `data:image/png;base64,${appIcon}`; });
    const canvas = document.createElement('canvas');
    canvas.width = 320;
    canvas.height = 180;
    const ctx = canvas.getContext('2d');
    ctx.fillStyle = background;
    ctx.fillRect(0, 0, 320, 180);
    ctx.drawImage(img, 70, 0, 180, 180);
    return canvas.toDataURL('image/png').split(',')[1];
  }, { appIcon, background: BANNER_BG });
  write(`${root}/android/app/src/main/res/mipmap-xhdpi/ic_banner.png`, Buffer.from(banner, 'base64'));
}

// The quick-settings tile: Android tints this drawable, so it is a white
// silhouette on transparent, like the notification small icon.
for (const [dir, size] of [
  ['mdpi', 48], ['hdpi', 72], ['xhdpi', 96], ['xxhdpi', 144], ['xxxhdpi', 192],
]) {
  const tile = await page.evaluate(
    async ({ mark, size }) => {
      const img = new Image();
      await new Promise((resolve, reject) => {
        img.onload = resolve;
        img.onerror = reject;
        img.src = `data:image/png;base64,${mark}`;
      });
      const canvas = document.createElement('canvas');
      canvas.width = canvas.height = size;
      const ctx = canvas.getContext('2d');
      const ratio = img.naturalWidth / img.naturalHeight;
      const dw = size * 0.86;
      const dh = dw / ratio;
      ctx.drawImage(img, (size - dw) / 2, (size - dh) / 2, dw, dh);
      const data = ctx.getImageData(0, 0, size, size);
      for (let i = 0; i < data.data.length; i += 4) {
        data.data[i] = 255;
        data.data[i + 1] = 255;
        data.data[i + 2] = 255;
      }
      ctx.putImageData(data, 0, 0);
      return canvas.toDataURL('image/png').split(',')[1];
    },
    { mark, size },
  );
  write(`${root}/android/service/src/main/res/drawable-${dir}/ic.png`, Buffer.from(tile, 'base64'));
}

await browser.close();
