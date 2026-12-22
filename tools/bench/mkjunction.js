// Recreate the symlink layout of a macOS SDK on Windows with directory junctions.
// Usage: node mkjunction.js <sdk-root>
// The tarball extraction on Windows drops every symlink; the ones that matter are the
// framework `Headers` / `PrivateHeaders` / `Modules` / `Resources` / `Versions/Current` links.
'use strict';
const fs = require('fs');
const path = require('path');

const root = path.resolve(process.argv[2]);
let made = 0, skipped = 0;

function junction(link, target) {
  const abs = path.resolve(link);
  const tgt = path.resolve(target);
  if (!fs.existsSync(tgt)) return;
  try {
    const st = fs.lstatSync(abs);
    if (st.isSymbolicLink() || st.isDirectory() && fs.readdirSync(abs).length > 0) { skipped++; return; }
    if (st.isDirectory()) fs.rmdirSync(abs);
    else fs.unlinkSync(abs);
  } catch { /* does not exist */ }
  fs.symlinkSync(tgt, abs, 'junction');
  made++;
}

const fwRoots = ['System/Library/Frameworks', 'System/Library/PrivateFrameworks'];
for (const rel of fwRoots) {
  const dir = path.join(root, rel);
  if (!fs.existsSync(dir)) continue;
  for (const fw of fs.readdirSync(dir)) {
    if (!fw.endsWith('.framework')) continue;
    const fwDir = path.join(dir, fw);
    const vDir = path.join(fwDir, 'Versions');
    if (!fs.existsSync(vDir)) continue;
    const versions = fs.readdirSync(vDir).filter(v => v !== 'Current');
    // "A" is the normal current version; some base frameworks use "C".
    const cur = versions.includes('A') ? 'A' : versions.includes('C') ? 'C' : versions.sort().pop();
    if (!cur) continue;
    const curDir = path.join(vDir, cur);
    for (const name of ['Headers', 'PrivateHeaders', 'Modules', 'Resources']) {
      if (fs.existsSync(path.join(curDir, name))) {
        junction(path.join(fwDir, name), path.join(curDir, name));
      }
    }
    junction(path.join(vDir, 'Current'), curDir);
  }
}
console.log(`junctions made: ${made}, left alone: ${skipped}`);

// Framework stub libraries: `X.framework/X.tbd` at the top level is a symlink to Versions/A in a real SDK.
// A file copy stands in for it here.
let copied = 0;
for (const rel of fwRoots) {
  const dir = path.join(root, rel);
  if (!fs.existsSync(dir)) continue;
  for (const fw of fs.readdirSync(dir)) {
    if (!fw.endsWith('.framework')) continue;
    const fwDir = path.join(dir, fw);
    const name = fw.slice(0, -'.framework'.length);
    const curDir = path.join(fwDir, 'Versions', 'A');
    const src = path.join(curDir, name + '.tbd');
    const dst = path.join(fwDir, name + '.tbd');
    if (fs.existsSync(src) && !fs.existsSync(dst)) { fs.copyFileSync(src, dst); copied++; }
  }
}
console.log(`stub libraries copied: ${copied}`);
