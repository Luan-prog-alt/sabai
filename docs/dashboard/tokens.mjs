// Liga o uso de tokens (export-usage.mjs) aos commits (git-metrics.mjs) e calcula onde o time
// poderia ter economizado. Usado pelo build.mjs (painel) e pelo case-numbers.mjs (case público).
//
// Atribuição: o trabalho de uma hora vira o próximo commit do mesmo autor.
//   1. se a branch da sessão existe no repositório, procura o próximo commit nessa branch;
//   2. senão, o próximo commit do autor em qualquer branch, desde que saia em até 48 h;
//   3. sem commit nesse prazo, os tokens contam como "exploração sem entrega".
// O gitBranch da sessão é a branch do diretório onde a sessão abriu, não onde o commit caiu
// (um dev pode commitar em outro clone ou worktree), por isso o passo 2 existe.
import { readdirSync, readFileSync, existsSync } from 'node:fs';
import { createDecipheriv } from 'node:crypto';
import path from 'node:path';

const WINDOW_MS = 48 * 3600 * 1000;
export const tokenTotal = (b) => b.input + b.output + b.cacheRead + b.cacheWrite;
// "Efetivo" deixa de fora a leitura de cache, que é barata e domina o total bruto.
export const tokenEffective = (b) => b.input + b.output + b.cacheWrite;

export function readUsage(dir, keyB64, plainDir = null) {
  const out = {};
  if (plainDir && existsSync(plainDir)) {
    for (const f of readdirSync(plainDir).filter((n) => n.endsWith('.json'))) {
      const p = JSON.parse(readFileSync(path.join(plainDir, f), 'utf8'));
      out[p.login] = p;
    }
    return out;
  }
  if (!existsSync(dir)) return out;
  const key = Buffer.from(keyB64 || '', 'base64');
  const files = readdirSync(dir).filter((n) => n.endsWith('.enc.json'));
  if (files.length && key.length !== 32) {
    console.log('Tokens: DASHBOARD_DATA_KEY ausente, exportações ignoradas.');
    return out;
  }
  for (const f of files) {
    try {
      const e = JSON.parse(readFileSync(path.join(dir, f), 'utf8'));
      const d = createDecipheriv('aes-256-gcm', key, Buffer.from(e.iv, 'base64'));
      d.setAuthTag(Buffer.from(e.tag, 'base64'));
      const p = JSON.parse(Buffer.concat([d.update(Buffer.from(e.data, 'base64')), d.final()]).toString('utf8'));
      out[p.login] = p;
    } catch (err) {
      console.log(`Tokens: ${f} não abriu com a chave do time (${err.message}).`);
    }
  }
  return out;
}

export function attribute(usageByLogin, engineering, aliases) {
  const devOfLogin = {};
  for (const [dev, names] of Object.entries(aliases)) for (const n of names) devOfLogin[n.toLowerCase()] = dev;
  const commits = engineering.commits.map((c) => ({ ...c, t: Date.parse(c.date) })).sort((a, b) => a.t - b.t);
  const branchNames = new Set([...engineering.branches.map((b) => b.name), 'master']);
  // cacheWrite1h é a parte de cacheWrite com validade de 1 h; não soma de novo no total.
  const zero = () => ({ input: 0, output: 0, cacheRead: 0, cacheWrite: 0, cacheWrite1h: 0, responses: 0 });
  const add = (acc, k, b) => { const x = (acc[k] ||= zero()); for (const f of Object.keys(x)) x[f] += b[f] || 0; };

  const byCommit = {}, byDev = {}, bySource = {}, byDay = {}, byMethod = {}, unattributed = {};
  const exporters = [], missing = [];
  for (const dev of Object.keys(aliases)) {
    const login = Object.keys(usageByLogin).find((l) => devOfLogin[l] === dev);
    if (!login) { missing.push(dev); continue; }
    exporters.push(dev);
    const mine = commits.filter((c) => c.dev === dev);
    for (const b of usageByLogin[login].buckets) {
      const start = Date.parse(`${b.hour}:00:00Z`);
      add(byDev, dev, b);
      add(bySource, `${b.source}${b.subagent ? ' · subagente' : ''}`, b);
      add(byDay, b.hour.slice(0, 10), b);
      let hit = null, method = 'sem-entrega';
      if (b.branch && branchNames.has(b.branch)) {
        hit = mine.find((c) => c.t >= start && (c.branch === b.branch || (b.branch === 'master' && c.onMaster)));
        if (hit) method = 'branch';
      }
      if (!hit) {
        hit = mine.find((c) => c.t >= start && c.t - start <= WINDOW_MS);
        if (hit) method = 'horario';
      }
      add(byMethod, method, b);
      if (hit) add(byCommit, hit.sha, b);
      else add(unattributed, dev, b);
    }
  }

  // Agrega por card, tipo, raia e branch a partir dos commits.
  const commitBySha = Object.fromEntries(commits.map((c) => [c.sha, c]));
  const byCard = {}, byType = {}, byLane = {}, byBranch = {};
  let reworkAny = zero(), reworkCross = zero(), reworkFast = zero();
  const scale = (b, f) => Object.fromEntries(Object.entries(b).map(([k, v]) => [k, v * f]));
  const addScaled = (acc, b, f) => { for (const k of Object.keys(acc)) acc[k] += (b[k] || 0) * f; };
  for (const [sha, b] of Object.entries(byCommit)) {
    const c = commitBySha[sha];
    add(byCard, c.card || 'sem card', b);
    add(byType, c.type, b);
    add(byBranch, c.branch || 'desconhecida', b);
    const lanes = c.lanes.length ? c.lanes : ['sem-raia'];
    for (const l of lanes) add(byLane, l, scale(b, 1 / lanes.length));
    if (c.onMaster && c.added > 0) {
      addScaled(reworkAny, b, Math.min(1, c.rewrittenLater / c.added));
      addScaled(reworkCross, b, Math.min(1, (c.rewrittenLaterCross || 0) / c.added));
      addScaled(reworkFast, b, Math.min(1, (c.rewrittenLaterFast || 0) / c.added));
    }
  }
  const sumAll = (acc) => Object.values(acc).reduce((s, b) => { for (const k of Object.keys(s)) s[k] += b[k]; return s; }, zero());
  const total = sumAll(byDev);
  const exploration = sumAll(unattributed);
  const round = (b) => Object.fromEntries(Object.entries(b).map(([k, v]) => [k, Math.round(v)]));
  const roundAll = (acc) => Object.fromEntries(Object.entries(acc).map(([k, v]) => [k, round(v)]));
  const share = (b) => (tokenTotal(total) ? +(tokenTotal(b) / tokenTotal(total)).toFixed(3) : 0);

  const topCommits = Object.entries(byCommit)
    .map(([sha, b]) => ({ sha, ...round(b), total: Math.round(tokenTotal(b)), subject: commitBySha[sha].subject, card: commitBySha[sha].card, dev: commitBySha[sha].dev, type: commitBySha[sha].type }))
    .sort((a, b) => b.total - a.total).slice(0, 25);

  return {
    exporters, missing,
    total: round(total),
    effectiveShareOfTotal: tokenTotal(total) ? +(tokenEffective(total) / tokenTotal(total)).toFixed(3) : 0,
    byDev: roundAll(byDev), bySource: roundAll(bySource), byDay: roundAll(byDay), byMethod: roundAll(byMethod),
    byCard: roundAll(byCard), byType: roundAll(byType), byLane: roundAll(byLane), byBranch: roundAll(byBranch),
    topCommits,
    // Alavancas: cada valor é um teto ("até"), com a fórmula ao lado.
    levers: [
      { key: 'dono-unico', label: 'Dono único por arquivo compartilhado',
        formula: 'Σ tokens do commit × (linhas dele reescritas depois por outro dev ÷ linhas que ele adicionou)',
        tokens: round(reworkCross), share: share(reworkCross) },
      { key: 'menos-retrabalho-rapido', label: 'Especificar antes de gerar (código que durou menos de 1 dia)',
        formula: 'Σ tokens do commit × (linhas dele reescritas em menos de 24 h ÷ linhas que ele adicionou)',
        tokens: round(reworkFast), share: share(reworkFast) },
      { key: 'exploracao', label: 'Cards menores e fechados (exploração sem commit em 48 h)',
        formula: 'tokens de horas sem nenhum commit do autor nas 48 h seguintes',
        tokens: round(exploration), share: share(exploration) },
    ],
    reworkTokens: round(reworkAny), reworkShare: share(reworkAny),
  };
}
