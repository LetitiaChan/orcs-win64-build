import { readFileSync, writeFileSync } from 'node:fs'

const file = process.argv[2]
if (!file) {
  console.error('usage: node set-package-bin.mjs <package.json>')
  process.exit(2)
}

const pkg = JSON.parse(readFileSync(file, 'utf8'))
pkg.bin = { codebuddy: './out/cli/index.js', ...pkg.bin }
writeFileSync(file, `${JSON.stringify(pkg, null, 2)}\n`)
console.log(`[set-package-bin] codebuddy bin added to ${file} (version ${pkg.version})`)
