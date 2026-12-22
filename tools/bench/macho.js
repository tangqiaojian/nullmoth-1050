// Prints the header and load commands of a Mach-O 64 file, to check what a cross-linked binary asks dyld for.
// Usage: node macho.js <mach-o-file> [...]
'use strict';
const fs = require('fs');

const CMD = { 0x1: 'LC_UNIXMAIN (thread)', 0x2: 'LC_SYMTAB', 0xb: 'LC_DYSYMTAB', 0xc: 'LC_LOAD_DYLIB', 0xd: 'LC_ID_DYLIB',
  0xe: 'LC_LOAD_DYLINKER', 0x18: 'LC_LOAD_WEAK_DYLIB', 0x19: 'LC_SEGMENT_64', 0x1b: 'LC_UUID', 0x1d: 'LC_CODE_SIGNATURE',
  0x1e: 'LC_SEGMENT_SPLIT_INFO', 0x22: 'LC_DYLD_INFO_ONLY', 0x25: 'LC_VERSION_MIN_MACOSX', 0x26: 'LC_FUNCTION_STARTS',
  0x29: 'LC_DATA_IN_CODE', 0x2a: 'LC_SOURCE_VERSION', 0x2b: 'LC_DYLIB_CODE_SIGN_DRS', 0x2c: 'LC_ENCRYPTION_INFO_64',
  0x2d: 'LC_LINKER_OPTION', 0x2e: 'LC_LINKER_OPTIMIZATION_HINT', 0x32: 'LC_BUILD_VERSION', 0x34: 'LC_DYLD_EXPORTS_TRIE',
  0x35: 'LC_DYLD_CHAINED_FIXUPS', 0x1c: 'LC_RPATH', 0x8000001c: 'LC_RPATH', 0x80000022: 'LC_DYLD_INFO_ONLY',
  0x80000028: 'LC_MAIN', 0x80000034: 'LC_DYLD_EXPORTS_TRIE', 0x80000035: 'LC_DYLD_CHAINED_FIXUPS' };
const FT = { 1: 'MH_OBJECT', 2: 'MH_EXECUTE', 6: 'MH_DYLIB', 7: 'MH_DYLINKER', 8: 'MH_BUNDLE', 9: 'MH_DYLIB_STUB', 0xa: 'MH_DSYM', 0xb: 'MH_KEXT_BUNDLE', 0xc: 'MH_FILESET' };
const H = { 1: 'NOUNDEFS', 2: 'INCRLINK', 4: 'DYLDLINK', 8: 'BINDATLOAD', 0x10: 'CANINIT', 0x20: 'PIE', 0x40: 'TWOLEVEL', 0x80: 'NO_HEAP_EXECUTION', 0x100: 'SG_NO... ', 0x200000: 'HAS_TLV_DESCRIPTORS', 0x800000: 'WEAK_DEFINES', 0x1000000: 'BINDS_TO_WEAK', 0x2000000: 'ALLOW_STACK_EXECUTION', 0x800000: 'WEAK_DEFINES', 0x200000: 'APP_EXTENSION_SAFE', 0x100000: 'NO_REEXPORTED_DYLIBS' };

for (const f of process.argv.slice(2)) {
  const b = fs.readFileSync(f);
  const magic = b.readUInt32LE(0), cputype = b.readUInt32LE(4), filetype = b.readUInt32LE(12), ncmds = b.readUInt32LE(16);
  const flags = b.readUInt32LE(28);
  const fh = Object.entries(H).filter(([k]) => (flags & +k) === +k && +k).map(([, v]) => v.trim());
  console.log(`== ${f}\n   magic 0x${magic.toString(16)} cputype ${cputype} (0x01000007 = x86_64) filetype ${filetype} = ${FT[filetype] || '?'} ncmds ${ncmds} flags 0x${flags.toString(16)} [${fh.join(', ')}] size ${b.length}`);
  let off = 32;
  for (let i = 0; i < ncmds && off + 8 <= b.length; i++) {
    const cmd = b.readUInt32LE(off), size = b.readUInt32LE(off + 4);
    const name = CMD[cmd] || 'cmd 0x' + cmd.toString(16);
    let info = '';
    if (cmd === 0x19) {
      const seg = b.toString('latin1', off + 8, off + 24).replace(/\0.*$/, '');
      const vmaddr = b.readBigUInt64LE(off + 24), vmsize = b.readBigUInt64LE(off + 32), fileoff = b.readBigUInt64LE(off + 40), filesize = b.readBigUInt64LE(off + 48), nsects = b.readUInt32LE(off + 64);
      const sects = [];
      for (let s = 0; s < nsects; s++) {
        const so = off + 72 + s * 80;
        sects.push(b.toString('latin1', so + 16, so + 32).replace(/\0.*$/, '') + '(' + b.readBigUInt64LE(so + 40) + ')');
      }
      info = `${seg} addr 0x${vmaddr.toString(16)} size 0x${vmsize.toString(16)} fileoff ${fileoff} filesize ${filesize} [${sects.join(' ')}]`;
    } else if (cmd === 0xc || cmd === 0xd || cmd === 0x18) {
      const n = b.readUInt32LE(off + 12);
      info = `${b.toString('latin1', off + n, off + size).replace(/\0.*$/, '')} compat ${b.readUInt32LE(off + 16) >> 16}.${(b.readUInt32LE(off + 16) >> 8) & 0xff} current ${b.readUInt32LE(off + 20) >> 16}.${(b.readUInt32LE(off + 20) >> 8) & 0xff}`;
    } else if (cmd === 0x32) {
      info = `platform ${b.readUInt32LE(off + 8)} (1 = macOS) minos ${b.readUInt32LE(off + 12) >> 16}.${(b.readUInt32LE(off + 12) >> 8) & 0xff} sdk ${b.readUInt32LE(off + 16) >> 16}.${(b.readUInt32LE(off + 16) >> 8) & 0xff} ntools ${b.readUInt32LE(off + 20)}`;
    } else if (cmd === 0x25) {
      info = `version ${b.readUInt32LE(off + 8) >> 16}.${(b.readUInt32LE(off + 8) >> 8) & 0xff} sdk ${b.readUInt32LE(off + 12) >> 16}.${(b.readUInt32LE(off + 12) >> 8) & 0xff}`;
    } else if (cmd === 0x80000028) {
      info = `entryoff ${b.readBigUInt64LE(off + 8)} stacksize ${b.readBigUInt64LE(off + 16)}`;
    } else if (cmd === 0xe) {
      const n = b.readUInt32LE(off + 12);
      info = b.toString('latin1', off + n, off + size).replace(/\0.*$/, '');
    } else if ((cmd & ~0x80000000) === 0x1c) {
      const n = b.readUInt32LE(off + 8);
      info = b.toString('latin1', off + n, off + size).replace(/\0.*$/, '');
    } else if (cmd === 0x1b) {
      info = b.subarray(off + 8, off + 24).toString('hex');
    } else if (cmd === 0x2) {
      info = `symoff ${b.readUInt32LE(off + 8)} nsyms ${b.readUInt32LE(off + 16)} stroff ${b.readUInt32LE(off + 24)} strsize ${b.readUInt32LE(off + 28)}`;
    }
    console.log(`   ${name.padEnd(28)} size ${String(size).padStart(6)}  ${info}`);
    off += size;
  }
}
