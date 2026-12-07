#!/usr/bin/env node
// Cria labels, milestones e issues do plan.json no GitHub, usando o gh CLI.
// Rode de dentro do repositório clonado.
//
//   node docs/dashboard/seed.mjs            mostra o que seria criado (não altera nada)
//   node docs/dashboard/seed.mjs --apply    cria de verdade (pula o que já existe)
import { execFileSync } from 'node:child_process';
import { readFileSync } from 'node:fs';
import { fileURLToPath } from 'node:url';
import path from 'node:path';

const here = path.dirname(fileURLToPath(import.meta.url));
const plan = JSON.parse(readFileSync(path.join(here, 'plan.json'), 'utf8'));
const apply = process.argv.includes('--apply');
const gh = (...args) => execFileSync('gh', args, { encoding: 'utf8' });
const team = Object.fromEntries(plan.team.map((t) => [t.key, t]));

const labels = [
  ...Object.entries(plan.epics).map(([code, e]) => ({ name: code, color: e.color, description: e.name })),
  { name: 'P0', color: 'BF393E', description: 'Essencial para a demo' },
  { name: 'P1', color: '79531C', description: 'Importante, entra se der tempo' },
  { name: 'blocked', color: 'B60205', description: 'Bloqueada: comente o motivo e quem resolve' },
  { name: 'doing', color: 'FBCA04', description: 'Em andamento (opcional: a branch já marca isso sozinha)' },
];

function bodyOf(issue) {
  if (issue.code === 'KICK-01') {
    return plan.kickoff.map((g) => `### ${g.title}\n${g.items.map((i) => `- [ ] ${i}`).join('\n')}`).join('\n\n');
  }
  const owner = team[issue.owner];
  const days = issue.days[0] === issue.days[1] ? `D${issue.days[0]}` : `D${issue.days[0]}–D${issue.days[1]}`;
  return [
    `**User story:** ${issue.story}`,
    `**Owner:** ${owner.label} (${owner.role}) · **Dias:** ${days} · **Prioridade:** ${issue.priority}`,
    `**Figma:** _cole aqui o link do frame_`,
    '',
    '### Aceite',
    ...issue.acceptance.map((a) => `- [ ] ${a}`),
    '',
    `Branch: \`feature/${issue.code}-descricao-curta\` · no PR: \`Closes #<número desta issue>\``,
  ].join('\n');
}

let existing = { labels: new Set(), milestones: new Set(), codes: new Set() };
if (apply) {
  existing.labels = new Set(JSON.parse(gh('label', 'list', '--limit', '200', '--json', 'name')).map((l) => l.name));
  existing.milestones = new Set(JSON.parse(gh('api', 'repos/{owner}/{repo}/milestones?state=all&per_page=100')).map((m) => m.title));
  existing.codes = new Set(
    JSON.parse(gh('issue', 'list', '--state', 'all', '--limit', '500', '--json', 'title'))
      .map((i) => (i.title.match(/^\[([A-Z]+-\d+)\]/) || [])[1]).filter(Boolean),
  );
}

let created = 0;
const step = (what, exists, run) => {
  if (exists) return console.log(`  já existe   ${what}`);
  console.log(`  ${apply ? 'criando  ' : 'criaria  '}   ${what}`);
  if (apply) { run(); created++; }
};

console.log('Labels');
for (const l of labels) {
  step(l.name, existing.labels.has(l.name), () => gh('label', 'create', l.name, '--color', l.color, '--description', l.description));
}

console.log('Milestones');
for (const m of plan.milestones) {
  step(`${m.title} (até ${m.due})`, existing.milestones.has(m.title), () =>
    gh('api', 'repos/{owner}/{repo}/milestones', '-f', `title=${m.title}`, '-f', `description=${m.description}`, '-f', `due_on=${m.due}T12:00:00Z`));
}

console.log('Issues');
for (const issue of plan.issues) {
  const title = `[${issue.code}] ${issue.title}`;
  const assignee = team[issue.owner]?.github;
  const args = ['issue', 'create', '--title', title, '--body', bodyOf(issue),
    '--label', `${issue.epic},${issue.priority}`, '--milestone', issue.milestone];
  if (assignee) args.push('--assignee', assignee);
  step(`${title}${assignee ? ` → @${assignee}` : ' → sem responsável (preencha github no plan.json)'}`,
    existing.codes.has(issue.code), () => gh(...args));
}

console.log(apply ? `\nPronto: ${created} itens criados.` : '\nSimulação. Para criar de verdade: node docs/dashboard/seed.mjs --apply');
