// Lists and unpacks a macOS .pkg (xar) archive: the TOC, every stored file, and the component
// Payload (pbzx-wrapped xz streams around a cpio archive) as a directory tree.
// Usage: node xar.js <file.pkg> <out-dir>
// Uses the `xz` executable from PATH for xz/lzma payloads; bzip2 entries are listed only.
'use strict';
const fs = require('fs');
const path = require('path');
const zlib = require('zlib');
const { spawnSync } = require('child_process');

const [pkgPath, outDir] = process.argv.slice(2);
if (!pkgPath || !outDir) { console.error('usage: node xar.js <file.pkg> <out-dir>'); process.exit(2); }
fs.mkdirSync(outDir, { recursive: true });

const buf = fs.readFileSync(pkgPath);
if (buf.toString('latin1', 0, 4) !== 'xar!') throw new Error('not a xar archive');
const hdrSize = buf.readUInt16BE(4);
const tocLen = Number(buf.readBigUInt64BE(8));
const toc = zlib.inflateSync(buf.subarray(hdrSize, hdrSize + tocLen)).toString('utf8');
const heap = hdrSize + tocLen;

const attrs = s => { const o = {}; for (const m of s.matchAll(/([\w-]+)="([^"]*)"/g)) o[m[1]] = m[2]; return o; };

const entries = [];
{
  const stack = [];
  let cur = null;
  // In a xar TOC the <data> block comes before <type> and <name>, so each file is finished at its </file>.
  const re = /<file\b[^>]*>|<\/file>|<name>([^<]*)<\/name>|<type>([^<]*)<\/type>|<data>([\s\S]*?)<\/data>/g;
  let m;
  const child = (block, tag) => { const r = block.match(new RegExp('<' + tag + '>([^<]*)</' + tag + '>')); return r ? r[1] : undefined; };
  while ((m = re.exec(toc))) {
    if (m[0].startsWith('<file')) { cur = { dir: false }; }
    else if (m[0] === '</file>') {
      if (cur && cur.dir) stack.push(cur.name);
      if (cur && cur.data) {
        const d = cur.data;
        entries.push({ path: [...stack, cur.name].join('/'), offset: +child(d, 'offset'), length: +child(d, 'length'), size: +child(d, 'size'),
                       enc: (d.match(/<encoding[^>]*style="([^"]+)"/) || [])[1] || 'application/octet-stream' });
      }
      cur = null;
    }
    else if (m[1] !== undefined) { if (cur) cur.name = m[1]; }
    else if (m[2] !== undefined) { if (cur && m[2] === 'directory') cur.dir = true; }
    else if (m[3] !== undefined) { if (cur) cur.data = m[3]; }
  }
}

// The labels in the TOC do not match the bytes (entries marked x-gzip hold zlib streams, entries marked
// octet-stream start with a gzip member), so the stored bytes are identified by their signature instead.
function decode(e) {
  const stored = buf.subarray(heap + e.offset, heap + e.offset + e.length);
  if (stored.length > 3 && stored[0] === 0x1f && stored[1] === 0x8b) return zlib.gunzipSync(stored);
  if (stored.length > 2 && (stored[0] & 0x0f) === 8 && ((stored[0] << 8) | stored[1]) % 31 === 0) return zlib.inflateSync(stored);
  if (stored.length > 7 && stored[0] === 0xfd && stored[1] === 0x37 && stored[2] === 0x7a && stored[3] === 0x58 && stored[4] === 0x5a && stored[5] === 0) {
    const r = spawnSync('xz', ['-dc'], { input: stored, maxBuffer: 1 << 30 });
    if (r.status !== 0) throw new Error('xz failed for ' + e.path + ': ' + r.stderr);
    return r.stdout;
  }
  if (stored.length > 3 && stored.toString('latin1', 0, 3) === 'BZh') throw new Error('bzip2 entry, not decoded: ' + e.path);
  return stored;
}

function pbzx(data) {
  const parts = [];
  let off = 0;
  while (off + 24 <= data.length && data.toString('latin1', off, off + 4) === 'pbzx') {
    const flags = data.readUInt32BE(off + 4);
    const len = Number(data.readBigUInt64BE(off + 8));
    off += 24;
    const chunk = data.subarray(off, off + len);
    off += len;
    const isXz = (flags & 0x80000000) !== 0 || (chunk.length > 6 && chunk[0] === 0xfd && chunk[1] === 0x37 && chunk[2] === 0x7a && chunk[3] === 0x58 && chunk[4] === 0x5a && chunk[5] === 0);
    if (isXz) {
      const r = spawnSync('xz', ['-dc'], { input: chunk, maxBuffer: 1 << 30 });
      if (r.status !== 0) throw new Error('xz failed on a pbzx chunk: ' + r.stderr);
      parts.push(r.stdout);
    } else {
      parts.push(chunk);
    }
  }
  return Buffer.concat(parts);
}

function cpio(data, root) {
  let off = 0, n = 0;
  while (off + 76 <= data.length) {
    const magic = data.toString('latin1', off, off + 6);
    if (magic === '070707') {                       // portable ASCII format (odc)
      const num = (o, w) => parseInt(data.toString('latin1', off + o, off + o + w), 8);
      const mode = num(18, 6), namesize = num(59, 6), filesize = num(65, 11);
      off += 76;
      const name = data.toString('utf8', off, off + namesize - 1);
      off += namesize;
      const fileData = data.subarray(off, off + filesize);
      off += filesize;
      if (name === 'TRAILER!!!') break;
      const type = (mode >> 12) & 0xf;
      const dst = path.join(root, name);
      if (type === 4) { fs.mkdirSync(dst, { recursive: true }); }
      else if (type === 0 || type === 8) { fs.mkdirSync(path.dirname(dst), { recursive: true }); fs.writeFileSync(dst, fileData); fs.chmodSync(dst, mode & 0o7777); n++; }
      else if (type === 10) { fs.mkdirSync(path.dirname(dst), { recursive: true }); try { fs.symlinkSync(fileData.toString('utf8'), dst, 'file'); } catch { /* symlinks need rights on Windows; skipped */ } }
    } else if (magic === '070701' || magic === '070702') {   // SVR4 "newc"
      const num = (o, w) => parseInt(data.toString('latin1', off + o, off + o + w), 16);
      const mode = num(14, 8), namesize = num(94, 8), filesize = num(54, 8);
      const hdrEnd = off + 110;
      const name = data.toString('utf8', hdrEnd, hdrEnd + namesize - 1);
      off = (hdrEnd + namesize + 3) & ~3;
      const fileData = data.subarray(off, off + filesize);
      off = (off + filesize + 3) & ~3;
      if (name === 'TRAILER!!!') break;
      const type = (mode >> 12) & 0xf;
      const dst = path.join(root, name);
      if (type === 4) { fs.mkdirSync(dst, { recursive: true }); }
      else if (type === 0) { fs.mkdirSync(path.dirname(dst), { recursive: true }); fs.writeFileSync(dst, fileData); fs.chmodSync(dst, mode & 0o7777); n++; }
      else if (type === 10) { fs.mkdirSync(path.dirname(dst), { recursive: true }); try { fs.symlinkSync(fileData.toString('utf8'), dst, 'file'); } catch { /* skipped */ } }
    } else {
      console.log('  cpio: unknown entry magic ' + JSON.stringify(magic) + ' at ' + off);
      break;
    }
  }
  return n;
}

console.log(`xar header ${hdrSize} bytes, toc ${tocLen} bytes, ${entries.length} stored files`);
for (const e of entries) {
  console.log(`  ${String(e.size).padStart(9)}  ${e.enc.replace('application/', '')}  ${e.path}`);
  const safe = e.path.replace(/[<>:"|?*]/g, '_');
  const dst = path.join(outDir, '_xar', safe);
  fs.mkdirSync(path.dirname(dst), { recursive: true });
  let content;
  try { content = decode(e); } catch (err) { console.log('    (not decoded: ' + err.message + ')'); continue; }
  fs.writeFileSync(dst, content);
  const base = path.basename(e.path);
  const isCpio = content.length > 6 && /^07070[17]$/.test(content.toString('latin1', 0, 6));
  if (/^Payload(~)?$/.test(base) && content.length > 24 && content.toString('latin1', 0, 4) === 'pbzx') {
    const cpioData = pbzx(content);
    const root = path.join(outDir, '_payload', path.basename(path.dirname(e.path)));
    fs.mkdirSync(root, { recursive: true });
    const n = cpio(cpioData, root);
    console.log(`    pbzx -> cpio ${cpioData.length} bytes -> ${n} files under ${path.relative(outDir, root)}/`);
  } else if (isCpio) {
    const root = path.join(outDir, '_payload', path.basename(path.dirname(e.path)) + '_' + base);
    fs.mkdirSync(root, { recursive: true });
    const n = cpio(content, root);
    console.log(`    cpio ${content.length} bytes -> ${n} files under ${path.relative(outDir, root)}/`);
  }
}
