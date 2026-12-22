// Compare a built GP108Bridge kext binary with the v2.0.0 source: every string literal and every
// class method name in the source must appear in the binary.
const fs = require('fs');
const bin = fs.readFileSync(process.argv[2]).toString('latin1');
const src = fs.readFileSync(process.argv[3], 'utf8');
const miss = [];
let nStr = 0, nSym = 0;
for (const m of src.matchAll(/"(?:[^"\\n]|\.)*"/g)) {
  const lit = m[1] ?? m[0].slice(1, -1);
  if (lit.length < 5) continue;
  nStr++;
  if (!bin.includes(lit)) miss.push('string: ' + JSON.stringify(lit.slice(0, 90)));
}
// method definitions of the driver classes: ReturnType Class::method(
const names = new Set();
for (const m of src.matchAll(/\b([A-Za-z_][A-Za-z0-9_]*)::(~?[A-Za-z_][A-Za-z0-9_]*)\s*\(/g)) names.add(m[1] + '::' + m[2]);
for (const n of names) {
  const cls = n.split('::')[0], meth = n.split('::')[1];
  if (!/^(com_maple_driver_GP108Bridge|OSObject|IOService|IOUserClient)$/.test(cls) && !cls.startsWith('com_maple')) continue;
  if (cls === 'com_maple_driver_GP108Bridge' || cls.startsWith('com_maple_driver')) {
    nSym++;
    if (!bin.includes(meth)) miss.push('method: ' + n);
  }
}
console.log(`source literals checked: ${nStr}; driver methods checked: ${nSym}`);
console.log(miss.length ? 'MISSING from the binary:\n  ' + miss.join('\n  ') : 'every source string and method name is present in the binary');
// selectors mentioned by the user client dispatch in the source
const sel = [...src.matchAll(/kGP108Method(\w+)/g)].map(m => m[1]);
console.log('kGP108Method selectors referenced by the source:', [...new Set(sel)].join(', '));
