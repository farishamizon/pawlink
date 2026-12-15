"use strict";

const fs = require("node:fs/promises");
const { sanitizePhoto, maxPhoto } = require("../found-pet-image");

async function main() {
  const [source, target] = process.argv.slice(2);
  const stat = await fs.stat(source);
  if (stat.size < 1 || stat.size > maxPhoto) {
    process.exitCode = 2;
    return;
  }
  const { data, info } = await sanitizePhoto(await fs.readFile(source));
  await fs.writeFile(target, data, { flag: "wx" });
  process.stdout.write(JSON.stringify({ width: info.width, height: info.height }));
}

main().catch(() => { process.exitCode = 2; });
