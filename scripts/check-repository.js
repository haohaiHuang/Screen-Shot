#!/usr/bin/env node

const fs = require('node:fs');
const path = require('node:path');
const { execFileSync } = require('node:child_process');

const VALID_STATUSES = new Set(['not-started', 'in-progress', 'done', 'partial', 'deferred']);

function blankCode(source) {
  return source.replace(/[^\r\n]/g, ' ');
}

function markdownWithoutFences(source) {
  let fence;
  return source.split('\n').map(line => {
    const marker = line.match(/^ {0,3}(`{3,}|~{3,})(.*)$/);
    if (!fence && marker) {
      fence = marker[1];
      return blankCode(line);
    }
    if (!fence) return line;
    if (marker?.[1].startsWith(fence) && !marker[2].trim()) fence = undefined;
    return blankCode(line);
  }).join('\n');
}

function headingAnchors(source) {
  const used = new Map();
  const anchors = new Set();
  for (const line of markdownWithoutFences(source).split(/\r?\n/)) {
    const heading = line.match(/^\s{0,3}#{1,6}\s+(.+?)\s*#*\s*$/)?.[1];
    if (!heading) continue;
    const base = heading
      .replace(/[`*~]/g, '')
      .replace(/\[([^\]]+)\]\([^)]*\)/g, '$1')
      .replace(/<[^>]+>/g, '')
      .toLowerCase()
      .trim()
      .replace(/[^\p{L}\p{N} _-]/gu, '')
      .replace(/\s/g, '-');
    let count = used.get(base) ?? 0;
    let anchor = count === 0 ? base : `${base}-${count}`;
    while (anchors.has(anchor)) anchor = `${base}-${++count}`;
    used.set(base, count + 1);
    anchors.add(anchor);
  }
  return anchors;
}

function markdownLinks(source) {
  const text = markdownWithoutFences(source).replace(/(`+)(.*?)\1/g, blankCode);
  const links = [];
  const pattern = /!?\[[^\]]*\]\(\s*(<[^>]+>|(?:[^\s()]|\([^()\s]*\))+)(?:\s+[^)]*)?\)/g;
  for (const match of text.matchAll(pattern)) {
    const destination = match[1].startsWith('<') && match[1].endsWith('>')
      ? match[1].slice(1, -1)
      : match[1];
    links.push({ destination, offset: match.index });
  }
  return links;
}

function checkMarkdownLinks(root, files) {
  const errors = [];
  const documents = new Map();
  for (const relativePath of files) {
    const fullPath = path.join(root, relativePath);
    if (fs.existsSync(fullPath) && fs.statSync(fullPath).isFile())
      documents.set(relativePath, fs.readFileSync(fullPath, 'utf8'));
  }

  for (const [relativePath, source] of documents) {
    for (const { destination, offset } of markdownLinks(source)) {
      if (/^(?:[a-z][a-z\d+.-]*:|\/\/)/i.test(destination)) continue;
      const [rawTarget, rawFragment] = destination.split('#', 2);
      const line = source.slice(0, offset).split('\n').length;
      const location = `${relativePath}:${line}`;
      let targetPath, fragment;
      try {
        targetPath = decodeURIComponent(rawTarget || relativePath);
        fragment = decodeURIComponent(rawFragment ?? '').toLowerCase();
      } catch {
        errors.push(`${location}: invalid link encoding: ${destination}`);
        continue;
      }
      const resolved = rawTarget
        ? path.posix.normalize(path.posix.join(path.posix.dirname(relativePath), targetPath))
        : relativePath;
      if (resolved === '..' || resolved.startsWith('../') || path.posix.isAbsolute(targetPath)) {
        errors.push(`${location}: link escapes repository: ${destination}`);
        continue;
      }
      const fullTarget = path.join(root, resolved);
      if (!fs.existsSync(fullTarget)) {
        errors.push(`${location}: missing link target: ${destination}`);
        continue;
      }
      if (fragment && /\.md$/i.test(resolved) && fs.statSync(fullTarget).isFile()) {
        const target = documents.get(resolved) ?? fs.readFileSync(fullTarget, 'utf8');
        if (!headingAnchors(target).has(fragment)) {
          errors.push(`${location}: missing heading #${rawFragment} in ${resolved}`);
        }
      }
    }
  }
  return errors;
}

function validateFeatureList(data) {
  const errors = [];
  if (!data || !Array.isArray(data.features)) {
    return { errors: ['feature_list.json must contain a features array'], next: [] };
  }
  if (!Array.isArray(data.activeTaskIds)) errors.push('feature_list.json must contain an activeTaskIds array');

  const ids = new Map();
  for (const feature of data.features) {
    if (!feature || typeof feature.id !== 'string' || !feature.id.trim()) {
      errors.push('every feature must have a non-empty string id');
      continue;
    }
    if (ids.has(feature.id)) errors.push(`duplicate feature id: ${feature.id}`);
    else ids.set(feature.id, feature);
    if (!VALID_STATUSES.has(feature.status)) errors.push(`${feature.id}: invalid status ${String(feature.status)}`);
    if (!Array.isArray(feature.dependencies)) errors.push(`${feature.id}: dependencies must be an array`);
  }

  const active = Array.isArray(data.activeTaskIds) ? data.activeTaskIds : [];
  const activeIds = new Set(active);
  if (activeIds.size !== active.length) errors.push('activeTaskIds contains duplicate ids');
  for (const id of activeIds) {
    if (!ids.has(id)) errors.push(`activeTaskIds references missing feature: ${id}`);
  }
  for (const feature of data.features) {
    if (!feature || !Array.isArray(feature.dependencies)) continue;
    for (const dependency of feature.dependencies) {
      if (!ids.has(dependency)) errors.push(`${feature.id}: missing dependency ${dependency}`);
    }
  }

  const visiting = new Set();
  const visited = new Set();
  function visit(id, chain = []) {
    if (visiting.has(id)) {
      errors.push(`dependency cycle: ${[...chain, id].join(' -> ')}`);
      return;
    }
    if (visited.has(id) || !ids.has(id)) return;
    visiting.add(id);
    const dependencies = ids.get(id).dependencies;
    if (Array.isArray(dependencies)) {
      for (const dependency of dependencies) visit(dependency, [...chain, id]);
    }
    visiting.delete(id);
    visited.add(id);
  }
  for (const id of ids.keys()) visit(id);

  const activeInProgress = [...activeIds].filter(id => ids.get(id)?.status === 'in-progress');
  if (activeInProgress.length > 1) errors.push(`only one active task may be in-progress: ${activeInProgress.join(', ')}`);
  for (const id of activeIds) {
    const feature = ids.get(id);
    if (!feature) continue;
    if (['in-progress', 'done'].includes(feature.status) && Array.isArray(feature.dependencies)) {
      for (const dependency of feature.dependencies) {
        if (ids.get(dependency)?.status !== 'done') {
          errors.push(`${id}: ${feature.status} task requires done dependency ${dependency}`);
        }
      }
    }
    if (feature.status === 'done' && !(typeof feature.evidence === 'string' && feature.evidence.trim())) {
      errors.push(`${id}: done active task requires evidence`);
    }
  }

  const next = [...activeIds]
    .map(id => ids.get(id))
    .find(feature => feature?.status === 'not-started'
      && Array.isArray(feature.dependencies)
      && feature.dependencies.every(id => ids.get(id)?.status === 'done'));
  return { errors, next: activeInProgress.length ? activeInProgress : next ? [next.id] : [] };
}

function trackedMarkdownFiles(root) {
  if (fs.existsSync(path.join(root, '.git'))) {
    return execFileSync('git', ['ls-files', '-z', '--cached', '--others', '--exclude-standard'], {
      cwd: root, encoding: 'utf8'
    }).split('\0').filter(file => /\.md$/i.test(file) && fs.existsSync(path.join(root, file)));
  }
  const rootFiles = fs.readdirSync(root, { withFileTypes: true });
  const docs = fs.readdirSync(path.join(root, 'docs'), { recursive: true, withFileTypes: true });
  return [...rootFiles, ...docs]
    .filter(file => file.isFile() && /\.md$/i.test(file.name) && file.name !== 'progress.md')
    .map(file => path.relative(root, path.join(file.parentPath, file.name)));
}

function run(root = process.cwd()) {
  const featurePath = path.join(root, 'feature_list.json');
  let data;
  try {
    data = JSON.parse(fs.readFileSync(featurePath, 'utf8'));
  } catch (error) {
    console.error(`feature_list.json: ${error.message}`);
    return 1;
  }
  const result = validateFeatureList(data);
  const errors = result.errors;
  errors.push(...checkMarkdownLinks(root, trackedMarkdownFiles(root)));
  if (errors.length) {
    for (const error of errors) console.error(`ERROR ${error}`);
    return 1;
  }
  console.log('Repository metadata and Markdown links are valid.');
  if (result.next.length) console.log(`Next active task: ${result.next[0]}`);
  else console.log('No eligible active task.');
  return 0;
}

if (require.main === module) process.exitCode = run();

module.exports = { checkMarkdownLinks, headingAnchors, markdownLinks, validateFeatureList };
