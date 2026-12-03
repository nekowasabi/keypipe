#!/usr/bin/osascript -l JavaScript
// Tidies the focused Slack draft with a command, touching only its prose. Usage:
//   slack-tidy.js <command>      the command reads text on stdin and prints the tidied text
//   slack-tidy.js --self-test    checks the split, the rebuild and the clipboard format
// Steps: drop the character the hotkey typed at the caret; copy the field (Cmd+A, Cmd+C) and take
// Slack's slack/texty ops (plain text elsewhere); swap every part that is not prose (an op with
// attributes such as a mention or link, an embed such as an emoji, a URL) for a marker ⟦n⟧; run
// the command on that text; put the parts back where the markers are; clear the field and paste
// the result with slack/texty. Exit 1, leaving the draft as it was: the command failed, it changed
// more than punctuation, spaces and added line breaks, or a marker is missing, repeated or out of
// order (the tidied text is then on the clipboard).
ObjC.import('AppKit');
ObjC.import('Foundation');
ObjC.import('stdlib');

const CUSTOM = 'org.chromium.web-custom-data';
const PLAIN = 'public.utf8-plain-text';
// What Opt+@ types into Chrome itself: ¥ with ATOK, “ with the ABC layout (2026-12-01), ” with the
// ABC layout on 2026-12-03 (the tidy then dropped it and the word check refused the draft).
const TYPED = ['¥', '“', '”'];
const URL_RE = /https?:\/\/[^\s<>"「」、。]+/g;

function fail(msg) {
  $.NSFileHandle.fileHandleWithStandardError.writeData($(msg + '\n').dataUsingEncoding($.NSUTF8StringEncoding));
  $.exit(1);
}

const B64 = 'ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/';
function decode64(s) {
  const out = [];
  let buf = 0, bits = 0;
  for (const c of s) {
    if (c === '=') break;
    buf = ((buf << 6) | B64.indexOf(c)) & 0xffffff;
    bits += 6;
    if (bits >= 8) { bits -= 8; out.push((buf >> bits) & 255); }
  }
  return out;
}
function encode64(bytes) {
  let s = '';
  for (let i = 0; i < bytes.length; i += 3) {
    const n = (bytes[i] << 16) | ((bytes[i + 1] || 0) << 8) | (bytes[i + 2] || 0);
    s += B64[(n >> 18) & 63] + B64[(n >> 12) & 63];
    s += i + 1 < bytes.length ? B64[(n >> 6) & 63] : '=';
    s += i + 2 < bytes.length ? B64[n & 63] : '=';
  }
  return s;
}

// Chrome's web custom data is a pickle: uint32 payload size, uint32 count, then per entry a type
// and a value, each a uint32 count of UTF-16 units and the units (little endian) padded to 4 bytes.
function readPickle(b) {
  const u32 = (i) => (b[i] | (b[i + 1] << 8) | (b[i + 2] << 16) | (b[i + 3] << 24)) >>> 0;
  const out = {};
  let at = 4;
  const count = u32(at);
  at += 4;
  const str = () => {
    const n = u32(at);
    at += 4;
    let s = '';
    for (let i = 0; i < n; i++) s += String.fromCharCode(b[at + 2 * i] | (b[at + 2 * i + 1] << 8));
    at += Math.ceil((n * 2) / 4) * 4;
    return s;
  };
  for (let i = 0; i < count && at < b.length; i++) { const k = str(); out[k] = str(); }
  return out;
}
function writePickle(entries) {
  const body = [];
  const u32 = (n) => body.push(n & 255, (n >> 8) & 255, (n >> 16) & 255, (n >>> 24) & 255);
  const str = (s) => {
    u32(s.length);
    for (let i = 0; i < s.length; i++) { const c = s.charCodeAt(i); body.push(c & 255, c >> 8); }
    while (body.length % 4) body.push(0);
  };
  u32(Object.keys(entries).length);
  for (const k of Object.keys(entries)) { str(k); str(entries[k]); }
  const n = body.length;
  return [n & 255, (n >> 8) & 255, (n >> 16) & 255, (n >>> 24) & 255].concat(body);
}

// Prose with a marker ⟦n⟧ for each part that is not prose; parts[n] is the op it stands for.
function split(ops) {
  let text = '';
  const parts = [];
  const mark = (op) => { text += '⟦' + parts.length + '⟧'; parts.push(op); };
  for (const op of ops) {
    if (typeof op.insert !== 'string' || op.attributes) { mark(op); continue; }
    let at = 0;
    for (const m of op.insert.matchAll(URL_RE)) {
      text += op.insert.slice(at, m.index);
      mark({ insert: m[0] });
      at = m.index + m[0].length;
    }
    text += op.insert.slice(at);
  }
  return { text, parts };
}

// The ops for tidied text, or null when the markers are not each part once, in order.
function rebuild(tidied, parts) {
  const ops = [];
  let at = 0, next = 0;
  for (const m of tidied.matchAll(/⟦(\d+)⟧/g)) {
    if (Number(m[1]) !== next) return null;
    if (m.index > at) ops.push({ insert: tidied.slice(at, m.index) });
    ops.push(parts[next++]);
    at = m.index + m[0].length;
  }
  if (next !== parts.length) return null;
  if (at < tidied.length) ops.push({ insert: tidied.slice(at) });
  return ops;
}
// Why the tidy changed words, or '' when it only added punctuation, spaces and line breaks. Why
// check: the prompt forbids other edits, but the LLM still dropped a sentence (確認です) in 2 of
// 5 runs and a line break after a link in 1 (2026-12-01).
const FILLER = /[\s、。，．,.!！?？]/;
function changedWords(input, output) {
  const words = (s) => Array.from(s).filter((c) => c === '\n' || !FILLER.test(c));
  const a = words(input), b = words(output);
  let j = 0;
  for (const c of a) {
    if (c === '\n') { if (b[j] === '\n') j++; else return 'a line break is gone'; continue; }
    while (b[j] === '\n') j++;
    if (b[j] !== c) return 'the words changed near ' + JSON.stringify(c);
    j++;
  }
  while (b[j] === '\n') j++;
  return j < b.length ? 'words were added' : '';
}
// Puts back the original line breaks the tidy dropped, when the words are the same. Why: the LLM
// joined a link marker and the next line in 1 of 5 runs despite the prompt (2026-12-01).
function restoreBreaks(input, output) {
  const isWord = (c) => c !== '\n' && !FILLER.test(c);
  const out = Array.from(output);
  let j = 0;
  for (const c of Array.from(input)) {
    if (c === '\n') {
      let k = j;
      while (k < out.length && !isWord(out[k]) && out[k] !== '\n') k++;
      if (out[k] === '\n') { j = k + 1; continue; }
      out.splice(k, 0, '\n');
      j = k + 1;
      continue;
    }
    if (!isWord(c)) continue;
    while (j < out.length && !isWord(out[j])) j++;
    if (out[j] !== c) return output;
    j++;
  }
  return out.join('');
}
function plainOf(ops) { return ops.map((o) => (typeof o.insert === 'string' ? o.insert : '')).join(''); }

function selfTest() {
  const eq = (a, b, what) => { if (JSON.stringify(a) !== JSON.stringify(b)) fail('self-test ' + what + ': ' + JSON.stringify(a)); };
  const e = { 'public.utf8-plain-text': '確認です @A B', 'slack/texty': '{"ops":[]}', odd: 'xyz' };
  eq(readPickle(decode64(encode64(writePickle(e)))), e, 'pickle');
  const men = { attributes: { slackmention: { id: 'U1' } }, insert: '@A B' };
  const link = { attributes: { slackslug: { url: 'https://x.com/1' } }, insert: 'x.com/1' };
  const emoji = { insert: { slackemoji: { name: 'smile' } } };
  const ops = [link, { insert: '\n確認です ' }, men, { insert: ' 見て https://ex.jp/p?q=1 です' }, emoji, { insert: '\n' }];
  const s = split(ops);
  eq(s.text, '⟦0⟧\n確認です ⟦1⟧ 見て ⟦2⟧ です⟦3⟧\n', 'split');
  eq(s.parts[2], { insert: 'https://ex.jp/p?q=1' }, 'url part');
  eq(rebuild('⟦0⟧\n確認です、⟦1⟧、見て⟦2⟧です。⟦3⟧', s.parts),
    [link, { insert: '\n確認です、' }, men, { insert: '、見て' }, { insert: 'https://ex.jp/p?q=1' }, { insert: 'です。' }, emoji], 'rebuild');
  eq(rebuild('⟦0⟧確認です。⟦2⟧⟦1⟧⟦3⟧', s.parts), null, 'out of order');
  eq(rebuild('⟦0⟧確認です。⟦1⟧⟦2⟧', s.parts), null, 'missing');
  eq(rebuild('⟦0⟧⟦1⟧⟦1⟧⟦2⟧⟦3⟧', s.parts), null, 'repeated');
  eq(plainOf([link, { insert: 'a' }, emoji]), 'x.com/1a', 'plain');
  eq(changedWords('⟦0⟧\n確認です ⟦1⟧ よろしく', '⟦0⟧\n確認です、⟦1⟧、\nよろしく。'), '', 'only punctuation');
  eq(changedWords('⟦0⟧\n確認です ⟦1⟧', '⟦0⟧\n⟦1⟧、'), 'the words changed near "確"', 'dropped words');
  eq(changedWords('⟦0⟧\n確認', '⟦0⟧確認'), 'a line break is gone', 'dropped line break');
  eq(changedWords('確認', '確認です'), 'words were added', 'added words');
  eq(restoreBreaks('⟦0⟧\n確認です ⟦1⟧', '⟦0⟧確認です、⟦1⟧。'), '⟦0⟧\n確認です、⟦1⟧。', 'break back');
  eq(restoreBreaks('a。\nb', 'a。\nb'), 'a。\nb', 'break kept');
  eq(restoreBreaks('a\nb', 'x b'), 'x b', 'words differ');
  return 'slack-tidy self-test ok';
}

// Runs command with input on stdin; its stdout, or fail with its stderr.
function runCommand(command, input) {
  const task = $.NSTask.alloc.init;
  task.launchPath = '/bin/sh';
  task.arguments = $(['-c', command]);
  const inPipe = $.NSPipe.pipe, outPipe = $.NSPipe.pipe, errPipe = $.NSPipe.pipe;
  task.standardInput = inPipe;
  task.standardOutput = outPipe;
  task.standardError = errPipe;
  task.launch;
  inPipe.fileHandleForWriting.writeData($(input).dataUsingEncoding($.NSUTF8StringEncoding));
  inPipe.fileHandleForWriting.closeFile;
  const out = outPipe.fileHandleForReading.readDataToEndOfFile;
  const err = errPipe.fileHandleForReading.readDataToEndOfFile;
  task.waitUntilExit;
  const str = (d) => $.NSString.alloc.initWithDataEncoding(d, $.NSUTF8StringEncoding).js;
  if (task.terminationStatus !== 0) fail('slack-tidy: the tidy command exited ' + task.terminationStatus + ': ' + str(err).trim());
  return str(out);
}

function run(argv) {
  if (argv[0] === '--self-test') return selfTest();
  if (!argv.length) fail('usage: slack-tidy.js <command> | --self-test');
  const se = Application('System Events');
  const pb = $.NSPasteboard.generalPasteboard;
  const copy = (keys) => { pb.clearContents; keys(); se.keystroke('c', { using: 'command down' }); delay(0.3); };
  // Why: the hotkey's modifiers may still be down; Cmd+A would arrive as Opt+Cmd+A.
  delay(0.3);
  // Why: keypipe only listens, so Chrome also gets Opt+@ and types a character at the caret.
  copy(() => se.keyCode(123, { using: 'shift down' }));
  const before = pb.stringForType($(PLAIN));
  if (!before.isNil() && TYPED.includes(before.js)) se.keyCode(51);
  else se.keyCode(124);
  copy(() => se.keystroke('a', { using: 'command down' }));
  se.keyCode(124);
  const raw = pb.dataForType(CUSTOM), plain = pb.stringForType($(PLAIN));
  let ops = null;
  if (!raw.isNil()) {
    const j = readPickle(decode64(raw.base64EncodedStringWithOptions(0).js))['slack/texty'];
    if (j) ops = JSON.parse(j).ops;
  }
  if (!ops) ops = [{ insert: plain.isNil() ? '' : plain.js }];
  const { text, parts } = split(ops);
  if (!text.trim()) fail('slack-tidy: the field is empty');
  const tidied = restoreBreaks(text, runCommand(argv.join(' '), text));
  const changed = changedWords(text, tidied);
  const result = changed ? null : rebuild(tidied, parts);
  pb.clearContents;
  if (changed) {
    pb.setStringForType($(tidied), $(PLAIN));
    fail('slack-tidy: the tidy did more than punctuation (' + changed + '); the draft is left as it was, the tidied text is on the clipboard');
  }
  if (!result) {
    pb.setStringForType($(tidied), $(PLAIN));
    fail('slack-tidy: the tidy moved or dropped a marker ⟦n⟧; the draft is left as it was, the tidied text is on the clipboard');
  }
  const item = $.NSPasteboardItem.alloc.init;
  item.setStringForType($(plainOf(result)), $(PLAIN));
  const entries = { 'public.utf8-plain-text': plainOf(result), 'slack/texty': JSON.stringify({ ops: result }) };
  item.setDataForType($.NSData.alloc.initWithBase64EncodedStringOptions($(encode64(writePickle(entries))), 0), $(CUSTOM));
  if (!pb.writeObjects($([item]))) fail('slack-tidy: could not write the clipboard');
  // Why: pasting over a selection that starts with a link dropped the prose (2026-12-01); pasting
  // into the emptied field did not.
  se.keystroke('a', { using: 'command down' });
  se.keyCode(51);
  delay(0.1);
  se.keystroke('v', { using: 'command down' });
}
