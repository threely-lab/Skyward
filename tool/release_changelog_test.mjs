import assert from 'node:assert/strict';
import { execFileSync } from 'node:child_process';
import { mkdtempSync, mkdirSync, readFileSync, rmSync, writeFileSync } from 'node:fs';
import { tmpdir } from 'node:os';
import { join } from 'node:path';
import { fileURLToPath } from 'node:url';
import test from 'node:test';

const script = fileURLToPath(new URL('./release_changelog.mjs', import.meta.url));

function fixture(t) {
  const cwd = mkdtempSync(join(tmpdir(), 'release-changelog-'));
  t.after(() => rmSync(cwd, { recursive: true, force: true }));
  const git = (...args) => execFileSync('git', args, { cwd, encoding: 'utf8' }).trim();
  git('init', '--quiet');
  git('config', 'user.name', 'Release test');
  git('config', 'user.email', 'release-test@example.invalid');
  git('commit', '--quiet', '--allow-empty', '-m', 'chore: baseline');
  const from = git('rev-parse', 'HEAD');
  const env = { ...process.env };
  delete env.GITHUB_REPOSITORY;
  const run = (format, extraEnv = {}) => execFileSync(
    process.execPath,
    [script, from, 'HEAD', '1.2.1.11', 'stable', format],
    { cwd, env: { ...env, ...extraEnv }, encoding: 'utf8' },
  );
  return { cwd, git, run };
}

test('each release entry uses its own translation or English fallback', (t) => {
  const { git, run } = fixture(t);
  git('commit', '--quiet', '--allow-empty', '-m', 'feat: translated', '-m',
    'Changelog: Translated entry\nChangelog-Zh: 内核｜升级内核');
  git('commit', '--quiet', '--allow-empty', '-m', 'fix: English fallback', '-m',
    'Implementation details stay out of the announcement.');
  git('commit', '--quiet', '--allow-empty', '-m', 'ci: internal automation');
  git('commit', '--quiet', '--allow-empty', '-m', 'fix: omitted', '-m', 'Changelog: skip');
  git('commit', '--quiet', '--allow-empty', '-m', 'fixup! feat(fnos): TUN routing', '-m',
    'Changelog: Preserve upgrade data\nChangelog-Zh: fnOS｜保留升级数据');

  assert.equal(run('bullets'), '- fnOS｜保留升级数据\n- fix: English fallback\n- 内核｜升级内核\n');
  const block = run('json');
  const payload = JSON.parse(block.slice(block.indexOf('\n'), block.lastIndexOf('\n')));
  const entries = payload.versions[0].groups.flatMap((group) => group.entries);
  assert.deepEqual(entries.map((entry) => entry.text), ['Translated entry', 'Preserve upgrade data', 'English fallback']);
  assert.equal(entries[0].textZh, '内核｜升级内核');
});

test('the compare API uses the checked out branch instead of the caller workflow SHA', (t) => {
  const { cwd, git, run } = fixture(t);
  git('commit', '--quiet', '--allow-empty', '-m', 'fix: selected branch');
  const head = git('rev-parse', 'HEAD');
  const bin = join(cwd, 'bin');
  mkdirSync(bin);
  writeFileSync(join(bin, 'gh'), `#!/usr/bin/env node
const fs = require('node:fs');
if (process.argv[2] === '--version') process.exit(0);
fs.writeFileSync(process.env.ARGS_FILE, JSON.stringify(process.argv.slice(2)));
console.log(JSON.stringify({sha: ${JSON.stringify(head)}, parents: [{}], message: 'fix: selected branch'}));
`, { mode: 0o755 });
  const argsFile = join(cwd, 'args.json');
  assert.equal(run('bullets', {
    PATH: `${bin}:${process.env.PATH}`,
    GITHUB_REPOSITORY: 'example/skyward',
    GITHUB_SHA: 'caller-workflow-sha',
    ARGS_FILE: argsFile,
  }), '- fix: selected branch\n');
  const args = JSON.parse(readFileSync(argsFile, 'utf8'));
  assert.ok(args[1].endsWith(`...${head}`));
  assert.ok(!args[1].includes('caller-workflow-sha'));
});
