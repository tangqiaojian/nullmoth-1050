// Coarse syntax sanity check for a C file when no compiler is at hand: comments, string and char literals are skipped,
// then (), [] and {} must nest and come out balanced. It does NOT replace a compiler.
// usage: node cbalance.js <file> [<file> ...]
'use strict';
const fs = require('fs');
for (const file of process.argv.slice(2)) {
    const s = fs.readFileSync(file, 'utf8');
    let depth = 0, line = 1, inLine = false, inBlock = false, quote = null;
    const stack = [];
    let bad = null;
    for (let i = 0; i < s.length && !bad; i++) {
        const c = s[i], n = s[i + 1];
        if (c === '\n') { line++; inLine = false; continue; }
        if (inLine || inBlock) { if (inBlock && c === '*' && n === '/') { inBlock = false; i++; } continue; }
        if (quote) {
            if (c === '\\') i++;
            else if (c === quote) quote = null;
            continue;
        }
        if (c === '/' && n === '/') { inLine = true; i++; continue; }
        if (c === '/' && n === '*') { inBlock = true; i++; continue; }
        if (c === '"' || c === "'") { quote = c; continue; }
        if (c === '(' || c === '[' || c === '{') { stack.push({ c, line }); continue; }
        if (c === ')' || c === ']' || c === '}') {
            const want = c === ')' ? '(' : c === ']' ? '[' : '{';
            const top = stack.pop();
            if (!top || top.c !== want) bad = 'line ' + line + ': "' + c + '" closes "' + (top ? top.c : 'nothing') + '" opened on line ' + (top ? top.line : '-');
        }
    }
    if (!bad && (quote || inBlock)) bad = 'unterminated literal or comment';
    if (!bad && stack.length) bad = 'unclosed "' + stack[stack.length - 1].c + '" opened on line ' + stack[stack.length - 1].line;
    console.log((bad ? 'FAIL ' : 'ok   ') + file.split(/[\\/]/).pop() + (bad ? ': ' + bad : ' (' + line + ' lines)'));
}
