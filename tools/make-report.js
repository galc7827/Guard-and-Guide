#!/usr/bin/env node
/*
 * Command-line report maker (the Report Builder app is the normal way; this is for quick runs and tests).
 *
 *   node tools/make-report.js --pre before.json [--post after.json] [--client "Pat Jones"]
 *        [--nickname "Pat's laptop"] [--tech "Your name"] [--contact "phone or email"] [--note "text"]
 *        [--task 1 --task 3] [--work "Replaced the charger"] [--no-serial] [--out report.html] [--pdf]
 *   node tools/make-report.js --sample mac|win [--pdf]
 *
 * Includes every detected change and recommendation. --pdf also prints a PDF with Edge or Chrome (headless).
 */
'use strict';
const fs = require('fs');
const path = require('path');
const { execFileSync } = require('child_process');
const { pathToFileURL } = require('url');
const KB = require('../app/kb.js');
const Engine = require('../app/engine.js');
const Render = require('../app/render.js');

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
  let pre;
  let post;
  let meta = {};
  if (o.sample) {
    const stem = { mac: 'mac-2011', win: 'windows10' }[o.sample];
    if (!stem) throw new Error('--sample must be mac or win');
    const dir = path.join(__dirname, '..', 'samples');
    pre = readJson(path.join(dir, stem + '-pre.json'));
    post = readJson(path.join(dir, stem + '-post.json'));
    const src = fs.readFileSync(path.join(__dirname, '..', 'app', 'samples.js'), 'utf8');
    const sandbox = { window: {} };
    new Function('window', src)(sandbox.window);
    meta = sandbox.window.CHECKUP_SAMPLES[o.sample].meta;
    o.out = o.out || path.join(dir, stem + '-report.html');
  } else {
    pre = readJson(o.pre);
    post = o.post ? readJson(o.post) : null;
  }
  // A lone file is reported as a single check-up; if it was an "after" file, treat it as the latest state.
  // The sign-in password checklist (samples only; the Report Builder has tick boxes for it).
  const model = Engine.withPassword(Engine.analyze(pre, post), meta.password);
  const pw = model.password || {};
  const tasks = (meta.tasks || []).concat(o.task.map(Number)).map((i) => KB.commonTasks[i]).filter(Boolean);
  const actions = model.changes.filter((c) => c.kind !== 'worse').map((c) => c.text).concat(pw.action ? [pw.action] : [], tasks, meta.otherWork || [], o.work);
  const input = {
    meta: {
      client: o.client || meta.client || '',
      deviceNickname: o.nickname || meta.deviceNickname || '',
      technician: o.tech || '',
      contact: o.contact || '',
      reportDate: new Date().toISOString().slice(0, 10),
      note: o.note != null ? o.note : meta.note || ''
    },
    actions,
    recs: model.recs.concat(pw.rec ? [pw.rec] : []),
    options: { tips: true, appendix: true, serial: !o['no-serial'] }
  };
  input.summary = Engine.summaryText(Object.assign({}, model, { meta: input.meta }));
  const html = Render.renderReport(model, input);
  const out = path.resolve(o.out || 'checkup-report.html');
  fs.writeFileSync(out, html);
  console.log('Report: ' + out);
  if (model.warnings.length) model.warnings.forEach((w) => console.log('Warning: ' + w));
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
