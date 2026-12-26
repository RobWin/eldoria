import assert from 'node:assert/strict';
import fs from 'node:fs';
import os from 'node:os';
import path from 'node:path';
import test from 'node:test';
import {CATS, categoryOf, claudeBlendDirs} from '../tools/asset-overview.mjs';

const e = (id, catalogCategory = null, extra = {}) => ({id, catalogCategory, ...extra});

test('Waffen is a category and weapon/ammunition sidecars land in it', () => {
  assert.ok(CATS.includes('Waffen'));
  assert.equal(categoryOf(e('eldoria-weapon-bolt-crossbow-v1', 'weapon')), 'Waffen');
  assert.equal(categoryOf(e('eldoria-ammunition-arrow-v1', 'ammunition')), 'Waffen');
  assert.equal(categoryOf(e('planned-weapon-b01', 'weapon')), 'Waffen');
});

test('quivers go to Waffen, other accessories stay Requisiten', () => {
  assert.equal(categoryOf(e('eldoria-accessory-quiver-orc-full-v1', 'accessory')), 'Waffen');
  assert.equal(categoryOf(e('eldoria-accessory-belt-pouch-v1', 'accessory')), 'Requisiten');
});

test('BowOrcHorn and CrossbowDwarfHeavy are mapped explicitly, shields are not caught', () => {
  assert.equal(categoryOf(e('BowOrcHorn')), 'Waffen');
  assert.equal(categoryOf(e('CrossbowDwarfHeavy')), 'Waffen');
  assert.notEqual(categoryOf(e('env-markkit-warden-shield-a')), 'Waffen');
  assert.notEqual(categoryOf(e('env-markkit-warden-shield-a', 'prop')), 'Waffen');
});

test('non-model entries stay Effekte/Texturen even with a weapon name', () => {
  assert.equal(categoryOf(e('BowOrcHorn', null, {nonModel: true})), 'Effekte/Texturen');
});

test('claudeBlendDirs lists assets/source of each worktree, empty for a missing base', () => {
  assert.deepEqual(claudeBlendDirs(path.join(os.tmpdir(), 'does-not-exist-eldoria')), []);
  const base = fs.mkdtempSync(path.join(os.tmpdir(), 'eld-wt-'));
  try {
    fs.mkdirSync(path.join(base, 'b'));
    fs.mkdirSync(path.join(base, 'a'));
    const r = claudeBlendDirs(base);
    assert.deepEqual(r.map(x => x.wt), ['eldoria/.claude/worktrees/a', 'eldoria/.claude/worktrees/b']);
    assert.equal(r[0].dir, path.join(base, 'a', 'assets', 'source'));
  } finally { fs.rmSync(base, {recursive: true, force: true}); }
});
