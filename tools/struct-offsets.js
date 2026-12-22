// Prints the field offsets of a C struct taken from an NVIDIA SDK header.
// usage: node structoffsets.js <header file> <STRUCT TAG>
// Understands the scalar types these headers use for parameter blocks; anything else stops the layout.
'use strict';
const fs = require('fs');
const [, , file, tag] = process.argv;
const text = fs.readFileSync(file, 'utf8').replace(/\r/g, '');
const end = text.indexOf('} ' + tag + ';');
if (end < 0) { console.error(tag + ': not found in ' + file); process.exit(2); }
const start = text.lastIndexOf('typedef struct', end);
let body = text.slice(start, end);
body = body.replace(/\/\*[\s\S]*?\*\//g, ' ').replace(/\/\/.*$/gm, ' ');
const lines = body.split('\n').map(l => l.trim()).filter(l => l && l !== 'typedef struct' && !/^(struct|typedef)\b.*\{?\s*$/.test(l));
const sizes = { NvU32: 4, NvV32: 4, NvS32: 4, NvBool: 4, NvHandle: 4, NvU16: 2, NvU8: 1, NvU64: 8, NvP64: 8, NV_STATUS: 4 };
let off = 0, maxAlign = 1;
console.log('  ' + tag + '  (' + file.split(/[\\/]/).pop() + ')');
for (const line of lines) {
    const m = line.match(/^(?:NV_DECLARE_ALIGNED\()?([A-Za-z_0-9]+)\s+([A-Za-z_0-9]+)(\[[^\]]*\])?(?:\s*,\s*(\d+)\)|\s+NV_ALIGN_BYTES\((\d+)\))?;?\s*$/);
    if (m && m[4]) m[5] = m[4];
    if (!m) { console.log('    ? ' + line); continue; }
    const [, type, name, arr, alignArg] = m;
    const align = Number(alignArg) || (sizes[type] === 8 ? 8 : (arr ? 4 : 1));
    if (!sizes[type] && !/^(NvV|NvU|NvS|RS_|PEW_)/.test(type)) { console.log('    ? ' + line); continue; }
    let size = sizes[type] || 4;
    if (arr) size *= Number(arr.replace(/[\[\]]/g, '')) || 1;
    if (type === 'NvU64' || type === 'NvP64' || alignArg) { off = Math.ceil(off / 8) * 8; }
    maxAlign = Math.max(maxAlign, align);
    console.log('    +' + String(off).padStart(3) + '  ' + type + ' ' + name + (arr || ''));
    off += size;
}
off = Math.ceil(off / maxAlign) * maxAlign;
console.log('    sizeof = ' + off);
