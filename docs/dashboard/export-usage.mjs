#!/usr/bin/env node
// Exportador opt-in de uso de tokens do Claude Code. Roda na máquina de cada dev.
//
// Lê as sessões do Claude Code deste projeto (~/.claude/projects/<pasta>/**/*.jsonl, inclusive
// as dos subagentes) e grava SÓ agregados por hora: branch, origem (Desktop ou VS Code), modelo,
// se foi subagente, tokens e número de respostas. Nunca exporta texto de prompt ou de resposta,
// caminho, nome de arquivo, diretório ou id de sessão.
//
//   DASHBOARD_DATA_KEY=<chave do time> node docs/dashboard/export-usage.mjs --login <github>
//       grava docs/dashboard/usage/<github>.enc.json, cifrado (AES-256-GCM) para ir no PR
//   node docs/dashboard/export-usage.mjs --login <github> --plain arquivo.json
//       grava sem cifra, para você conferir o que sairia (não versione esse arquivo)
//
// Opções: --project <pasta> (repetível; padrão: toda pasta de ~/.claude/projects que termine em
// "-sabai"), --out <arquivo>.
//
// O Claude Code grava uma linha por bloco de cada resposta, todas com o mesmo `usage`. Contamos
// cada resposta uma vez só (message.id + requestId); sem isso o total sai cerca de 2x maior.
import { readdirSync, readFileSync, writeFileSync, mkdirSync, statSync } from 'node:fs';
import { createCipheriv, randomBytes } from 'node:crypto';
import { homedir } from 'node:os';
import { fileURLToPath } from 'node:url';
import path from 'node:path';

const here = path.dirname(fileURLToPath(import.meta.url));
const args = process.argv.slice(2);
const fail = (msg) => { console.error(msg); process.exit(1); };
const opt = (name) => (args.includes(name) ? args[args.indexOf(name) + 1] : null);
const many = (name) => args.flatMap((a, i) => (a === name ? [args[i + 1]] : []));

const login = String(opt('--login') || '').replace(/^@/, '').toLowerCase();
if (!/^[a-z\d](?:[a-z\d-]{0,38})$/.test(login)) fail('Uso: node docs/dashboard/export-usage.mjs --login <seu-login-do-github> [--plain arquivo.json]');
const plain = opt('--plain');
const outFile = path.resolve(opt('--out') || path.join(here, 'usage', `${login}.enc.json`));

const root = path.join(homedir(), '.claude', 'projects');
const projects = many('--project').length
  ? many('--project').map((p) => path.resolve(p))
  : readdirSync(root).filter((d) => /-sabai$/.test(d)).map((d) => path.join(root, d));
if (!projects.length) fail(`Nenhuma pasta de sessões do Sabai em ${root}. Use --project <pasta>.`);

function* jsonlFiles(dir) {
  for (const entry of readdirSync(dir, { withFileTypes: true })) {
    const full = path.join(dir, entry.name);
    if (entry.isDirectory()) yield* jsonlFiles(full);
    else if (entry.name.endsWith('.jsonl')) yield full;
  }
}

const seen = new Set();
const buckets = new Map();
let responses = 0;
for (const dir of projects) {
  if (!statSync(dir, { throwIfNoEntry: false })?.isDirectory()) fail(`Pasta não encontrada: ${dir}`);
  for (const file of jsonlFiles(dir)) {
    const subagentFile = file.split(path.sep).includes('subagents');
    for (const line of readFileSync(file, 'utf8').split('\n')) {
      if (!line.includes('"usage"')) continue;
      let d;
      try { d = JSON.parse(line); } catch { continue; }
      const u = d?.message?.usage;
      if (d.type !== 'assistant' || !u || !d.timestamp) continue;
      const id = `${d.message.id}|${d.requestId}`;
      if (seen.has(id)) continue;
      seen.add(id);
      responses += 1;
      const row = {
        hour: d.timestamp.slice(0, 13),
        branch: String(d.gitBranch || '').slice(0, 120) || null,
        source: d.entrypoint === 'claude-vscode' ? 'vscode' : d.entrypoint === 'claude-desktop' ? 'desktop' : 'outro',
        model: String(d.message.model || 'desconhecido').slice(0, 60),
        subagent: Boolean(subagentFile || d.isSidechain),
      };
      const key = JSON.stringify(row);
      const b = buckets.get(key) || { ...row, input: 0, output: 0, cacheRead: 0, cacheWrite: 0, cacheWrite1h: 0, responses: 0 };
      b.input += u.input_tokens || 0;
      b.output += u.output_tokens || 0;
      b.cacheRead += u.cache_read_input_tokens || 0;
      b.cacheWrite += u.cache_creation_input_tokens || 0;
      // Parte da escrita de cache com validade de 1 h, que tem preço próprio (o resto é de 5 min).
      b.cacheWrite1h += u.cache_creation?.ephemeral_1h_input_tokens || 0;
      b.responses += 1;
      buckets.set(key, b);
    }
  }
}

const payload = {
  v: 1, login, exportedAt: new Date().toISOString(),
  buckets: [...buckets.values()].sort((a, b) => a.hour.localeCompare(b.hour)),
};
const total = payload.buckets.reduce((s, b) => s + b.input + b.output + b.cacheRead + b.cacheWrite, 0);

mkdirSync(path.dirname(plain ? path.resolve(plain) : outFile), { recursive: true });
if (plain) {
  writeFileSync(path.resolve(plain), JSON.stringify(payload, null, 1));
  console.log(`Sem cifra: ${responses} respostas, ${(total / 1e6).toFixed(1)} M tokens em ${payload.buckets.length} grupos -> ${plain}`);
} else {
  const key = Buffer.from(process.env.DASHBOARD_DATA_KEY || '', 'base64');
  if (key.length !== 32) fail('Defina DASHBOARD_DATA_KEY (32 bytes em base64, a chave do time). Para só conferir, use --plain.');
  const iv = randomBytes(12);
  const cipher = createCipheriv('aes-256-gcm', key, iv);
  const data = Buffer.concat([cipher.update(JSON.stringify(payload), 'utf8'), cipher.final()]);
  writeFileSync(outFile, JSON.stringify({ v: 1, alg: 'AES-256-GCM', iv: iv.toString('base64'), tag: cipher.getAuthTag().toString('base64'), data: data.toString('base64') }));
  console.log(`Cifrado: ${responses} respostas, ${(total / 1e6).toFixed(1)} M tokens -> ${path.relative(process.cwd(), outFile)}`);
}
