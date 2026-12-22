// Stands in for macOS PlistBuddy and plutil on Windows, so the config-editing logic of run.sh can be exercised.
// Usage: node pbtool.js pb  -c "<command>" <file>        (PlistBuddy)
//        node pbtool.js plutil <plutil arguments>       (plutil)
// It models how those tools are believed to behave; it is a test double, not the real thing.
'use strict';
const fs = require('fs');
const mode = process.argv[2];

// ---------------------------------------------------------------- minimal XML plist
function unesc(s) {
  return s.replace(/&#x([0-9a-f]+);/gi, (m, n) => String.fromCodePoint(parseInt(n, 16)))
    .replace(/&#(\d+);/g, (m, n) => String.fromCodePoint(+n))
    .replace(/&lt;/g, '<').replace(/&gt;/g, '>').replace(/&quot;/g, '"').replace(/&apos;/g, "'").replace(/&amp;/g, '&');
}
function esc(s) { return String(s).replace(/&/g, '&amp;').replace(/</g, '&lt;').replace(/>/g, '&gt;'); }
function parse(xml) {
  const re = /<key>([\s\S]*?)<\/key>|<dict\s*\/>|<dict>|<\/dict>|<array\s*\/>|<array>|<\/array>|<string>([\s\S]*?)<\/string>|<string\/>|<integer>([\s\S]*?)<\/integer>|<real>([\s\S]*?)<\/real>|<data>([\s\S]*?)<\/data>|<true\s*\/>|<false\s*\/>/g;
  const stack = []; let root; let key = null; let m;
  const push = v => { const top = stack[stack.length - 1]; if (!top) { root = v; return; }
    if (Array.isArray(top.p)) top.p.push(v); else { top.p[key] = v; key = null; } };
  while ((m = re.exec(xml))) {
    if (m[1] !== undefined) key = unesc(m[1]);
    else if (m[0].startsWith('<dict')) { const o = {}; push(o); if (m[0] === '<dict>') stack.push({ p: o }); }
    else if (m[0].startsWith('<array')) { const a = []; push(a); if (m[0] === '<array>') stack.push({ p: a }); }
    else if (m[0] === '</dict>' || m[0] === '</array>') stack.pop();
    else if (m[0].startsWith('<string')) push({ t: 's', v: unesc(m[2] || '') });
    else if (m[0].startsWith('<integer')) push({ t: 'i', v: unesc(m[3]) });
    else if (m[0].startsWith('<real')) push({ t: 'r', v: unesc(m[4]) });
    else if (m[0].startsWith('<data')) push({ t: 'd', v: m[5].replace(/\s+/g, '') });
    else push({ t: 'b', v: m[0].startsWith('<true') });
  }
  if (!root) throw new Error('not a plist');
  return root;
}
function ser(v, ind) {
  const pad = '    '.repeat(ind), pad1 = '    '.repeat(ind + 1);
  if (Array.isArray(v)) { if (!v.length) return pad + '<array/>\n'; return pad + '<array>\n' + v.map(x => ser(x, ind + 1)).join('') + pad + '</array>\n'; }
  if (v && v.t) {
    switch (v.t) {
      case 's': return pad + '<string>' + esc(v.v) + '</string>\n';
      case 'i': return pad + '<integer>' + v.v + '</integer>\n';
      case 'r': return pad + '<real>' + v.v + '</real>\n';
      case 'd': return pad + '<data>\n' + v.v.match(/.{1,72}/g).map(l => pad1 + l + '\n').join('') + pad + '</data>\n';
      default: return pad + (v.v ? '<true/>' : '<false/>') + '\n';
    }
  }
  const keys = Object.keys(v); if (!keys.length) return pad + '<dict/>\n';
  return pad + '<dict>\n' + keys.map(k => pad1 + '<key>' + esc(k) + '</key>\n' + ser(v[k], ind + 1)).join('') + pad + '</dict>\n';
}
const read = f => parse(fs.readFileSync(f, 'utf8'));
const write = (f, v) => fs.writeFileSync(f, '<?xml version="1.0" encoding="UTF-8"?>\n<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">\n<plist version="1.0">\n' + ser(v, 0) + '</plist>\n');

const isLeaf = v => !Array.isArray(v) && (v === null || typeof v !== 'object' || 't' in v);
function leafText(v) {
  if (v.t === 's') return v.v;
  if (v.t === 'b') return v.v ? 'true' : 'false';
  if (v.t === 'i' || v.t === 'r') return v.v;
  return '<' + v.v + '>';
}
function leafJson(v) { if (v.t === 'd') throw new Error('invalid object in plist for JSON format'); if (v.t === 's') return v.v; if (v.t === 'b') return v.v; return Number(v.v); }
function toJson(v) { if (Array.isArray(v)) return v.map(toJson); if (isLeaf(v)) return leafJson(v); const o = {}; for (const k of Object.keys(v)) o[k] = toJson(v[k]); return o; }
// NSJSONSerialization style: sorted keys, "key" : value, two-space indent
function prettyJson(v, ind) {
  const pad = '  '.repeat(ind), pad1 = '  '.repeat(ind + 1);
  if (Array.isArray(v)) { if (!v.length) return '[]'; return '[\n' + v.map(x => pad1 + prettyJson(x, ind + 1)).join(',\n') + '\n' + pad + ']'; }
  if (v !== null && typeof v === 'object') { const ks = Object.keys(v).sort(); if (!ks.length) return '{}';
    return '{\n' + ks.map(k => pad1 + JSON.stringify(k) + ' : ' + prettyJson(v[k], ind + 1)).join(',\n') + '\n' + pad + '}'; }
  return JSON.stringify(v);
}

// ---------------------------------------------------------------- PlistBuddy
function show(v, ind, out) {
  const pad = '    '.repeat(ind);
  if (Array.isArray(v)) { out.push(pad + 'Array {'); v.forEach(x => show(x, ind + 1, out)); out.push(pad + '}'); }
  else if (!isLeaf(v)) { out.push(pad + 'Dict {'); for (const k of Object.keys(v)) { const x = v[k];
    if (isLeaf(x)) out.push('    '.repeat(ind + 1) + k + ' = ' + leafText(x)); else { out.push('    '.repeat(ind + 1) + k + ' = ' + (Array.isArray(x) ? 'Array' : 'Dict') + ' {'); showInner(x, ind + 1, out); } }
    out.push(pad + '}'); }
  else out.push(pad + leafText(v));
}
function showInner(v, ind, out) {
  const pad = '    '.repeat(ind);
  if (Array.isArray(v)) v.forEach(x => show(x, ind + 1, out));
  else for (const k of Object.keys(v)) { const x = v[k];
    if (isLeaf(x)) out.push('    '.repeat(ind + 1) + k + ' = ' + leafText(x)); else { out.push('    '.repeat(ind + 1) + k + ' = ' + (Array.isArray(x) ? 'Array' : 'Dict') + ' {'); showInner(x, ind + 1, out); } }
  out.push(pad + '}');
}
function pb(argv) {
  const ci = argv.indexOf('-c'); if (ci < 0) { console.error('usage: PlistBuddy -c <command> <file>'); return 1; }
  const cmd = argv[ci + 1]; const file = argv[argv.length - 1];
  let root; try { root = read(file); } catch (e) { console.error('Could not open file: ' + file); return 1; }
  const sp = cmd.indexOf(':');
  const verb = (sp < 0 ? cmd : cmd.slice(0, sp)).trim();
  const rest = sp < 0 ? '' : cmd.slice(sp + 1);
  // "<path> <type> [value]" or "<path> [value]": the path is the first token, the value is the rest
  const trimmed = rest.trim();
  const sp1 = trimmed.search(/\s/);
  const pathStr = sp1 < 0 ? trimmed : trimmed.slice(0, sp1);
  const tail = sp1 < 0 ? "" : trimmed.slice(sp1).trim();
  const comps = pathStr.split(":");
  const path = comps;
  const fail = msg => { console.error(msg); return 1; };
  const locate = () => {   // -> {c, k} container + last key
    let c = root;
    for (let i = 0; i < path.length - 1; i++) {
      const k = path[i]; const nx = Array.isArray(c) ? c[+k] : c ? c[k] : undefined;
      if (nx === undefined || isLeaf(nx)) return null; c = nx;
    }
    return { c, k: path[path.length - 1] };
  };
  let modified = false;
  if (verb === 'Print') {
    if (!path.length || (path.length === 1 && path[0] === '')) { const out = []; show(root, 0, out); console.log(out.join('\n')); return 0; }
    const L = locate(); if (!L) return fail('Print: Entry, ":' + path.join(':') + '", Does Not Exist');
    const v = Array.isArray(L.c) ? L.c[+L.k] : L.c[L.k];
    if (v === undefined) return fail('Print: Entry, ":' + path.join(':') + '", Does Not Exist');
    const out = []; show(v, 0, out); console.log(out.join('\n')); return 0;
  }
  if (verb === 'Delete') { const L = locate(); if (!L) return fail('Delete: Entry, ":' + path.join(':') + '", Does Not Exist');
    if (Array.isArray(L.c)) { if (+L.k >= L.c.length) return fail('no item at that index'); L.c.splice(+L.k, 1); } else { if (!(L.k in L.c)) return fail('Delete: Entry ... Does Not Exist'); delete L.c[L.k]; }
    modified = true; }
  else if (verb === 'Set') { const L = locate(); if (!L || Array.isArray(L.c)) return fail('Set: Entry, ":' + path.join(':') + '", Does Not Exist');
    if (!(L.k in L.c)) return fail('Set: Entry, ":' + path.join(':') + '", Does Not Exist'); L.c[L.k] = { t: 's', v: tail }; modified = true; }
  else if (verb === 'Add') {
    const L = locate();
    if (!L) return fail('Add: Entry, ":' + path.join(':') + '", Does Not Exist (a parent is missing)');
    const t = tail.split(/\s+/)[0]; const val = tail.slice(t.length).trim();
    let nv; if (t === 'dict') nv = {}; else if (t === 'array') nv = []; else if (t === 'bool') nv = { t: 'b', v: val === 'true' || val === 'YES' }; else if (t === 'string') nv = { t: 's', v: val }; else return fail('unknown type ' + t);
    if (Array.isArray(L.c)) {
      if (process.env.MOCK_PB_ADD_REFUSE === '1' && t === 'dict') return fail('Add: kernel:Add:' + L.k + ': Entry Already Exists Or Index Too High');
      if (+L.k > L.c.length) return fail('Add: kernel:Add:' + L.k + ': Index Too High'); L.c[+L.k] = nv; }
    else { if (L.k in L.c) return fail('Add: Entry, ":' + path.join(':') + '", Already Exists'); L.c[L.k] = nv; }
    modified = true;
  }
  else return fail('unknown command ' + verb);
  if (modified) write(file, root);
  return 0;
}

// ---------------------------------------------------------------- plutil
function plutil(argv) {
  const a = argv.slice(); const file = a[a.length - 1];
  const op = a.shift();
  let root; try { root = read(file); } catch (e) { console.error(file + ': invalid plist'); return 1; }
  if (op === '-lint') { console.log(file + ': OK'); return 0; }
  const keypath = a.shift().split('.');
  let modified = false;
  if (op === '-extract') {
    const fmt = a.shift(); const of = a[a.indexOf('-o') + 1];
    let v = root; for (const k of keypath) { v = Array.isArray(v) ? v[+k] : v ? v[k] : undefined; if (v === undefined) { console.error(keypath.join('.') + ': No value at that key path or invalid key path: ' + keypath.join('.')); return 1; } }
    if (fmt !== 'json') { console.error('unsupported format in this stand-in'); return 1; }
    let j; try { j = prettyJson(toJson(v), 0); } catch (e) { console.error(e.message); return 1; }
    if (of === '-') console.log(j); else fs.writeFileSync(of, j + '\n');
    return 0;
  }
  const flagIdx = a.findIndex(x => x === '-string' || '-bool' || '-json'); const flag = a[flagIdx]; const val = a[flagIdx + 1];
  const mk = () => flag === '-string' ? { t: 's', v: val } : flag === '-bool' ? { t: 'b', v: val === 'true' || val === 'YES' } : parseJson(val);
  function parseJson(t) { const j = JSON.parse(t); const conv = x => Array.isArray(x) ? x.map(conv) : (x !== null && typeof x === 'object') ? Object.fromEntries(Object.keys(x).map(k => [k, conv(x[k])])) : { t: typeof x === 'boolean' ? 'b' : typeof x === 'string' ? 's' : (Number.isInteger(x) ? 'i' : 'r'), v: x }; return conv(j); }
  if (op === '-insert' || op === '-replace') {
    let c = root; let ok = true;
    for (let i = 0; i < keypath.length - 1; i++) { const nx = Array.isArray(c) ? c[+keypath[i]] : c ? c[keypath[i]] : undefined; if (nx === undefined || isLeaf(nx)) { ok = false; break; } c = nx; }
    if (!c) { console.error('Could not open file'); return 1; }
    if (!ok) { console.error(keypath.join('.') + ': No value at that key path or invalid key path: ' + keypath.join('.')); return 1; }
    const last = keypath[keypath.length - 1];
    const exists = Array.isArray(c) ? +last < c.length : last in c;
    if (op === '-insert' && exists) { console.error(keypath.join('.') + ': Already Exists'); return 1; }
    if (op === '-replace' && !exists && !Array.isArray(c) && false) { return 1; }
    if (Array.isArray(c)) c[+last] = mk(); else c[last] = mk();
    modified = true;
  }
  if (op === '-remove') {
    let c = root; let ok = true;
    for (let i = 0; i < keypath.length - 1; i++) { const nx = Array.isArray(c) ? c[+keypath[i]] : c ? c[keypath[i]] : undefined; if (nx === undefined || isLeaf(nx)) { ok = false; break; } c = nx; }
    const last = keypath[keypath.length - 1];
    if (!ok || (Array.isArray(c) ? +last >= c.length : !(last in c))) { console.error(keypath.join('.') + ': Could not remove value from plist'); return 1; }
    if (Array.isArray(c)) c.splice(+last, 1); else delete c[last];
    write(file, root); return 0;
  }
  if (modified) write(file, root);
  return 0;
}

try { process.exit(mode === 'pb' ? pb(process.argv.slice(3)) : plutil(process.argv.slice(3))); }
catch (e) { console.error(e.message); process.exit(1); }
