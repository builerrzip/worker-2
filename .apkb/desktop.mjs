// Build aplikasi desktop (Windows, Linux, macOS) dari HTML atau situs. Dibungkus Electron.
// Dijalankan di runner Windows, Linux, atau macOS, jadi hanya memakai Node dan perintah lintas platform.
import fs from 'node:fs';
import path from 'node:path';
import { spawnSync } from 'node:child_process';
import { createRequire } from 'node:module';

const ROOT = process.cwd();
const JOB = process.env.JOB_ID || '';
const PLATFORM = process.env.APKB_PLATFORM || '';
const die = m => { console.log('::error::' + m); process.exit(1); };
const log = m => console.log('[apkb] ' + m);
if (!/^[a-z0-9-]{4,64}$/.test(JOB)) die('job id tidak valid');
if (!['windows', 'linux', 'macos'].includes(PLATFORM)) die('platform tidak dikenal: ' + PLATFORM);

const jobDir = path.join(ROOT, '.jobs', 'jobs', JOB);
const cfgFile = path.join(jobDir, 'config.json');
if (!fs.existsSync(cfgFile)) die('config job tidak ditemukan (jobs/' + JOB + ')');
const cfg = JSON.parse(fs.readFileSync(cfgFile, 'utf8'));
if (!['html', 'web'].includes(cfg.type)) die('build desktop hanya untuk HTML dan Web2APK, bukan ' + cfg.type);
if (cfg.type === 'web' && !/^https?:\/\/[^\s]+$/.test(cfg.url || '')) die('URL tidak valid');

const appName = String(cfg.appName || 'Apk Builder App').replace(/[^\p{L}\p{N} ._()-]/gu, ' ').replace(/\s+/g, ' ').trim().slice(0, 60) || 'App';
const safe = appName.replace(/[^A-Za-z0-9]+/g, '-').replace(/^-|-$/g, '') || 'app';
const semver = (() => { const m = /^(\d+)(?:\.(\d+))?(?:\.(\d+))?/.exec(String(cfg.versionName || '1.0.0')); return m ? `${m[1]}.${m[2] || 0}.${m[3] || 0}` : '1.0.0'; })();

function run(cmd, args, opts = {}) {
  log('$ ' + [cmd, ...args].join(' '));
  const r = spawnSync(cmd, args, { stdio: 'inherit', shell: process.platform === 'win32', ...opts });
  if (r.status !== 0) die(`perintah gagal (${cmd} ${args[0] || ''}), kode ${r.status}`);
}

// sumber besar dirilis sebagai potongan di release src-<job>
const srcZip = path.join(jobDir, 'source.zip');
if (cfg.sourceRelease) {
  if (!/^src-[a-z0-9-]{4,64}$/.test(cfg.sourceRelease)) die('tag sumber tidak valid');
  const dl = path.join(ROOT, '.dl'); fs.mkdirSync(dl, { recursive: true });
  run('gh', ['release', 'download', cfg.sourceRelease, '--repo', process.env.GITHUB_REPOSITORY, '--pattern', 'source.zip.part*', '--dir', dl]);
  const parts = fs.readdirSync(dl).filter(f => f.startsWith('source.zip.part')).sort();
  if (!parts.length || parts.length !== Number(cfg.parts)) die(`bagian sumber tidak lengkap (${parts.length} dari ${cfg.parts})`);
  const out = fs.openSync(srcZip, 'w');
  for (const p of parts) fs.writeSync(out, fs.readFileSync(path.join(dl, p)));
  fs.closeSync(out);
}

const work = path.join(ROOT, 'desktop-work');
fs.rmSync(work, { recursive: true, force: true });
const app = path.join(work, 'app'); const www = path.join(app, 'www');
fs.mkdirSync(www, { recursive: true });

// alat ekstrak zip
if (cfg.type === 'html' && !fs.existsSync(path.join(jobDir, 'index.html'))) {
  fs.writeFileSync(path.join(work, 'package.json'), '{"name":"tools","version":"1.0.0","private":true}');
  run('npm', ['install', '--no-audit', '--no-fund', 'adm-zip@0.5.16'], { cwd: work });
}

if (cfg.type === 'html') {
  if (fs.existsSync(path.join(jobDir, 'index.html'))) fs.copyFileSync(path.join(jobDir, 'index.html'), path.join(www, 'index.html'));
  else if (fs.existsSync(srcZip)) {
    const AdmZip = createRequire(path.join(work, 'x.js'))('adm-zip');
    const tmp = path.join(work, 'site'); fs.mkdirSync(tmp, { recursive: true });
    new AdmZip(srcZip).extractAllTo(tmp, true);
    const find = (d, depth) => {
      if (fs.existsSync(path.join(d, 'index.html'))) return d;
      if (depth >= 3) return null;
      for (const e of fs.readdirSync(d, { withFileTypes: true })) {
        if (e.isDirectory() && e.name !== '__MACOSX') { const r = find(path.join(d, e.name), depth + 1); if (r) return r; }
      }
      return null;
    };
    const root = find(tmp, 0);
    if (!root) die('index.html tidak ditemukan di dalam zip');
    fs.cpSync(root, www, { recursive: true });
  } else die('sumber HTML tidak ada di job');
  if (!fs.existsSync(path.join(www, 'index.html'))) die('index.html tidak ada');
}

const wm = cfg.watermark === true;
fs.writeFileSync(path.join(app, 'appcfg.json'), JSON.stringify({ name: appName, url: cfg.type === 'web' ? cfg.url : '', fullscreen: cfg.fullscreen === true, wm }));
fs.writeFileSync(path.join(app, 'main.js'), `'use strict';
const { app, BrowserWindow, Menu, shell } = require('electron');
const path = require('path');
const cfg = require('./appcfg.json');
const WM = "(()=>{if(document.getElementById('__apkb_wm'))return;const d=document.createElement('div');d.id='__apkb_wm';d.textContent='BUILD WITH HTML TO APK';d.style.cssText='position:fixed;right:10px;bottom:10px;z-index:2147483647;padding:4px 10px;border-radius:6px;background:rgba(0,0,0,.6);color:#fff;font:600 11px/1.4 system-ui,sans-serif;letter-spacing:.06em;pointer-events:none';document.documentElement.appendChild(d)})()";
if (!app.requestSingleInstanceLock()) app.quit();
let win;
function create() {
  win = new BrowserWindow({
    width: 1100, height: 760, minWidth: 360, minHeight: 480, title: cfg.name, fullscreen: cfg.fullscreen, autoHideMenuBar: true, backgroundColor: '#ffffff',
    webPreferences: { contextIsolation: true, nodeIntegration: false, sandbox: true }
  });
  if (process.platform !== 'darwin') Menu.setApplicationMenu(null);
  const external = u => /^https?:/i.test(u);
  win.webContents.setWindowOpenHandler(({ url }) => { if (external(url)) shell.openExternal(url); return { action: 'deny' }; });
  if (!cfg.url) win.webContents.on('will-navigate', (e, u) => { if (external(u)) { e.preventDefault(); shell.openExternal(u); } });
  if (cfg.wm) win.webContents.on('did-finish-load', () => win.webContents.executeJavaScript(WM).catch(() => {}));
  if (cfg.url) win.loadURL(cfg.url); else win.loadFile(path.join(__dirname, 'www', 'index.html'));
}
app.on('second-instance', () => { if (win) { if (win.isMinimized()) win.restore(); win.focus(); } });
app.whenReady().then(create);
app.on('window-all-closed', () => { if (process.platform !== 'darwin') app.quit(); });
app.on('activate', () => { if (BrowserWindow.getAllWindows().length === 0) create(); });
`);

if (fs.existsSync(path.join(jobDir, 'icon.png'))) {
  fs.mkdirSync(path.join(app, 'build'), { recursive: true });
  fs.copyFileSync(path.join(jobDir, 'icon.png'), path.join(app, 'build', 'icon.png'));
}

const pkg = {
  name: safe.toLowerCase().slice(0, 40) || 'app', productName: appName, version: semver, description: appName,
  author: { name: 'Apk Builder', email: 'apk-builder@users.noreply.github.com' }, homepage: 'https://github.com', license: 'UNLICENSED',
  main: 'main.js', private: true,
  devDependencies: { electron: '33.2.1', 'electron-builder': '25.1.8' },
  build: {
    appId: 'com.apkbuilder.' + (safe.toLowerCase().replace(/[^a-z0-9]/g, '') || 'app'), productName: appName,
    directories: { output: 'dist', buildResources: 'build' }, files: ['main.js', 'appcfg.json', 'www/**/*', 'package.json'], asar: true, compression: 'normal',
    win: { target: [{ target: 'nsis', arch: ['x64'] }, { target: 'portable', arch: ['x64'] }], artifactName: `${safe}-Setup-\${arch}.\${ext}` },
    nsis: { oneClick: false, allowToChangeInstallationDirectory: true, createDesktopShortcut: true, artifactName: `${safe}-Setup-\${arch}.\${ext}` },
    portable: { artifactName: `${safe}-Portable-\${arch}.\${ext}` },
    linux: { target: [{ target: 'AppImage', arch: ['x64'] }, { target: 'deb', arch: ['x64'] }], category: 'Utility', maintainer: 'Apk Builder <apk-builder@users.noreply.github.com>', artifactName: `${safe}-linux-\${arch}.\${ext}` },
    mac: { target: [{ target: 'dmg', arch: ['arm64', 'x64'] }], category: 'public.app-category.utilities', identity: null, artifactName: `${safe}-mac-\${arch}.\${ext}` }
  }
};
fs.writeFileSync(path.join(app, 'package.json'), JSON.stringify(pkg, null, 2));

run('npm', ['install', '--no-audit', '--no-fund'], { cwd: app });
const flag = { windows: '--win', linux: '--linux', macos: '--mac' }[PLATFORM];
run('npx', ['--no-install', 'electron-builder', flag, '--publish', 'never'], { cwd: app, env: { ...process.env, CSC_IDENTITY_AUTO_DISCOVERY: 'false', ELECTRON_BUILDER_COMPRESSION_LEVEL: '7' } });

const out = path.join(ROOT, 'out');
fs.rmSync(out, { recursive: true, force: true }); fs.mkdirSync(out, { recursive: true });
const dist = path.join(app, 'dist');
const keep = /\.(exe|AppImage|deb|dmg)$/i;
let n = 0;
for (const f of fs.readdirSync(dist)) {
  if (!keep.test(f) || /\.blockmap$/i.test(f)) continue;
  fs.copyFileSync(path.join(dist, f), path.join(out, f)); n++;
}
if (!n) die('tidak ada berkas hasil build di dist');
fs.writeFileSync(path.join(out, 'meta.json'), JSON.stringify({ name: appName, mode: cfg.mode || 'release', type: cfg.type, job: JOB, platform: PLATFORM }));
for (const f of fs.readdirSync(out)) log('hasil: ' + f + ' ' + Math.round(fs.statSync(path.join(out, f)).size / 1048576) + ' MB');
