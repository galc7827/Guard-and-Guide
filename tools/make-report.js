#!/usr/bin/env node
/*
 * Command-line report maker (the Report Builder app is the normal way; this is for quick runs and tests).
 *
 *   node tools/make-report.js --pre before.json [--post after.json] [--updates update.json] [--client "Pat Jones"]
 *        [--nickname "Pat's laptop"] [--tech "Your name"] [--contact "phone or email"] [--note "text"]
 *        [--task 1 --task 3] [--work "Replaced the charger"] [--no-serial] [--out report.html] [--pdf]
 *   node tools/make-report.js --sample mac|win|all [--pdf]
 *
 * Includes every detected change and recommendation. --updates adds what the update step did (the visit's
 * update.json); the samples use theirs. --pdf also prints a PDF with Edge or Chrome (headless).
 * --sample all makes one report for both sample computers, as for a person with several computers.
 */
'use strict';
const fs = require('fs');
const path = require('path');
const { execFileSync } = require('child_process');
const { pathToFileURL } = require('url');
const KB = require('../kit/app/kb.js');
const Engine = require('../kit/app/engine.js');
const Render = require('../kit/app/render.js');

function parseArgs(argv) {
  const o = { task: [], work: [] };
  for (let i = 0; i < argv.length; i++) {
    const a = argv[i];
    if (!a.startsWith('--')) throw new Error('Unexpected argument: ' + a);
    const key = a.slice(2);
    if (key === 'pdf' || key === 'no-serial' || key === 'help') { o[key] = true; continue; }
    const val = argv[++i];
    if (val == null) throw new Error('Missing value for ' + a);
    if (key === 'task' || key === 'work') o[key].push(val);
    else o[key] = val;
  }
  return o;
}

function readJson(file) {
  return JSON.parse(fs.readFileSync(file, 'utf8').replace(/^\uFEFF/, ''));
}

function findBrowser() {
  const env = process.env;
  const list = process.platform === 'win32'
    ? [env['ProgramFiles(x86)'], env.ProgramFiles, env.LOCALAPPDATA].filter(Boolean).flatMap((d) => [
      path.join(d, 'Microsoft', 'Edge', 'Application', 'msedge.exe'),
      path.join(d, 'Google', 'Chrome', 'Application', 'chrome.exe')])
    : process.platform === 'darwin'
      ? ['/Applications/Microsoft Edge.app/Contents/MacOS/Microsoft Edge', '/Applications/Google Chrome.app/Contents/MacOS/Google Chrome']
      : ['/usr/bin/microsoft-edge', '/usr/bin/google-chrome', '/usr/bin/chromium', '/usr/bin/chromium-browser'];
  return list.find((p) => fs.existsSync(p)) || null;
}

function printPdf(htmlFile, pdfFile) {
  const exe = findBrowser();
  if (!exe) throw new Error('No Edge or Chrome found for PDF printing. Open the .html file and use Print > Save as PDF instead.');
  const profile = fs.mkdtempSync(path.join(require('os').tmpdir(), 'checkup-pdf-'));
  try {
    execFileSync(exe, ['--headless=new', '--disable-gpu', '--no-first-run', '--no-default-browser-check',
      '--user-data-dir=' + profile, '--no-pdf-header-footer', '--print-to-pdf=' + pdfFile,
      pathToFileURL(htmlFile).href], { stdio: 'ignore', timeout: 120000 });
  } finally {
    fs.rmSync(profile, { recursive: true, force: true });
  }
  if (!fs.existsSync(pdfFile) || fs.statSync(pdfFile).size < 1000) throw new Error('PDF was not created');
}

function main() {
  const o = parseArgs(process.argv.slice(2));
  if (o.help || (!o.pre && !o.sample)) {
    console.log(fs.readFileSync(__filename, 'utf8').split('*/')[0].replace(/^#!.*\n\/\*\n?/, '').replace(/^ \* ?/gm, ''));
    return;
  }
  const dir = path.join(__dirname, '..', 'docs', 'samples');
  const today = new Date().toISOString().slice(0, 10);
  const sampleMeta = (key) => {
    const src = fs.readFileSync(path.join(__dirname, '..', 'kit', 'app', 'samples.js'), 'utf8');
    const sandbox = { window: {} };
    new Function('window', src)(sandbox.window);
    return sandbox.window.CHECKUP_SAMPLES[key].meta;
  };
  // The same input the Report Builder makes: every change and recommendation, plus the
  // ticked tasks, extra work and (samples only) the sign-in password checklist.
  const inputFor = (pre, post, meta, updates) => {
    const taskSel = {};
    (meta.tasks || []).concat(o.task.map(Number)).forEach((i) => { if (KB.commonTasks[i]) taskSel[i] = true; });
    return Engine.reportInput(Engine.analyze(pre, post, { updates }), {
      pw: meta.password, taskSel,
      fields: {
        client: o.client || meta.client || '', nickname: o.nickname || meta.deviceNickname || '',
        tech: o.tech || '', contact: o.contact || '', reportDate: today,
        note: o.note != null ? o.note : meta.note || '',
        otherWork: (meta.otherWork || []).concat(o.work).join('\n'),
        optSerial: !o['no-serial']
      }
    });
  };
  const stems = { mac: 'mac-2011', win: 'windows10' };
  const sampleUpdates = (stem) => { const f = path.join(dir, stem + '-update.json'); return fs.existsSync(f) ? readJson(f) : null; };
  let html;
  let warnings = [];
  if (o.sample === 'all') {
    const items = Object.keys(stems).map((k) => {
      const input = inputFor(readJson(path.join(dir, stems[k] + '-pre.json')), readJson(path.join(dir, stems[k] + '-post.json')), Object.assign({}, sampleMeta(k), { client: 'Pat Jones' }), sampleUpdates(stems[k]));
      return { model: input.model, input };
    });
    html = Render.renderCombined(items, { client: 'Pat Jones', technician: o.tech || '', contact: o.contact || '', reportDate: today });
    o.out = o.out || path.join(dir, 'combined-report.html');
  } else {
    let pre;
    let post;
    let updates = o.updates ? readJson(o.updates) : null;
    let meta = {};
    if (o.sample) {
      const stem = stems[o.sample];
      if (!stem) throw new Error('--sample must be mac, win or all');
      pre = readJson(path.join(dir, stem + '-pre.json'));
      post = readJson(path.join(dir, stem + '-post.json'));
      meta = sampleMeta(o.sample);
      if (!updates) updates = sampleUpdates(stem);
      o.out = o.out || path.join(dir, stem + '-report.html');
    } else {
      // A lone file is reported as a single check-up.
      pre = readJson(o.pre);
      post = o.post ? readJson(o.post) : null;
    }
    const input = inputFor(pre, post, meta, updates);
    html = Render.renderReport(input.model, input);
    warnings = input.model.warnings;
  }
  const out = path.resolve(o.out || 'checkup-report.html');
  fs.writeFileSync(out, html);
  console.log('Report: ' + out);
  warnings.forEach((w) => console.log('Warning: ' + w));
  if (o.pdf) {
    const pdf = out.replace(/\.html?$/i, '') + '.pdf';
    printPdf(out, pdf);
    console.log('PDF:    ' + pdf);
  }
}

try {
  main();
} catch (e) {
  console.error('Error: ' + e.message);
  process.exit(1);
}
