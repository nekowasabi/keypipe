#!/usr/bin/osascript -l JavaScript
// Pastes the text on stdin over the whole focused field, keeping Slack mentions. Before pasting it
// copies the field (Cmd+A, Cmd+C); when the copy carries Slack's slack/texty JSON (Slack in Chrome),
// every mention op in it whose label ("@Name") appears in the new text, in order, goes back in as
// a mention, and the paste carries slack/texty too. Elsewhere it pastes plain text. The new text is
// left on the clipboard. Exit 1: a mention's label is missing from the new text, so nothing is
// pasted and the draft stays as it was (the new text is on the clipboard), or the clipboard could
// not be written.
// shell/slack-paste.js --self-test checks the clipboard format and the rebuild without keys.
ObjC.import('AppKit');
ObjC.import('Foundation');
ObjC.import('stdlib');

const CUSTOM = 'org.chromium.web-custom-data';
const PLAIN = 'public.utf8-plain-text';

function stdin() {
  const d = $.NSFileHandle.fileHandleWithStandardInput.readDataToEndOfFile;
  return $.NSString.alloc.initWithDataEncoding(d, $.NSUTF8StringEncoding).js;
}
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
function bytesOf(data) { return decode64(data.base64EncodedStringWithOptions(0).js); }
function dataOf(bytes) { return $.NSData.alloc.initWithBase64EncodedStringOptions($(encode64(bytes)), 0); }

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

// Splits text into ops, turning each mention's label back into that mention, in order.
function rebuild(text, mentions) {
  const ops = [], missing = [];
  let at = 0;
  for (const m of mentions) {
    const i = text.indexOf(m.insert, at);
    if (i < 0) { missing.push(m.insert); continue; }
    if (i > at) ops.push({ insert: text.slice(at, i) });
    ops.push(m);
    at = i + m.insert.length;
  }
  if (at < text.length) ops.push({ insert: text.slice(at) });
  return { ops, missing };
}

function selfTest() {
  const eq = (a, b, what) => { if (JSON.stringify(a) !== JSON.stringify(b)) fail('self-test ' + what + ': ' + JSON.stringify(a)); };
  const e = { 'public.utf8-plain-text': '確認です @A B', 'slack/texty': '{"ops":[]}', odd: 'xyz' };
  eq(readPickle(decode64(encode64(writePickle(e)))), e, 'pickle');
  const m = { attributes: { slackmention: { id: 'U1', label: '@A B' } }, insert: '@A B' };
  eq(rebuild('確認です、@A B、よろしく。', [m]).ops, [{ insert: '確認です、' }, m, { insert: '、よろしく。' }], 'rebuild');
  eq(rebuild('@A B', [m]).ops, [m], 'rebuild alone');
  eq(rebuild('x @A', [m]), { ops: [{ insert: 'x @A' }], missing: ['@A B'] }, 'rebuild missing');
  return 'slack-paste self-test ok';
}

function run(argv) {
  if (argv[0] === '--self-test') return selfTest();
  const text = stdin();
  const se = Application('System Events');
  // Why: the hotkey's modifiers may still be down; Cmd+A would arrive as Opt+Cmd+A.
  delay(0.3);
  const pb = $.NSPasteboard.generalPasteboard;
  pb.clearContents;
  se.keystroke('a', { using: 'command down' });
  se.keystroke('c', { using: 'command down' });
  delay(0.3);
  const raw = pb.dataForType(CUSTOM);
  let texty = null;
  if (!raw.isNil()) {
    const j = readPickle(bytesOf(raw))['slack/texty'];
    if (j) texty = JSON.parse(j);
  }
  const mentions = texty ? texty.ops.filter((o) => o.attributes && o.attributes.slackmention) : [];
  const { ops, missing } = rebuild(text, mentions);
  // Why: a mention the LLM dropped or reworded cannot be put back, and pasting would lose it; the
  // draft with its mentions is worth more than the tidy.
  if (missing.length) {
    pb.clearContents;
    pb.setStringForType($(text), $(PLAIN));
    se.keyCode(124);
    fail('slack-paste: the tidy dropped or changed ' + missing.join(', ') + '; the draft is left as it was, the tidied text is on the clipboard');
  }

  pb.clearContents;
  const item = $.NSPasteboardItem.alloc.init;
  item.setStringForType($(text), $(PLAIN));
  if (mentions.length) {
    const entries = { 'public.utf8-plain-text': text, 'slack/texty': JSON.stringify({ ops }) };
    item.setDataForType(dataOf(writePickle(entries)), $(CUSTOM));
  }
  if (!pb.writeObjects($([item]))) fail('slack-paste: could not write the clipboard');
  se.keystroke('a', { using: 'command down' });
  se.keystroke('v', { using: 'command down' });
}
