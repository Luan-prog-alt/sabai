#!/usr/bin/env node
// Números públicos do case de portfólio (docs/CASE-STUDY.md), gerados a partir do git e das
// exportações de tokens. Só agregados de time e de raia: nada por pessoa, nenhum nome ou login.
//
//   DASHBOARD_DATA_KEY=<chave> node docs/dashboard/case-numbers.mjs          grava docs/case-numbers.json
//   node docs/dashboard/case-numbers.mjs --usage-plain <pasta> --out arq.json  testa sem a chave
import { execFileSync } from 'node:child_process';
import { readFileSync, writeFileSync, rmSync } from 'node:fs';
import { tmpdir } from 'node:os';
import { fileURLToPath } from 'node:url';
import path from 'node:path';
import { readUsage, attribute, tokenTotal, tokenEffective } from './tokens.mjs';

const here = path.dirname(fileURLToPath(import.meta.url));
const args = process.argv.slice(2);
const opt = (n) => (args.includes(n) ? args[args.indexOf(n) + 1] : null);
const outFile = path.resolve(opt('--out') || path.join(here, '..', 'case-numbers.json'));

const tmp = path.join(tmpdir(), `sabai-git-metrics-${process.pid}.json`);
execFileSync(process.execPath, [path.join(here, 'git-metrics.mjs'), '--out', tmp], { stdio: 'inherit' });
const g = JSON.parse(readFileSync(tmp, 'utf8'));
rmSync(tmp, { force: true });
const lanes = JSON.parse(readFileSync(path.join(here, 'lanes.json'), 'utf8'));
const usage = readUsage(path.join(here, 'usage'), process.env.DASHBOARD_DATA_KEY, opt('--usage-plain') && path.resolve(opt('--usage-plain')));
const t = Object.keys(usage).length ? attribute(usage, g, lanes.aliases) : null;

const ratio = (a, b) => (b ? +(a / b).toFixed(3) : null);
const LANE = { dev1: 'DEV-01 lane', dev2: 'DEV-02 lane', dev3: 'DEV-03 lane', compartilhada: 'shared', 'sem-raia': 'no owner' };
const renameLanes = (obj) => Object.fromEntries(Object.entries(obj).map(([k, v]) => [LANE[k] || k, v]));
const median = (xs) => { const s = xs.filter((x) => x !== null).sort((a, b) => a - b); return s.length ? s[Math.floor(s.length / 2)] : null; };
const p90 = (xs) => { const s = xs.filter((x) => x !== null).sort((a, b) => a - b); return s.length ? s[Math.min(s.length - 1, Math.floor(s.length * 0.9))] : null; };
const tot = g.totals;
const crossFiles = g.rework.files.filter((f) => f.cross > 0).length;

const numbers = {
  _about: 'Gerado por docs/dashboard/case-numbers.mjs. Só agregados de time e de raia. Linhas: código que entrou na master (sem merges, sem arquivos gerados nem binários).',
  generatedAt: new Date().toISOString(),
  masterHead: g.head,
  git: {
    humanCommits: tot.commits,
    commitsOnMaster: tot.commitsOnMaster,
    branches: tot.branches,
    branchNamingAdherence: ratio(g.branches.filter((b) => b.namingOk).length, g.branches.length),
    conventionalCommitShare: tot.conventionalShare,
    commitsByType: g.byType,
    commitsByTypeInferred: Object.fromEntries(Object.entries(g.byTypeSource).filter(([k]) => k.endsWith(':inferido')).map(([k, v]) => [k.split(':')[0], v])),
    cycleHoursMedian: median(g.branches.map((b) => b.cycleHours)),
    cycleHoursP90: p90(g.branches.map((b) => b.cycleHours)),
    conflictResolutionCommits: tot.conflictCommits,
  },
  rework: {
    linesAddedOnMaster: tot.linesAddedOnMaster,
    linesRewrittenLater: tot.linesRewritten,
    rewrittenShare: ratio(tot.linesRewritten, tot.linesAddedOnMaster),
    crossDevShareOfRewrites: ratio(tot.linesRewrittenCross, tot.linesRewritten),
    linesSurvivingToday: tot.linesSurviving,
    survivalShare: ratio(tot.linesSurviving, tot.linesAddedOnMaster),
    rewrittenByAge: g.rework.byAge,
    rewrittenByLane: renameLanes(g.rework.byLane),
    noOwnerShareOfRewrites: ratio(g.rework.byLane['sem-raia'] || 0, tot.linesRewritten),
    filesWithCrossDevRewrites: crossFiles,
    parallelBranchPairsOnSameFiles: g.parallel.length,
    crossDevDuplicateBlocks: g.duplicates.length,
  },
  aiTokens: t && {
    scope: t.missing.length ? `sample: only ${t.exporters.map((d) => `DEV-0${d.slice(3)}`).join(', ')} exported usage` : 'whole team',
    totalTokens: tokenTotal(t.total),
    effectiveTokens: tokenEffective(t.total),
    effectiveShare: t.effectiveShareOfTotal,
    cacheReadShare: ratio(t.total.cacheRead, tokenTotal(t.total)),
    responses: t.total.responses,
    bySource: Object.fromEntries(Object.entries(t.bySource).map(([k, v]) => [k, tokenTotal(v)])),
    byChangeType: Object.fromEntries(Object.entries(t.byType).map(([k, v]) => [k, tokenTotal(v)])),
    attribution: Object.fromEntries(Object.entries(t.byMethod).map(([k, v]) => [k, ratio(tokenTotal(v), tokenTotal(t.total))])),
    tokensOnCodeRewrittenLater: tokenTotal(t.reworkTokens),
    tokensOnCodeRewrittenLaterShare: t.reworkShare,
    levers: t.levers.map((l) => ({ key: l.key, formula: l.formula, upToTokens: tokenTotal(l.tokens), share: l.share })),
  },
};

writeFileSync(outFile, `${JSON.stringify(numbers, null, 2)}\n`);
console.log(`case-numbers -> ${path.relative(process.cwd(), outFile)}${t ? ` (tokens: ${numbers.aiTokens.scope})` : ' (sem tokens)'}`);
