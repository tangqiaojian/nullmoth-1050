// Writes two OpenCore-style config.plist files for the run.sh test: base.plist has an SSDT that powers the dGPU down and
// -wegnoegpu in boot-args; clean.plist has neither.
const fs = require('fs');
const kext = (bp, min) => ({ Arch: 'x86_64', BundlePath: bp, Comment: bp.replace('.kext', ''), Enabled: true, ExecutablePath: 'Contents/MacOS/' + bp.replace('.kext', ''), MaxKernel: '', MinKernel: min, PlistPath: 'Contents/Info.plist' });
const ssdt = (p, en = true) => ({ Comment: '', Enabled: en, Path: p });
function xml(v, ind) {
  const pad = '\t'.repeat(ind), pad1 = '\t'.repeat(ind + 1);
  if (Array.isArray(v)) return pad + '<array>\n' + v.map(x => xml(x, ind + 1)).join('') + pad + '</array>\n';
  if (v !== null && typeof v === 'object') {
    const ks = Object.keys(v);
    if (!ks.length) return pad + '<dict/>\n';
    return pad + '<dict>\n' + ks.map(k => pad1 + '<key>' + k + '</key>\n' + xml(v[k], ind + 1)).join('') + pad + '</dict>\n';
  }
  if (typeof v === 'boolean') return pad + (v ? '<true/>' : '<false/>') + '\n';
  if (typeof v === 'number') return pad + '<integer>' + v + '</integer>\n';
  if (typeof v === 'string' && v.startsWith('<data>')) return pad + '<data>\n' + pad1 + v.slice(6, -7) + '\n' + pad + '</data>\n';
  return pad + '<string>' + v.replace(/&/g, '&amp;').replace(/</g, '&lt;').replace(/>/g, '&gt;') + '</string>\n';
}
function make(dgpu, noKexts, onlyFlag) {
  const cfg = {
    ACPI: {
      Add: [ssdt('SSDT-PLUG.aml')].concat(dgpu ? [ssdt('SSDT-dGPU-Off.aml')] : []).concat([ssdt('SSDT-USBX.aml')]),
      Delete: [], Patch: [], Quirks: { FadtEnableReset: false },
    },
    Booter: { MmioWhitelist: [], Patch: [], Quirks: { DevirtualiseMmio: true, EnableWriteUnprotectRuntimeServices: true } },
    DeviceProperties: { Add: { 'PciRoot(0x0)/Pci(0x2,0x0)': { 'AAPL,ig-platform-id': '<data>AAAWWQ==</data>' } } },
    Kernel: {
      Add: noKexts ? [] : [kext('Lilu.kext', ''), kext('VirtualSMC.kext', ''), kext('WhateverGreen.kext', ''), kext('AppleALC.kext', '19.0.0')],
      Block: [], Force: [], Patch: [], Quirks: { AppleCpuPmCfgLock: true, DisableIoMapper: true },
    },
    Misc: { Security: { AllowNvramReset: true, SecureBootModel: 'Default', ScanPolicy: 0 } },
    NVRAM: {
      Add: {
        '4D1FDA02-38C7-4A6A-9CC6-4BCCA8B30102': { 'boot-path': 'PciRoot(0x0)/Pci(0x1D,0x0)/...' },
        '7C436110-AB2A-4BBB-A880-FE41995C9F82': {
          'boot-args': onlyFlag ? '-wegnoegpu' : (dgpu ? '-v keepsyms=1 -wegnoegpu debug=0x100' : '-v keepsyms=1 debug=0x100'),
          'csr-active-config': '<data>AwgAAA==</data>',
          'prev-lang:kbd': '<data>emUtQ04gNTAwOyU7OzA=</data>',
        },
      },
      Delete: {}, LegacyEnable: false, WriteFlash: true,
    },
    PlatformInfo: { Generic: { SystemSerialNumber: 'C02X0000ABCDEFG' } },
  };
  return '<?xml version="1.0" encoding="UTF-8"?>\n<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">\n<plist version="1.0">\n' + xml(cfg, 0) + '</plist>\n';
}
fs.writeFileSync(__dirname + '/base.plist', make(true));
fs.writeFileSync(__dirname + '/clean.plist', make(false));
fs.writeFileSync(__dirname + '/empty.plist', make(true, true));
fs.writeFileSync(__dirname + '/onlyflag.plist', make(true, false, true));
console.log('written');
