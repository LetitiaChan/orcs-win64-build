#!/usr/bin/env node
// Resolve `.json` files left in conflict by `git apply --3way` with a three-way
// object merge. Scalar conflicts keep the patch's side (the local customization).
// Run from the repository root; prints a summary and never throws on mergeable
// input so the caller can report only the files that truly need a human.
import { execFileSync } from 'node:child_process'
import { writeFileSync } from 'node:fs'
import { extname } from 'node:path'

function git(args) {
  return execFileSync('git', args, {
    encoding: 'utf8',
    maxBuffer: 64 * 1024 * 1024
  })
}

function gitShow(stage, filePath) {
  try {
    return git(['show', `:${stage}:${filePath}`])
  } catch {
    return null
  }
}

function isPlainObject(value) {
  return value !== null && typeof value === 'object' && !Array.isArray(value)
}

function deepEqual(left, right) {
  return JSON.stringify(left) === JSON.stringify(right)
}

// ours = current tag, base = the patch pre-image, theirs = the patch result.
function mergeValue(base, ours, theirs) {
  if (deepEqual(ours, theirs)) {
    return ours
  }
  if (deepEqual(ours, base)) {
    return theirs
  }
  if (deepEqual(theirs, base)) {
    return ours
  }
  if (isPlainObject(ours) && isPlainObject(theirs)) {
    const merged = {}
    for (const key of Object.keys(ours)) {
      merged[key] =
        key in theirs ? mergeValue(base?.[key], ours[key], theirs[key]) : ours[key]
    }
    for (const key of Object.keys(theirs)) {
      if (!(key in ours)) {
        merged[key] = theirs[key]
      }
    }
    return merged
  }
  // Both sides changed this scalar: the customization (theirs) wins.
  return theirs
}

const conflicted = git(['diff', '--name-only', '--diff-filter=U'])
  .split('\n')
  .map((line) => line.trim())
  .filter(Boolean)
  .filter((filePath) => extname(filePath).toLowerCase() === '.json')

let resolved = 0
for (const filePath of conflicted) {
  const baseText = gitShow(1, filePath)
  const oursText = gitShow(2, filePath)
  const theirsText = gitShow(3, filePath)
  // Add/delete conflicts need a human; leave any side that is missing.
  if (oursText === null || theirsText === null) {
    console.log(`[merge-json-3way] skipped ${filePath} (added or deleted on one side)`)
    continue
  }
  let base
  let ours
  let theirs
  try {
    base = baseText === null ? undefined : JSON.parse(baseText)
    ours = JSON.parse(oursText)
    theirs = JSON.parse(theirsText)
  } catch {
    console.log(`[merge-json-3way] skipped ${filePath} (not valid JSON)`)
    continue
  }
  const merged = mergeValue(base, ours, theirs)
  writeFileSync(filePath, `${JSON.stringify(merged, null, 2)}\n`)
  git(['add', '--', filePath])
  resolved += 1
  console.log(`[merge-json-3way] resolved ${filePath}`)
}
console.log(`[merge-json-3way] ${resolved}/${conflicted.length} JSON conflict(s) resolved`)
