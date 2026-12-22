// Writes a .zip from a folder with forward-slash entry names and Unix permission bits, the way macOS expects it.
// Windows' Compress-Archive writes backslashes in entry names and no permission bits, which the macOS Archive
// Utility cannot use; Git Bash has no zip.
// Usage: node make-zip.js <folder> <out.zip>
'use strict';
const fs = require('fs');
const path = require('path');
const zlib = require('zlib');

const [src, out] = process.argv.slice(2);
if (!src || !out) { console.error('usage: node make-zip.js <folder> <out.zip>'); process.exit(2); }
const root = path.resolve(src);
const top = path.basename(root);

const files = [];
(function walk(dir) {
  for (const e of fs.readdirSync(dir, { withFileTypes: true }).sort((a, b) => a.name < b.name ? -1 : 1)) {
    const p = path.join(dir, e.name);
    if (e.isDirectory()) walk(p);
    else if (e.isFile()) files.push(p);
  }
})(root);

const crcTable = new Int32Array(256);
for (let n = 0; n < 256; n++) { let c = n; for (let k = 0; k < 8; k++) c = c & 1 ? 0xedb88320 ^ (c >>> 1) : c >>> 1; crcTable[n] = c; }
function crc32(buf) { let c = -1; for (let i = 0; i < buf.length; i++) c = crcTable[(c ^ buf[i]) & 0xff] ^ (c >>> 8); return (c ^ -1) >>> 0; }
function dosTime(d) {
  const t = (d.getHours() << 11) | (d.getMinutes() << 5) | (d.getSeconds() >> 1);
  const day = ((d.getFullYear() - 1980) << 9) | ((d.getMonth() + 1) << 5) | d.getDate();
  return { t, day };
}

const chunks = [];
let offset = 0;
const central = [];
for (const f of files) {
  const data = fs.readFileSync(f);
  const name = Buffer.from(top + '/' + path.relative(root, f).split(path.sep).join('/'), 'utf8');
  const mode = fs.statSync(f).mode & 0o7777;
  const { t, day } = dosTime(fs.statSync(f).mtime);
  const packed = zlib.deflateRawSync(data, { level: 9 });
  const useDeflate = packed.length < data.length;
  const stored = useDeflate ? packed : data;
  const method = useDeflate ? 8 : 0;
  const crc = crc32(data);
  const local = Buffer.alloc(30);
  local.writeUInt32LE(0x04034b50, 0); local.writeUInt16LE(20, 4); local.writeUInt16LE(0x0800, 6); local.writeUInt16LE(method, 8);
  local.writeUInt16LE(t, 10); local.writeUInt16LE(day, 12); local.writeUInt32LE(crc, 14); local.writeUInt32LE(stored.length, 18);
  local.writeUInt32LE(data.length, 22); local.writeUInt16LE(name.length, 26); local.writeUInt16LE(0, 28);
  chunks.push(local, name, stored);
  const cen = Buffer.alloc(46);
  cen.writeUInt32LE(0x02014b50, 0); cen.writeUInt16LE(0x031e, 4); cen.writeUInt16LE(20, 6); cen.writeUInt16LE(0x0800, 8);
  cen.writeUInt16LE(method, 10); cen.writeUInt16LE(t, 12); cen.writeUInt16LE(day, 14); cen.writeUInt32LE(crc, 16);
  cen.writeUInt32LE(stored.length, 20); cen.writeUInt32LE(data.length, 24); cen.writeUInt16LE(name.length, 28);
  cen.writeUInt32LE(mode << 16, 38); cen.writeUInt32LE(offset, 42);
  central.push(Buffer.concat([cen, name]));
  offset += local.length + name.length + stored.length;
}
const centralStart = offset;
const centralBuf = Buffer.concat(central);
const eocd = Buffer.alloc(22);
eocd.writeUInt32LE(0x06054b50, 0); eocd.writeUInt16LE(0, 4); eocd.writeUInt16LE(0, 6); eocd.writeUInt16LE(files.length, 8);
eocd.writeUInt16LE(files.length, 10); eocd.writeUInt32LE(centralBuf.length, 12); eocd.writeUInt32LE(centralStart, 16); eocd.writeUInt16LE(0, 20);
fs.writeFileSync(out, Buffer.concat([...chunks, centralBuf, eocd]));
console.log(`zip written: ${out}  (${files.length} files, ${(fs.statSync(out).size / 1048576).toFixed(1)} MB)`);
