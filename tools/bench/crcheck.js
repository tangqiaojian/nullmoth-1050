const fs = require('fs');
for (const f of process.argv.slice(2)) {
  const b = fs.readFileSync(f);
  let cr = 0, lf = 0;
  for (const x of b) { if (x === 13) cr++; else if (x === 10) lf++; }
  console.log(`${f}: CR=${cr} LF=${lf} bytes=${b.length}`);
}
