// Restore the symlinks of a macOS SDK that tar dropped on Windows: directories become junctions,
// files become copies. Usage: node mksymlinks.js <sdk-root> <list-from-tar-tvf>
// <list-from-tar-tvf> holds the `tar -tvf` lines that start with "l".
'use strict';
const fs = require('fs');
const path = require('path');

const root = path.resolve(process.argv[2]);
const lines = fs.readFileSync(process.argv[3], 'utf8').split(/\r?\n/).filter(l => l.startsWith('l'));
let dirs = 0, files = 0, exists = 0, missing = 0;
const missingTargets = [];

for (const line of lines) {
  const m = line.match(/^(.*?)(\S+) -> (.+)$/);
  if (!m) continue;
  const link = m[2];
  let target = m[3];
  if (/\/share\/man\//.test(link) || link.startsWith('MacOSX15.5.sdk/System/iOSSupport')) continue;
  const prefix = 'MacOSX15.5.sdk/';
  const rel = link.startsWith(prefix) ? link.slice(prefix.length) : link;
  const absLink = path.join(root, rel);
  try { fs.lstatSync(absLink); exists++; continue; } catch { /* not there yet */ }
  let absTarget;
  if (target.startsWith('/')) {
    // absolute targets in an SDK are rooted at the SDK
    absTarget = path.join(root, target);
  } else {
    absTarget = path.resolve(path.dirname(absLink), target);
  }
  // the target may itself be a symlink that is restored as a copy/junction; resolve one level
  if (!fs.existsSync(absTarget)) { missing++; missingTargets.push(`${rel} -> ${target}`); continue; }
  fs.mkdirSync(path.dirname(absLink), { recursive: true });
  if (fs.statSync(absTarget).isDirectory()) { fs.symlinkSync(absTarget, absLink, 'junction'); dirs++; }
  else { fs.copyFileSync(absTarget, absLink); files++; }
}
console.log(`symlink entries: ${lines.length}, already present: ${exists}, junctions: ${dirs}, file copies: ${files}, target missing: ${missing}`);
for (const t of missingTargets.slice(0, 15)) console.log('  missing target:', t);
