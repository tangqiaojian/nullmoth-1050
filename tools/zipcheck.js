// Checks that a file is a real zip archive that the macOS Archive Utility can open, and that the entries it must
// contain are there with forward-slash names and the bytes they have on disk.
// Usage: node zipcheck.js <archive.zip> <entry> [<entry> ...]
// Entry names are compared against the archive relative to the kit folder it was made from (the first path component
// of each entry).
'use strict';
const fs = require('fs');
const path = require('path');
const zlib = require('zlib');

const file = process.argv[2];
const wanted = process.argv.slice(3);
const b = fs.readFileSync(file);

// end of central directory record
let eocd = -1;
for (let i = b.length - 22; i >= 0; i--) { if (b.readUInt32LE(i) === 0x06054b50) { eocd = i; break; } }
if (eocd < 0) { console.log('not a zip: no end-of-central-directory record'); process.exit(1); }
const count = b.readUInt16LE(eocd + 10);
let off = b.readUInt32LE(eocd + 16);
const entries = new Map();
for (let n = 0; n < count; n++) {
  if (b.readUInt32LE(off) !== 0x02014b50) { console.log('not a zip: bad central directory entry'); process.exit(1); }
  const method = b.readUInt16LE(off + 10), csize = b.readUInt32LE(off + 20), usize = b.readUInt32LE(off + 24);
  const nlen = b.readUInt16LE(off + 28), elen = b.readUInt16LE(off + 30), clen = b.readUInt16LE(off + 32), lho = b.readUInt32LE(off + 42);
  const name = b.toString('utf8', off + 46, off + 46 + nlen);
  entries.set(name, { method, csize, usize, lho });
  off += 46 + nlen + elen + clen;
}
const bad = [...entries.keys()].filter(n => n.includes('\\'));
if (bad.length) { console.log('not a usable zip: backslashes in entry names: ' + bad.slice(0, 3).join(', ')); process.exit(1); }

function read(name) {
  const e = entries.get(name);
  if (!e) return null;
  const nlen = b.readUInt16LE(e.lho + 26), elen = b.readUInt16LE(e.lho + 28);
  const start = e.lho + 30 + nlen + elen;
  const data = b.subarray(start, start + e.csize);
  return e.method === 0 ? data : e.method === 8 ? zlib.inflateRawSync(data) : null;
}
const top = wanted[0].split('/')[0];
const kitDir = path.join(path.dirname(file), top);
let ok = true;
for (const w of wanted) {
  const e = entries.get(w);
  if (!e) { console.log('missing entry: ' + w); ok = false; continue; }
  const got = read(w), disk = fs.readFileSync(path.join(kitDir, w.slice(top.length + 1)));
  if (!got || !got.equals(disk)) { console.log('content differs: ' + w); ok = false; }
}
const dirs = [...entries.keys()].filter(n => !/(^|\/)$/.test(n)).length;
const stored = [...entries.values()].filter(e => e.method === 0).length;
console.log(`zip: ${count} entries (${dirs} files), ${stored} stored without compression, ${(b.length / 1048576).toFixed(1)} MB, checks ${ok ? 'PASS' : 'FAIL'}`);
process.exit(ok ? 0 : 1);
