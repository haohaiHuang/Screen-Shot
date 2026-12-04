const test = require('node:test');
const assert = require('node:assert/strict');
const fs = require('node:fs');
const os = require('node:os');
const path = require('node:path');
const { checkMarkdownLinks, validateFeatureList } = require('./check-repository.js');

function feature(id, status = 'not-started', dependencies = [], extra = {}) {
  return { id, name: id, status, dependencies, ...extra };
}

function check(features, activeTaskIds) {
  return validateFeatureList({ features, activeTaskIds });
}

test('accepts archived partial and deferred dependencies', () => {
  const result = check([
    feature('V1-T01', 'done'),
    feature('V1-T02', 'partial'),
    feature('V1-T03', 'deferred', ['V1-T01', 'V1-T02']),
    feature('V2-T01', 'not-started')
  ], ['V2-T01']);
  assert.deepEqual(result.errors, []);
  assert.deepEqual(result.next, ['V2-T01']);
});

test('rejects duplicate ids and invalid statuses', () => {
  const result = check([
    feature('T1'),
    feature('T1', 'finished'),
    feature('T2')
  ], ['T2']);
  assert.match(result.errors.join('\n'), /duplicate feature id: T1/);
  assert.match(result.errors.join('\n'), /T1: invalid status finished/);
});

test('rejects missing and cyclic dependencies', () => {
  const missing = check([feature('T1', 'not-started', ['T2'])], ['T1']);
  assert.match(missing.errors.join('\n'), /T1: missing dependency T2/);

  const cyclic = check([
    feature('T1', 'not-started', ['T2']),
    feature('T2', 'not-started', ['T1'])
  ], ['T1', 'T2']);
  assert.match(cyclic.errors.join('\n'), /dependency cycle: T1 -> T2 -> T1/);
});

test('requires active in-progress dependencies and a single active task', () => {
  const result = check([
    feature('T1', 'in-progress', ['T2']),
    feature('T2', 'partial'),
    feature('T3', 'in-progress')
  ], ['T1', 'T2', 'T3']);
  assert.match(result.errors.join('\n'), /only one active task may be in-progress/);
  assert.match(result.errors.join('\n'), /T1: in-progress task requires done dependency T2/);
});

test('requires evidence for active completed work only', () => {
  const result = check([
    feature('OLD', 'done'),
    feature('NOW', 'done', [], { evidence: 'check passed' })
  ], ['OLD', 'NOW']);
  assert.match(result.errors.join('\n'), /OLD: done active task requires evidence/);
  assert.equal(result.errors.some(error => error.includes('NOW:')), false);
});

test('active completed work requires its prerequisites to be complete', () => {
  const result = check([
    feature('T1', 'done', ['T2'], { evidence: 'check passed' }),
    feature('T2', 'not-started')
  ], ['T1', 'T2']);
  assert.match(result.errors.join('\n'), /T1: done task requires done dependency T2/);
});

test('reports no eligible task when active dependencies are not done', () => {
  const result = check([
    feature('T1', 'partial'),
    feature('T2', 'not-started', ['T1'])
  ], ['T1', 'T2']);
  assert.deepEqual(result.next, []);
});

test('resumes the current task or selects the first eligible task in the listed order', () => {
  const listing = [feature('T1'), feature('T2'), feature('T3', 'in-progress')];
  assert.deepEqual(check(listing, ['T2', 'T1', 'T3']).next, ['T3']);
  listing[2].status = 'not-started';
  assert.deepEqual(check(listing, ['T2', 'T1', 'T3']).next, ['T2']);
  const invalid = check([feature('T1', 'not-started', 'T2')], ['T1', 'T1']);
  assert.match(invalid.errors.join('\n'), /dependencies must be an array/);
  assert.match(invalid.errors.join('\n'), /activeTaskIds contains duplicate ids/);
});

test('checks relative links and heading anchors while skipping code and external links', t => {
  const root = fs.mkdtempSync(path.join(os.tmpdir(), 'repo-check-'));
  t.after(() => fs.rmSync(root, { recursive: true, force: true }));
  fs.mkdirSync(path.join(root, 'docs'));
  fs.writeFileSync(path.join(root, 'README.md'), '# Home\n');
  fs.writeFileSync(path.join(root, 'docs', 'details(example).md'), '# More\n');
  fs.writeFileSync(path.join(root, 'docs', 'guide.md'), [
    '# Setup Guide',
    '## Run `npm run check`',
    '## Repeated heading',
    '## Repeated heading',
    '## Repeated heading-1',
    'See [home](../README.md#home), [first](#setup-guide), [second](#repeated-heading-1), and [site](https://example.com).',
    '[command](#run-npm-run-check) [project root](..) [`home`](../README.md)',
    '[explicit suffix](#repeated-heading-1-1) [details](details(example).md#more)',
    '`[inline](missing.md)`',
    '```md',
    '[fenced](also-missing.md)',
    '```',
    '~~~',
    '[unclosed fence](ignored.md)'
  ].join('\n'));

  assert.deepEqual(checkMarkdownLinks(root, ['README.md', 'docs/guide.md']), []);
});

test('reports missing relative paths and heading fragments', t => {
  const root = fs.mkdtempSync(path.join(os.tmpdir(), 'repo-check-'));
  t.after(() => fs.rmSync(root, { recursive: true, force: true }));
  fs.mkdirSync(path.join(root, 'docs'));
  fs.writeFileSync(path.join(root, 'docs', 'guide.md'), '# Existing\n```\nignored\n```\n[bad](missing.md) [anchor](#missing)');
  const errors = checkMarkdownLinks(root, ['docs/guide.md']);
  assert.equal(errors.length, 2);
  assert.match(errors.join('\n'), /missing link target: missing\.md/);
  assert.match(errors.join('\n'), /guide\.md:5: missing heading #missing/);
});
