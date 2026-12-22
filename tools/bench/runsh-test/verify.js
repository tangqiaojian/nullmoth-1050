// Checks the result of run.sh's prepare_config against what it promises. Usage: node verify.js <scenario>
// KT is the bench directory as the shell tools see it (/tmp/kittest), KTW the same directory in Windows form for node.
const { execFileSync } = require('child_process');
const fs = require('fs');
const scen = process.argv[2];
const KT = process.env.KT || '/tmp/kittest';
const W = process.env.KTW || require('path').join(require('os').tmpdir(), 'kittest').replace(/\\/g, '/');
const res = W + '/out-' + scen + '/config.plist';
const SRC = { deploy: 'base', base: 'base', refuse: 'base', rerun: 'base', clean: 'clean', rerun2: 'base', empty: 'empty', onlyflag: 'onlyflag' }[scen];
const PB = process.env.GP1050_PLISTBUDDY || KT + '/bin/PlistBuddy', PL = KT + '/bin/plutil';
const run = (tool, args) => execFileSync('bash', [tool].concat(args)).toString();
const ex = (file, path) => JSON.parse(run(PL, ['-extract', path, 'json', '-o', '-', file]));
const print = (file, path) => run(PB, ['-c', 'Print :' + path, file]);
const ORIG = KT + '/cfg/' + SRC + '.plist';
const base = ex(ORIG, 'Kernel.Add');
const fails = [];
const eq = (a, b) => JSON.stringify(a) === JSON.stringify(b);
const kadd = ex(res, 'Kernel.Add');
if (!Array.isArray(kadd) || kadd.length !== base.length + 1) fails.push('Kernel.Add length ' + (kadd && kadd.length) + ', expected ' + (base.length + 1));
kadd.slice(0, base.length).forEach((e, i) => { if (!eq(e, base[i])) fails.push('Kernel.Add[' + i + '] changed: ' + JSON.stringify(e)); });
const want = { Arch: 'x86_64', BundlePath: 'GP108Bridge.kext', Comment: 'NVIDIA GTX 1050 bridge (gp1050-kit)', Enabled: true, ExecutablePath: 'Contents/MacOS/GP108Bridge', MaxKernel: '', MinKernel: '', PlistPath: 'Contents/Info.plist' };
const last = (kadd || [])[kadd.length - 1] || {};
if (!eq(last, want)) fails.push('new entry is ' + JSON.stringify(last));
if (Object.keys(last).length !== 8) fails.push('new entry has ' + Object.keys(last).length + ' keys');
const acpi = ex(res, 'ACPI.Add');
const acpiSrc = SRC === 'clean' ? 2 : 3;
if (acpi.length !== acpiSrc) fails.push('ACPI.Add length ' + acpi.length);
acpi.forEach((e, i) => { const should = !(SRC !== 'clean' && i === 1); if (e.Enabled !== should) fails.push('ACPI.Add[' + i + '] Enabled = ' + JSON.stringify(e.Enabled) + ' (' + e.Path + ')'); });
const nv = print(res, 'NVRAM:Add').split('\n').filter(l => !/boot-args/.test(l)).join('\n');
const nvOrig = print(ORIG, 'NVRAM:Add').split('\n').filter(l => !/boot-args/.test(l)).join('\n');
if (nv !== nvOrig) fails.push('NVRAM:Add changed beyond boot-args:\n' + nv + '\nvs\n' + nvOrig);
const ba = print(res, 'NVRAM:Add:7C436110-AB2A-4BBB-A880-FE41995C9F82:boot-args').trim();
if (ba !== (scen === 'onlyflag' ? '' : '-v keepsyms=1 debug=0x100')) fails.push('boot-args = ' + JSON.stringify(ba));
for (const sec of ['Misc', 'PlatformInfo', 'Booter', 'Kernel.Quirks', 'ACPI.Quirks']) {
  if (!eq(ex(res, sec), ex(ORIG, sec))) fails.push(sec + ' changed');
}
if (print(res, 'DeviceProperties') !== print(ORIG, 'DeviceProperties')) fails.push('DeviceProperties changed');
const text = fs.readFileSync(W + '/out-' + scen + '/config.plist', 'utf8');
if (/wegnoegpu/.test(text)) fails.push('-wegnoegpu still in the file');
const tags = /<(string|integer|real|data|true|false)\b/g;
const cnt = s => (s.match(tags) || []).length, cntS = s => (s.match(/<string>/g) || []).length, cntB = s => (s.match(/<(true|false)\//g) || []).length;
const orig = fs.readFileSync(W + '/cfg/' + SRC + '.plist', 'utf8');
if (cnt(text) !== cnt(orig) + 8 || cntS(text) !== cntS(orig) + 7 || cntB(text) !== cntB(orig) + 1) fails.push('typed values moved: all ' + cnt(orig) + '->' + cnt(text) + ', strings ' + cntS(orig) + '->' + cntS(text) + ', bools ' + cntB(orig) + '->' + cntB(text));
console.log(scen + ': ' + (fails.length ? 'FAIL\n  ' + fails.join('\n  ') : 'PASS (' + kadd.length + ' kext entries, ACPI ' + acpi.map(e => e.Path + '=' + e.Enabled).join(', ') + ', boot-args ' + JSON.stringify(ba) + ')'));
process.exit(fails.length ? 1 : 0);
