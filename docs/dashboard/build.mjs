#!/usr/bin/env node
// Gera o site do painel em _site/.
//
// Com login (padrão): publica index.html + data.enc.json. O plano e os dados do GitHub vão
// cifrados (AES-GCM); cada dev abre com o próprio login e senha, definidos em DASHBOARD_USERS:
//
//     login-do-github:senha-com-12-ou-mais-caracteres      (uma pessoa por linha)
//
// No GitHub Actions, DASHBOARD_USERS é um secret do repositório. Nunca coloque senhas em arquivo versionado.
//
//   node docs/dashboard/build.mjs dono/repo            com login (exige DASHBOARD_USERS)
//   node docs/dashboard/build.mjs dono/repo --open     sem login, só para ver localmente
//   node docs/dashboard/build.mjs --data arquivo.json  usa um snapshot pronto em vez de chamar o GitHub
import { mkdir, writeFile, copyFile, readFile, rm } from 'node:fs/promises';
import { readFileSync, rmSync } from 'node:fs';
import { execFileSync } from 'node:child_process';
import { readUsage, attribute } from './tokens.mjs';
import { webcrypto as crypto } from 'node:crypto';
import { fileURLToPath } from 'node:url';
import path from 'node:path';

const here = path.dirname(fileURLToPath(import.meta.url));
const args = process.argv.slice(2);
const open = args.includes('--open');
const dataFile = args.includes('--data') ? args[args.indexOf('--data') + 1] : null;
const usagePlain = args.includes('--usage-plain') ? path.resolve(args[args.indexOf('--usage-plain') + 1]) : null;
const repo = args.find((a) => /^[\w.-]+\/[\w.-]+$/.test(a) && a !== dataFile) || process.env.GITHUB_REPOSITORY;
const token = process.env.GITHUB_TOKEN || process.env.GH_TOKEN || '';
const outDir = path.resolve(process.env.OUT_DIR || '_site');
const ITERATIONS = 600000;
const fail = (msg) => { console.error(msg); process.exit(1); };

if (!repo && !dataFile) fail('Uso: node docs/dashboard/build.mjs dono/repo [--open]');

// ---------- acessos ----------
const users = [];
for (const [n, raw] of (process.env.DASHBOARD_USERS || '').split(/\r?\n/).entries()) {
  const line = raw.trim();
  if (!line || line.startsWith('#')) continue;
  const cut = line.indexOf(':');
  if (cut < 1) fail(`DASHBOARD_USERS: linha ${n + 1} fora do formato login:senha`);
  const login = line.slice(0, cut).trim().toLowerCase().replace(/^@/, '');
  const password = line.slice(cut + 1);
  if (password.length < 12) fail(`DASHBOARD_USERS: a senha de "${login}" precisa de 12 caracteres ou mais`);
  if (users.some((u) => u.login === login)) fail(`DASHBOARD_USERS: login "${login}" repetido`);
  users.push({ login, password });
}
if (!users.length && !open) {
  fail('Sem acessos: defina DASHBOARD_USERS (login:senha por linha) ou use --open para um preview local sem login.');
}

const plan = JSON.parse(await readFile(path.join(here, 'plan.json'), 'utf8'));
const data = dataFile ? JSON.parse(await readFile(dataFile, 'utf8')) : await snapshot();
data.engineering = engineering();
if (data.engineering && !dataFile) data.engineering.pulls = await pullStats();
data.tokens = tokens(data.engineering);
data.story = story();

await mkdir(outDir, { recursive: true });
await writeFile(path.join(outDir, '.nojekyll'), '');
await copyFile(path.join(here, 'index.html'), path.join(outDir, 'index.html'));
for (const f of ['data.json', 'plan.json', 'data.enc.json']) await rm(path.join(outDir, f), { force: true });

if (users.length) {
  await writeFile(path.join(outDir, 'data.enc.json'), JSON.stringify(await seal({ plan, data }, users, data.repo?.name || repo)));
  console.log(`OK com login: ${users.length} acessos, ${data.issues.length} issues -> ${outDir}`);
} else {
  await writeFile(path.join(outDir, 'data.json'), JSON.stringify(data));
  await copyFile(path.join(here, 'plan.json'), path.join(outDir, 'plan.json'));
  console.log(`OK sem login (--open): ${data.issues.length} issues -> ${outDir}`);
}

// ---------- engenharia ----------
// Métricas do git (git-metrics.mjs). Viajam cifradas junto com o resto do painel.
// Sem histórico completo (checkout raso) a aba Engenharia avisa em vez de mostrar números errados.
function engineering() {
  const out = path.join(outDir, '..', '.git-metrics.tmp.json');
  try {
    if (execFileSync('git', ['rev-parse', '--is-shallow-repository'], { encoding: 'utf8' }).trim() === 'true') {
      console.log('Engenharia: checkout raso, métricas do git puladas (use fetch-depth: 0).');
      return null;
    }
    execFileSync(process.execPath, [path.join(here, 'git-metrics.mjs'), '--out', out], { stdio: 'inherit' });
    return JSON.parse(readFileSync(out, 'utf8'));
  } catch (e) {
    console.log(`Engenharia: métricas do git indisponíveis (${e.message.split('\n')[0]}).`);
    return null;
  } finally {
    rmSync(out, { force: true });
  }
}

// Todos os PRs com tamanho e revisões, para a visão por dev da aba Engenharia.
// Uma chamada GraphQL a cada 100 PRs; autor e revisor viram a chave do dev (dev1, dev2, dev3).
async function pullStats() {
  if (!token) return null;
  const [owner, name] = (repo || '').split('/');
  const aliases = JSON.parse(readFileSync(path.join(here, 'lanes.json'), 'utf8')).aliases;
  const devOf = (login) => Object.keys(aliases).find((d) => aliases[d].some((a) => a.toLowerCase() === String(login || '').toLowerCase())) || null;
  const query = `query($owner:String!,$name:String!,$after:String){repository(owner:$owner,name:$name){pullRequests(first:100,after:$after,orderBy:{field:CREATED_AT,direction:ASC}){
    pageInfo{hasNextPage endCursor}
    nodes{number title body state createdAt mergedAt baseRefName headRefName additions deletions changedFiles
      author{login} mergedBy{login} reviews(first:50){nodes{author{login} state}}}}}}`;
  const out = [];
  let after = null;
  try {
    for (let page = 0; page < 10; page++) {
      const res = await fetch('https://api.github.com/graphql', {
        method: 'POST',
        headers: { Authorization: `Bearer ${token}`, 'Content-Type': 'application/json' },
        body: JSON.stringify({ query, variables: { owner, name, after } }),
      });
      const json = await res.json();
      const prs = json.data?.repository?.pullRequests;
      if (!prs) throw new Error(json.errors?.[0]?.message || `HTTP ${res.status}`);
      for (const p of prs.nodes) {
        const author = devOf(p.author?.login);
        if (!author) continue; // bots e contas fora do time
        out.push({
          n: p.number, author, mergedBy: devOf(p.mergedBy?.login), state: p.state, base: p.baseRefName,
          createdAt: p.createdAt, mergedAt: p.mergedAt, lines: p.additions + p.deletions, files: p.changedFiles,
          titleOk: /^[a-z]+(\([^)]*\))?!?:\s/i.test(p.title),
          card: /\b[A-Z]{2,6}-\d{1,3}\b/.test(`${p.title} ${p.headRefName}`),
          closes: /\b(close[sd]?|fix(e[sd])?|resolve[sd]?|refs)\s+#\d+/i.test(p.body || ''),
          branchOk: /^(feature|fix|hotfix|chore|docs|release)\/[A-Z]+-\d+/i.test(p.headRefName),
          reviews: p.reviews.nodes.map((r) => ({ dev: devOf(r.author?.login), state: r.state })).filter((r) => r.dev && r.dev !== author),
        });
      }
      if (!prs.pageInfo.hasNextPage) break;
      after = prs.pageInfo.endCursor;
    }
    console.log(`PRs para a visão por dev: ${out.length}`);
    return out;
  } catch (e) {
    console.log(`PRs por dev indisponíveis (${e.message}).`);
    return null;
  }
}

// Tokens do Claude Code exportados por cada dev (usage/*.enc.json, cifrados com DASHBOARD_DATA_KEY).
// --usage-plain <pasta> lê exportações sem cifra, só para testar localmente.
function tokens(eng) {
  if (!eng) return null;
  const usage = readUsage(path.join(here, 'usage'), process.env.DASHBOARD_DATA_KEY, usagePlain);
  if (!Object.keys(usage).length) { console.log('Tokens: nenhuma exportação encontrada.'); return null; }
  const lanes = JSON.parse(readFileSync(path.join(here, 'lanes.json'), 'utf8'));
  const t = attribute(usage, eng, lanes.aliases);
  console.log(`Tokens: ${t.exporters.length} dev(s) exportaram; faltam ${t.missing.join(', ') || 'nenhum'}.`);
  return t;
}

// Números do estudo de caso que o build ainda não calcula (agregados de time, sem pessoa):
// docs/case-numbers.json (case-numbers.mjs) e docs/dashboard/ai-cost.json (custo de IA a preço
// de tabela). A aba Engenharia mostra esses números com o selo "medido em" e esconde o item
// quando o arquivo ou o campo falta.
function story() {
  const read = (...parts) => {
    try { return JSON.parse(readFileSync(path.join(here, ...parts), 'utf8')); } catch { return null; }
  };
  const caseNumbers = read('case-numbers.json') || read('..', 'case-numbers.json');
  const cost = read('ai-cost.json');
  if (!caseNumbers && !cost) { console.log('História: sem case-numbers.json nem ai-cost.json.'); return null; }
  console.log(`História: ${[caseNumbers && 'case-numbers.json', cost && 'ai-cost.json'].filter(Boolean).join(' + ')}.`);
  return { case: caseNumbers, cost };
}

// ---------- cifra ----------
// Uma chave aleatória cifra o conteúdo; ela é embrulhada uma vez por pessoa com a chave
// derivada da senha (PBKDF2-SHA256). A página faz o caminho inverso no navegador.
async function seal(payload, people, scope) {
  const enc = new TextEncoder();
  const b64 = (buf) => Buffer.from(buf).toString('base64');
  const sha = async (text) => new Uint8Array(await crypto.subtle.digest('SHA-256', enc.encode(text)));
  const saltPrefix = `sabai-dashboard:${scope}:`;

  const contentRaw = crypto.getRandomValues(new Uint8Array(32));
  const contentKey = await crypto.subtle.importKey('raw', contentRaw, 'AES-GCM', false, ['encrypt']);
  const iv = crypto.getRandomValues(new Uint8Array(12));
  const body = await crypto.subtle.encrypt({ name: 'AES-GCM', iv }, contentKey, enc.encode(JSON.stringify(payload)));

  const entries = [];
  for (const u of people) {
    const base = await crypto.subtle.importKey('raw', enc.encode(u.password), 'PBKDF2', false, ['deriveKey']);
    const userKey = await crypto.subtle.deriveKey(
      { name: 'PBKDF2', hash: 'SHA-256', salt: await sha(`${saltPrefix}salt:${u.login}`), iterations: ITERATIONS },
      base, { name: 'AES-GCM', length: 256 }, false, ['encrypt']);
    const wrapIv = crypto.getRandomValues(new Uint8Array(12));
    const wrapped = await crypto.subtle.encrypt({ name: 'AES-GCM', iv: wrapIv }, userKey, contentRaw);
    entries.push({ id: Buffer.from(await sha(`${saltPrefix}id:${u.login}`)).toString('hex').slice(0, 24), iv: b64(wrapIv), key: b64(wrapped) });
  }
  return { v: 1, saltPrefix, iterations: ITERATIONS, users: entries, iv: b64(iv), data: b64(body) };
}

// ---------- snapshot do GitHub ----------
async function gh(route, { pages = 5 } = {}) {
  const out = [];
  for (let page = 1; page <= pages; page++) {
    const sep = route.includes('?') ? '&' : '?';
    const res = await fetch(`https://api.github.com/repos/${repo}${route}${sep}per_page=100&page=${page}`, {
      headers: {
        Accept: 'application/vnd.github+json',
        'X-GitHub-Api-Version': '2022-11-28',
        'User-Agent': 'project-dashboard',
        ...(token ? { Authorization: `Bearer ${token}` } : {}),
      },
    });
    if (!res.ok) throw new Error(`GitHub ${res.status} em ${route}: ${(await res.text()).slice(0, 200)}`);
    const body = await res.json();
    if (!Array.isArray(body)) return body;
    out.push(...body);
    if (body.length < 100) break;
  }
  return out;
}

async function snapshot() {
  const since = `${plan.project.start}T00:00:00Z`;
  const person = (u) => (u ? { login: u.login, avatar: u.avatar_url, url: u.html_url } : null);
  const codeOf = (text) => (String(text || '').match(/\b([A-Z]{2,5}-\d{1,3})\b/) || [])[1] || null;
  const checks = (body) => ({
    done: (String(body || '').match(/^\s*[-*] \[[xX]\]/gm) || []).length,
    total: (String(body || '').match(/^\s*[-*] \[[ xX]\]/gm) || []).length,
  });

  const info = await gh('');
  const [rawIssues, rawPulls, rawMilestones, rawBranches] = await Promise.all([
    gh('/issues?state=all'),
    gh('/pulls?state=all&sort=updated&direction=desc', { pages: 1 }),
    gh('/milestones?state=all', { pages: 1 }),
    gh('/branches', { pages: 1 }),
  ]);

  // Pull requests (com o resultado das reviews dos que estão abertos)
  const pulls = [];
  for (const p of rawPulls) {
    let approvals = 0, changes = 0;
    if (p.state === 'open') {
      const reviews = await gh(`/pulls/${p.number}/reviews`, { pages: 1 });
      const last = new Map();
      for (const r of reviews) if (r.user && r.state !== 'COMMENTED') last.set(r.user.login, r.state);
      for (const s of last.values()) { if (s === 'APPROVED') approvals++; if (s === 'CHANGES_REQUESTED') changes++; }
    }
    const closes = [...String(p.body || '').matchAll(/(?:close[sd]?|fix(?:e[sd])?|resolve[sd]?)\s*:?\s+#(\d+)/gi)].map((m) => Number(m[1]));
    pulls.push({
      number: p.number, title: p.title, url: p.html_url, state: p.state, draft: p.draft,
      merged: Boolean(p.merged_at), author: person(p.user), head: p.head?.ref || '',
      createdAt: p.created_at, mergedAt: p.merged_at, closedAt: p.closed_at,
      reviewers: (p.requested_reviewers || []).map(person), approvals, changes,
      closes, code: codeOf(String(p.head?.ref || '').toUpperCase()) || codeOf(p.title),
    });
  }

  // Commits de todas as branches desde o kickoff (sem duplicar, sem merges)
  const branchNames = rawBranches.map((b) => b.name).filter((n) => n !== 'gh-pages');
  const seen = new Map();
  const ordered = [info.default_branch, ...branchNames.filter((b) => b !== info.default_branch)].slice(0, 40);
  for (const branch of ordered) {
    let list = [];
    try { list = await gh(`/commits?sha=${encodeURIComponent(branch)}&since=${since}`, { pages: 2 }); } catch { /* branch vazia */ }
    for (const c of list) {
      if (seen.has(c.sha) || (c.parents || []).length > 1) continue;
      seen.set(c.sha, {
        sha: c.sha.slice(0, 7), url: c.html_url, branch,
        message: c.commit.message.split('\n')[0].slice(0, 120),
        author: person(c.author) || { login: null, name: c.commit.author?.name || 'desconhecido' },
        date: c.commit.author?.date,
      });
    }
  }
  const commits = [...seen.values()].sort((a, b) => (a.date < b.date ? 1 : -1));

  // Issues: o status é deduzido do que acontece no Git, ninguém precisa mover card.
  //   fechada -> done | PR aberto -> review | branch ou PR em rascunho -> doing | senão -> todo
  const openPulls = pulls.filter((p) => p.state === 'open');
  const issues = rawIssues.filter((i) => !i.pull_request).map((i) => {
    const code = codeOf(i.title);
    const labels = i.labels.map((l) => (typeof l === 'string' ? l : l.name));
    const mine = (p) => p.closes.includes(i.number) || (code && p.code === code);
    const linked = openPulls.filter(mine);
    const onBranch = code ? commits.filter((c) => c.branch.toUpperCase().includes(code)) : [];
    const hasBranch = code && branchNames.some((b) => b.toUpperCase().includes(code));
    let status = 'todo';
    if (i.state === 'closed') status = 'done';
    else if (linked.some((p) => !p.draft)) status = 'review';
    else if (linked.length || hasBranch || labels.includes('doing')) status = 'doing';
    // Início = primeiro commit na branch do card ou abertura do primeiro PR dele.
    const starts = [...onBranch.map((c) => c.date), ...pulls.filter(mine).map((p) => p.createdAt)].filter(Boolean).sort();
    const workers = [...new Set([...onBranch.map((c) => c.author?.login), ...pulls.filter(mine).map((p) => p.author?.login)].filter(Boolean))];
    return {
      number: i.number, code, title: i.title, url: i.html_url, state: i.state, status,
      blocked: labels.includes('blocked'), labels, assignees: i.assignees.map(person),
      milestone: i.milestone?.title || null, createdAt: i.created_at, closedAt: i.closed_at,
      startedAt: starts[0] || null, workers,
      checks: checks(i.body), pulls: linked.map((p) => p.number),
      body: code === 'KICK-01' ? i.body : undefined,
    };
  });

  console.log(`GitHub ${repo}: ${issues.length} issues, ${pulls.length} PRs, ${commits.length} commits, ${branchNames.length} branches`);
  return {
    generatedAt: new Date().toISOString(),
    repo: { name: info.full_name, url: info.html_url, defaultBranch: info.default_branch },
    issues, pulls: pulls.slice(0, 60), commits: commits.slice(0, 300), branches: branchNames,
    milestones: rawMilestones.map((m) => ({ title: m.title, due: m.due_on, open: m.open_issues, closed: m.closed_issues, state: m.state })),
  };
}
