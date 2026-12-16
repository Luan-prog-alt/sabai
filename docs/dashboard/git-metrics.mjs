#!/usr/bin/env node
// Métricas de engenharia a partir do git: commits, branches, tipo de mudança, retrabalho,
// duplicação e trabalho em paralelo. Só lê o repositório; não chama rede nem grava fora de --out.
//
//   node docs/dashboard/git-metrics.mjs                  grava _site/git-metrics.json
//   node docs/dashboard/git-metrics.mjs --out arq.json
//
// Precisa do histórico completo (no Actions: actions/checkout com fetch-depth: 0).
//
// Retrabalho: para cada commit que entrou na master, as linhas que ele apagou ou trocou são
// procuradas com `git blame` no commit pai. Assim sabemos quem as escreveu, quando, e se quem
// reescreveu foi o próprio autor (retrabalho próprio) ou um colega (retrabalho cruzado).
// Só a história da master conta, para um squash merge não contar as mesmas linhas duas vezes.
import { execFileSync } from 'node:child_process';
import { createHash } from 'node:crypto';
import { readFileSync, writeFileSync, mkdirSync } from 'node:fs';
import { fileURLToPath } from 'node:url';
import path from 'node:path';

const here = path.dirname(fileURLToPath(import.meta.url));
const args = process.argv.slice(2);
const outFile = path.resolve(args.includes('--out') ? args[args.indexOf('--out') + 1] : '_site/git-metrics.json');
const config = JSON.parse(readFileSync(path.join(here, 'lanes.json'), 'utf8'));

const git = (...a) => execFileSync('git', a, { encoding: 'utf8', maxBuffer: 512 * 1024 * 1024 });
const tryGit = (...a) => { try { return git(...a); } catch { return ''; } };
const DAY = 86400000;
const MASTER = tryGit('rev-parse', '--verify', '-q', 'origin/master') ? 'origin/master' : 'master';

// ---------- quem é quem e de quem é cada arquivo ----------
const devOf = new Map();
for (const [dev, names] of Object.entries(config.aliases)) for (const n of names) devOf.set(n.toLowerCase(), dev);
const bots = new Set(config.bots.map((b) => b.toLowerCase()));
const dev = (name) => devOf.get(String(name).toLowerCase()) || (bots.has(String(name).toLowerCase()) ? 'bot' : 'outro');

const lanePrefixes = Object.entries(config.lanes)
  .flatMap(([lane, paths]) => paths.map((p) => ({ lane, p })))
  .sort((a, b) => b.p.length - a.p.length);
const matches = (file, p) => (p.endsWith('/') ? file.startsWith(p) : p.endsWith('*') ? file.startsWith(p.slice(0, -1)) : file === p);
const laneOf = (file) => (lanePrefixes.find(({ p }) => matches(file, p)) || { lane: 'sem-raia' }).lane;
const generated = new Set(config.generated);
const ignored = (file) => generated.has(file) || /\.(png|jpe?g|webp|gif|svg|ico|pdf|woff2?)$/i.test(file);

// ---------- tipo do commit ----------
const PREFIX = {
  feat: 'inclusao',
  fix: 'alteracao', refactor: 'alteracao', perf: 'alteracao', revert: 'alteracao',
  chore: 'manutencao', build: 'manutencao', ci: 'manutencao', docs: 'manutencao', test: 'manutencao', style: 'manutencao',
};
const CONVENTIONAL = /^([a-z]+)(\([^)]*\))?!?:\s/i;
const MAINTENANCE_FILE = /^(test\/|spec\/|\.github\/|bin\/|\.githooks\/|docs\/|config\/(ci|brakeman|importmap|bundler)|Gemfile|\.rubocop|.*\.md$)/;
function classify(subject, files) {
  const m = subject.match(CONVENTIONAL);
  if (m && PREFIX[m[1].toLowerCase()]) return { type: PREFIX[m[1].toLowerCase()], source: 'prefixo', prefix: m[1].toLowerCase() };
  const real = files.filter((f) => !ignored(f.path));
  if (real.length && real.every((f) => f.status === 'A')) return { type: 'inclusao', source: 'inferido', prefix: null };
  if (real.length && real.every((f) => MAINTENANCE_FILE.test(f.path))) return { type: 'manutencao', source: 'inferido', prefix: null };
  return { type: 'alteracao', source: 'inferido', prefix: null };
}
const CARD = /\b([A-Z]{2,6}-\d{1,3})\b/;
const cardOf = (...texts) => {
  for (const t of texts) { const m = String(t || '').toUpperCase().match(CARD); if (m) return m[1]; }
  return null;
};

// ---------- commits de todas as branches ----------
const refs = git('for-each-ref', '--format=%(refname:short)', 'refs/remotes/origin', 'refs/heads')
  .split('\n').filter((r) => r && !/HEAD$|gh-pages/.test(r) && r !== 'origin');
const raw = git('log', ...refs, '--no-merges', '--no-renames', '--date=iso-strict',
  '--format=%x1e%H%x1f%P%x1f%an%x1f%aI%x1f%s', '--name-status');
const numstat = new Map();
for (const block of git('log', ...refs, '--no-merges', '--no-renames', '--format=%x1e%H', '--numstat').split('\x1e').slice(1)) {
  const [sha, ...lines] = block.trim().split('\n');
  const map = new Map();
  for (const l of lines) { const [a, d, p] = l.split('\t'); if (p) map.set(p, { add: a === '-' ? 0 : +a, del: d === '-' ? 0 : +d }); }
  numstat.set(sha, map);
}
const commits = new Map();
for (const block of raw.split('\x1e').slice(1)) {
  const [head, ...lines] = block.trim().split('\n');
  const [sha, parents, author, date, subject] = head.split('\x1f');
  const stats = numstat.get(sha) || new Map();
  const files = lines.filter(Boolean).map((l) => {
    const [status, p] = l.split('\t');
    return { status: status[0], path: p, ...(stats.get(p) || { add: 0, del: 0 }) };
  });
  commits.set(sha, { sha, parents: parents.split(' ').filter(Boolean), author, dev: dev(author), date, subject, files });
}

// ---------- de qual branch e PR veio cada commit ----------
const onMaster = new Set(git('rev-list', '--no-merges', MASTER).split('\n').filter(Boolean));
const branchOf = new Map();
const branches = [];
const seenBranch = new Set();
// A remota vem antes da local de mesmo nome, e só a primeira conta.
for (const ref of [...refs].sort((a, b) => Number(!a.startsWith('origin/')) - Number(!b.startsWith('origin/')))) {
  const name = ref.replace(/^origin\//, '');
  if (name === 'master' || name === 'main' || seenBranch.has(name)) continue;
  seenBranch.add(name);
  const own = git('rev-list', '--no-merges', `${MASTER}..${ref}`).split('\n').filter(Boolean);
  for (const sha of own) if (!branchOf.has(sha)) branchOf.set(sha, name);
  if (own.length) branches.push({ name, commits: own, source: 'branch' });
}
// Merges de PR sem squash: "Merge pull request #159 from dono/feature/ADM-02-...".
for (const line of git('log', '--merges', '--first-parent', MASTER, '--format=%H%x1f%s%x1f%aI').split('\n').filter(Boolean)) {
  const [sha, subject, date] = line.split('\x1f');
  const m = subject.match(/Merge pull request #(\d+) from [^/]+\/(.+)$/);
  if (!m) continue;
  const inside = tryGit('rev-list', '--no-merges', `${sha}^1..${sha}^2`).split('\n').filter(Boolean);
  for (const s of inside) if (!branchOf.has(s)) branchOf.set(s, m[2]);
  const existing = branches.find((b) => b.name === m[2]);
  if (existing) Object.assign(existing, { pr: +m[1], mergedAt: date });
  else branches.push({ name: m[2], commits: inside, source: 'merge', pr: +m[1], mergedAt: date });
}
// Squash merges: o commit na master traz "(#165)" no assunto.
for (const c of commits.values()) {
  const pr = c.subject.match(/\(#(\d+)\)\s*$/);
  if (pr) c.pr = +pr[1];
  c.branch = branchOf.get(c.sha) || (onMaster.has(c.sha) ? 'master' : null);
  c.onMaster = onMaster.has(c.sha);
  c.card = cardOf(c.branch, c.subject);
  Object.assign(c, classify(c.subject, c.files));
  const lanes = new Set(c.files.filter((f) => !ignored(f.path)).map((f) => laneOf(f.path)));
  c.lanes = [...lanes];
  c.offLane = c.files.filter((f) => !ignored(f.path)).filter((f) => {
    const lane = laneOf(f.path);
    return ['dev1', 'dev2', 'dev3'].includes(lane) && ['dev1', 'dev2', 'dev3'].includes(c.dev) && lane !== c.dev;
  }).length;
  c.added = c.files.reduce((s, f) => s + (ignored(f.path) ? 0 : f.add), 0);
  c.deleted = c.files.reduce((s, f) => s + (ignored(f.path) ? 0 : f.del), 0);
}
for (const b of branches) {
  const cs = b.commits.map((s) => commits.get(s)).filter(Boolean);
  const devs = {};
  for (const c of cs) devs[c.dev] = (devs[c.dev] || 0) + 1;
  b.dev = Object.entries(devs).sort((x, y) => y[1] - x[1])[0]?.[0] || 'outro';
  b.card = cardOf(b.name, ...cs.map((c) => c.subject));
  b.firstAt = cs.map((c) => c.date).sort()[0] || null;
  b.lastAt = cs.map((c) => c.date).sort().at(-1) || null;
  const squash = [...commits.values()].find((c) => c.onMaster && b.card && c.card === b.card && c.pr && c.date >= (b.lastAt || ''));
  if (!b.mergedAt && squash) Object.assign(b, { mergedAt: squash.date, pr: squash.pr });
  b.files = [...new Set(cs.flatMap((c) => c.files.map((f) => f.path)).filter((f) => !ignored(f)))];
  b.cycleHours = b.firstAt && b.mergedAt ? Math.round((Date.parse(b.mergedAt) - Date.parse(b.firstAt)) / 36e4) / 10 : null;
  b.namingOk = /^(feature|fix|hotfix|chore|docs|release)\/[A-Z]+-\d+[a-z0-9-]*/i.test(b.name);
}

// ---------- retrabalho por linha (só a história da master) ----------
const masterChain = git('rev-list', '--no-merges', '--reverse', MASTER).split('\n').filter(Boolean);
const shaInfo = new Map();
const rewrites = [];
function hunks(sha) {
  const out = tryGit('diff', '-U0', '--no-renames', '--no-color', `${sha}^`, sha);
  const files = []; let cur = null;
  for (const line of out.split('\n')) {
    if (line.startsWith('diff --git ')) { cur = null; continue; }
    if (line.startsWith('--- ')) { const p = line.slice(4); cur = p === '/dev/null' ? null : { path: p.replace(/^a\//, ''), ranges: [], added: [] }; if (cur) files.push(cur); continue; }
    if (line.startsWith('+++ ') || !cur) continue;
    const h = line.match(/^@@ -(\d+)(?:,(\d+))? \+\d+(?:,\d+)? @@/);
    if (h) { const n = h[2] === undefined ? 1 : +h[2]; if (n > 0) cur.ranges.push([+h[1], n]); continue; }
    if (line.startsWith('+')) cur.added.push(line.slice(1));
  }
  return files.filter((f) => !ignored(f.path));
}
function blame(rev, file, ranges) {
  const args = ['blame', '--porcelain', '-w'];
  for (const [start, n] of ranges) args.push('-L', `${start},+${n}`);
  const out = tryGit(...args, rev, '--', file);
  const counts = new Map(); let cur = null;
  for (const line of out.split('\n')) {
    const head = line.match(/^([0-9a-f]{40}) \d+ \d+/);
    if (head) { cur = head[1]; counts.set(cur, (counts.get(cur) || 0) + 1); continue; }
    if (!cur) continue;
    if (line.startsWith('author ')) shaInfo.set(cur, { ...(shaInfo.get(cur) || {}), author: line.slice(7) });
    if (line.startsWith('author-time ')) shaInfo.set(cur, { ...(shaInfo.get(cur) || {}), time: +line.slice(12) * 1000 });
  }
  return counts;
}
const addedByCommit = new Map();
for (const sha of masterChain) {
  const c = commits.get(sha);
  if (!c || c.parents.length !== 1) continue;
  for (const f of hunks(sha)) {
    addedByCommit.set(sha, [...(addedByCommit.get(sha) || []), { path: f.path, lines: f.added }]);
    if (!f.ranges.length) continue;
    for (const [origSha, lines] of blame(`${sha}^`, f.path, f.ranges)) {
      const info = shaInfo.get(origSha) || {};
      rewrites.push({
        file: f.path, lines, by: c.dev, bySha: sha, of: dev(info.author || ''), ofSha: origSha,
        ageHours: info.time ? Math.max(0, Math.round((Date.parse(c.date) - info.time) / 36e5)) : null,
        card: c.card, ofCard: commits.get(origSha)?.card || null,
      });
    }
  }
}

// ---------- o que sobreviveu até hoje ----------
const survived = new Map();
for (const file of git('ls-tree', '-r', '--name-only', MASTER).split('\n').filter((f) => f && !ignored(f))) {
  for (const [sha, n] of blame(MASTER, file, [])) survived.set(sha, (survived.get(sha) || 0) + n);
}

// ---------- duplicação: o mesmo trecho escrito por devs diferentes ----------
// Mantém os nomes (é o que distingue uma lógica da outra) e ignora espaço, comentário e o
// conteúdo de strings e números, que mudam quando alguém reescreve a mesma ideia.
const normalize = (l) => l.replace(/<%#.*?%>|^\s*#.*$|\s\/\/.*$/g, '').replace(/(["'])(?:\\.|(?!\1).)*\1/g, 'S')
  .replace(/\d+/g, 'n').replace(/\s+/g, '');
const firstSeen = new Map();
const shingleHits = new Map();
const duplicates = new Map();
for (const sha of masterChain) {
  const c = commits.get(sha);
  for (const { path: file, lines } of addedByCommit.get(sha) || []) {
    const raw = lines.map((l) => l.trim()).filter((l) => l.length >= 12);
    const norm = raw.map(normalize);
    for (let i = 0; i + 4 <= norm.length; i++) {
      const key = createHash('sha1').update(norm.slice(i, i + 4).join('\n')).digest('hex');
      shingleHits.set(key, (shingleHits.get(key) || 0) + 1);
      const seen = firstSeen.get(key);
      if (!seen) { firstSeen.set(key, { sha, dev: c.dev, file }); continue; }
      if (seen.dev === c.dev || seen.sha === sha) continue;
      const pair = `${seen.sha}|${seen.file}|${sha}|${file}`;
      const d = duplicates.get(pair) || { first: { sha: seen.sha, dev: seen.dev, file: seen.file, card: commits.get(seen.sha)?.card || null },
        again: { sha, dev: c.dev, file, card: c.card }, shingles: 0, keys: [] };
      d.shingles += 1; d.keys.push(key); duplicates.set(pair, d);
    }
  }
}
// Trecho que se repete em muitos lugares é estrutura (boilerplate), não cópia.
const dupList = [...duplicates.values()]
  .map((d) => ({ ...d, shingles: d.keys.filter((k) => shingleHits.get(k) <= 3).length, keys: undefined }))
  .filter((d) => d.shingles >= 2)
  .sort((a, b) => b.shingles - a.shingles);

// ---------- branches de devs diferentes no mesmo arquivo ao mesmo tempo ----------
const parallel = [];
const live = branches.filter((b) => b.firstAt && ['dev1', 'dev2', 'dev3'].includes(b.dev));
for (let i = 0; i < live.length; i++) {
  for (let j = i + 1; j < live.length; j++) {
    const a = live[i], b = live[j];
    if (a.dev === b.dev) continue;
    const aEnd = a.mergedAt || a.lastAt, bEnd = b.mergedAt || b.lastAt;
    if (a.firstAt > bEnd || b.firstAt > aEnd) continue;
    const shared = a.files.filter((f) => b.files.includes(f));
    if (shared.length) parallel.push({ a: { name: a.name, dev: a.dev, card: a.card }, b: { name: b.name, dev: b.dev, card: b.card }, files: shared });
  }
}
parallel.sort((x, y) => y.files.length - x.files.length);

// ---------- agregados ----------
const sum = (xs, f) => xs.reduce((s, x) => s + f(x), 0);
const group = (xs, key, val) => xs.reduce((acc, x) => { const k = key(x); acc[k] = (acc[k] || 0) + val(x); return acc; }, {});
const humans = (c) => ['dev1', 'dev2', 'dev3'].includes(c.dev);
const all = [...commits.values()].filter(humans);
const rewritesHuman = rewrites.filter((r) => r.of !== 'bot' && r.by !== 'bot');

const byFile = Object.values(rewritesHuman.reduce((acc, r) => {
  const f = acc[r.file] || (acc[r.file] = { file: r.file, lane: laneOf(r.file), lines: 0, cross: 0, events: new Set(), devs: new Set() });
  f.lines += r.lines; if (r.by !== r.of) f.cross += r.lines; f.events.add(r.bySha); f.devs.add(r.by); f.devs.add(r.of);
  return acc;
}, {})).map((f) => ({ ...f, events: f.events.size, devs: [...f.devs].filter((d) => d !== 'outro').sort() }))
  .sort((a, b) => b.lines - a.lines);

const matrix = {};
for (const r of rewritesHuman) { matrix[r.by] ||= {}; matrix[r.by][r.of] = (matrix[r.by][r.of] || 0) + r.lines; }

const ageBucket = (h) => (h === null ? 'desconhecida' : h < 24 ? 'menos de 1 dia' : h < 72 ? '1 a 3 dias' : 'mais de 3 dias');
const masterAdded = sum(all.filter((c) => c.onMaster), (c) => c.added);
const metrics = {
  generatedAt: new Date().toISOString(),
  head: git('rev-parse', '--short', MASTER).trim(),
  totals: {
    commits: all.length,
    commitsOnMaster: all.filter((c) => c.onMaster).length,
    branches: branches.length,
    linesAddedOnMaster: masterAdded,
    linesRewritten: sum(rewritesHuman, (r) => r.lines),
    linesRewrittenCross: sum(rewritesHuman.filter((r) => r.by !== r.of), (r) => r.lines),
    linesSurviving: sum(all.filter((c) => c.onMaster), (c) => survived.get(c.sha) || 0),
    conventionalShare: all.length ? +(all.filter((c) => c.source === 'prefixo').length / all.length).toFixed(3) : 0,
    conflictCommits: [...commits.values()].filter((c) => /conflict/i.test(c.subject)).length,
  },
  byType: group(all, (c) => c.type, () => 1),
  byTypeSource: group(all, (c) => `${c.type}:${c.source}`, () => 1),
  byDevType: all.reduce((acc, c) => { (acc[c.dev] ||= {})[c.type] = (acc[c.dev][c.type] || 0) + 1; return acc; }, {}),
  byLane: group(all.flatMap((c) => c.files.filter((f) => !ignored(f.path)).map((f) => ({ lane: laneOf(f.path), n: f.add + f.del }))), (x) => x.lane, (x) => x.n),
  rework: {
    matrix,
    byAge: group(rewritesHuman, (r) => ageBucket(r.ageHours), (r) => r.lines),
    byLane: group(rewritesHuman, (r) => laneOf(r.file), (r) => r.lines),
    byCard: group(rewritesHuman.filter((r) => r.ofCard), (r) => r.ofCard, (r) => r.lines),
    files: byFile.slice(0, 40),
  },
  duplicates: dupList.slice(0, 30),
  parallel: parallel.slice(0, 30),
  offLane: group(all.filter((c) => c.offLane), (c) => c.dev, (c) => c.offLane),
  branches: branches.map(({ commits: cs, files, ...b }) => ({ ...b, commits: cs.length, files: files.length }))
    .sort((a, b) => String(a.firstAt).localeCompare(String(b.firstAt))),
  commits: all.map((c) => ({
    sha: c.sha.slice(0, 10), date: c.date, dev: c.dev, subject: c.subject.slice(0, 120), type: c.type, source: c.source,
    card: c.card, branch: c.branch, pr: c.pr || null, onMaster: c.onMaster, lanes: c.lanes, offLane: c.offLane,
    added: c.added, deleted: c.deleted, survived: c.onMaster ? (survived.get(c.sha) || 0) : null,
    rewrittenLater: sum(rewritesHuman.filter((r) => r.ofSha === c.sha), (r) => r.lines),
    rewrittenLaterCross: sum(rewritesHuman.filter((r) => r.ofSha === c.sha && r.by !== r.of), (r) => r.lines),
    rewrittenLaterFast: sum(rewritesHuman.filter((r) => r.ofSha === c.sha && r.ageHours !== null && r.ageHours < 24), (r) => r.lines),
  })).sort((a, b) => (a.date < b.date ? 1 : -1)),
};

mkdirSync(path.dirname(outFile), { recursive: true });
writeFileSync(outFile, JSON.stringify(metrics, null, 1));
const t = metrics.totals;
console.log(`git-metrics: ${t.commits} commits (${t.commitsOnMaster} na master), ${t.branches} branches, `
  + `${t.linesRewritten} linhas reescritas (${t.linesRewrittenCross} cruzadas), ${dupList.length} duplicações, `
  + `${parallel.length} pares em paralelo -> ${path.relative(process.cwd(), outFile)}`);
