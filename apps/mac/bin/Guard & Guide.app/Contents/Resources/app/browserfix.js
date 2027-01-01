/*
 * Guard & Guide: blocks the notifications of websites in a browser's own settings file.
 *
 *   QacBrowserFix.blockNotifications(text, hosts)   { text, changed }, or null
 *
 * TEXT is the file "Preferences" of one profile of Chrome, Edge or Brave (JSON), read while that browser is
 * closed; HOSTS the websites to block, as the check names them. The file belongs to the browser, so it is never
 * parsed and written again as a whole: a small scanner walks the text to
 *   profile > content_settings > exceptions > notifications
 * and there, at the websites asked for, only the digit of "setting": 1 (allow) becomes 2 (block). The new text has
 * the same length, and everything else in it is the same, letter for letter. CHANGED is the number of digits.
 * null: the text is not what this expects (cut off, not JSON, a name twice), and nothing may be written.
 * Used by the Mac app (apps/mac/src/QacFix.m), which keeps nothing of the file. Runs in JavaScriptCore and in node.
 * Plain ES5 and pure ASCII.
 */
(function (root, factory) {
  if (typeof module === 'object' && module.exports) module.exports = factory();
  else root.QacBrowserFix = factory();
}(typeof self !== 'undefined' ? self : this, function () {
  'use strict';

  var PATH = ['profile', 'content_settings', 'exceptions', 'notifications'];
  var QUOTE = 34, COMMA = 44, COLON = 58, BACKSLASH = 92, OPEN = 123, CLOSE = 125, OPEN_LIST = 91, CLOSE_LIST = 93;

  // The website of one line, by the same rule as the check (collect/mac-update/extensions.js, notifHost).
  function notifHost(key) {
    var k = String(key).split(',')[0];
    k = k.replace(/^[A-Za-z][A-Za-z0-9+.\-]*:\/\//, '').replace(/^\[\*\.\]/, '').replace(/^\*\./, '').replace(/[\/?#].*$/, '').replace(/:\d+$/, '');
    k = k.replace(/^\s+|\s+$/g, '').toLowerCase();
    if (k === '' || k.length > 253 || !/^[^\s:\/\\*,\[\]@]+$/.test(k)) return '';
    return k;
  }

  function odd() { throw new Error('not as expected'); }
  function blank(t, i) {
    var c = t.charCodeAt(i);
    while (c === 32 || c === 10 || c === 13 || c === 9) c = t.charCodeAt(++i);
    return i;
  }
  // The place after the string that starts at I (a quote inside it has an odd number of backslashes before it).
  function stringEnd(t, i) {
    var j = i, k;
    if (t.charCodeAt(i) !== QUOTE) odd();
    for (;;) {
      j = t.indexOf('"', j + 1);
      if (j < 0) odd();
      for (k = j - 1; k > i && t.charCodeAt(k) === BACKSLASH;) k--;
      if ((j - 1 - k) % 2 === 0) return j + 1;
    }
  }
  // The place after the value that starts at I. (Braces inside a string count for nothing.)
  function valueEnd(t, i) {
    var c = t.charCodeAt(i), deep = 0, j = i;
    if (c === QUOTE) return stringEnd(t, i);
    if (c !== OPEN && c !== OPEN_LIST) {
      while (/[-+.0-9A-Za-z]/.test(t.charAt(j))) j++;
      return j > i ? j : odd();
    }
    for (; j < t.length;) {
      c = t.charCodeAt(j);
      if (c === QUOTE) { j = stringEnd(t, j); continue; }
      j++;
      if (c === OPEN || c === OPEN_LIST) deep++;
      else if ((c === CLOSE || c === CLOSE_LIST) && --deep === 0) return j;
    }
    return odd();
  }
  // EACH(name, start, end) for every line of the object at I (start to end: its value).
  function lines(t, i, each) {
    var seen = {}, end, name, c;
    if (t.charCodeAt(i) !== OPEN) odd();
    i = blank(t, i + 1);
    if (t.charCodeAt(i) === CLOSE) return;
    for (;;) {
      end = stringEnd(t, i);
      name = JSON.parse(t.slice(i, end));
      if (seen['$' + name]) odd();   // (twice: which one the browser reads is not known here)
      seen['$' + name] = true;
      i = blank(t, end);
      if (t.charCodeAt(i) !== COLON) odd();
      i = blank(t, i + 1);
      end = valueEnd(t, i);
      each(name, i, end);
      i = blank(t, end);
      c = t.charCodeAt(i);
      if (c === CLOSE) return;
      if (c !== COMMA) odd();
      i = blank(t, i + 1);
    }
  }
  // Where the value of NAME in the object at I starts; -1 when it is not there.
  function placeOf(t, i, name) {
    var at = -1;
    lines(t, i, function (n, start) { if (n === name) at = start; });
    return at;
  }

  // The places of the digits to change.
  function digits(t, hosts) {
    var want = {}, out = [], at = blank(t, 0), i;
    for (i = 0; i < hosts.length; i++) want['$' + String(hosts[i]).toLowerCase()] = true;
    for (i = 0; i < PATH.length; i++) {
      at = placeOf(t, at, PATH[i]);
      if (at < 0) return out;   // (no website was ever asked about notifications)
    }
    lines(t, at, function (key, start) {
      var h = notifHost(key), v;
      if (!h || !want['$' + h] || t.charCodeAt(start) !== OPEN) return;
      v = placeOf(t, start, 'setting');
      if (v < 0) return;
      if (JSON.parse(t.slice(v, valueEnd(t, v))) !== 1) return;
      if (valueEnd(t, v) !== v + 1) odd();   // (1.0 is 1 too, but no browser writes it so)
      out.push(v);
    });
    return out;
  }

  function blockNotifications(text, hosts) {
    var at, out = [], from = 0, i;
    if (typeof text !== 'string' || Object.prototype.toString.call(hosts) !== '[object Array]') return null;
    try {
      JSON.parse(text);
      at = digits(text, hosts);
      for (i = 0; i < at.length; i++) {
        out.push(text.slice(from, at[i]), '2');
        from = at[i] + 1;
      }
      out = out.join('') + text.slice(from);
      JSON.parse(out);
      if (out.length !== text.length || digits(out, hosts).length) return null;
      return { text: out, changed: at.length };
    } catch (e) { return null; }
  }

  return { blockNotifications: blockNotifications };
}));
