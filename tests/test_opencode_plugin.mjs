// Plain-node test for the OpenCode plugin. No framework, no network: it imports
// the plugin, feeds it a stub skill transform, and checks the payload against
// the OpenCode 2.0.4+ Skill.Info contract. Run: node tests/test_opencode_plugin.mjs
import fs from 'fs';
import os from 'os';
import path from 'path';
import { fileURLToPath, pathToFileURL } from 'url';

const repoRoot = path.resolve(path.dirname(fileURLToPath(import.meta.url)), '..');
const pluginPath = path.join(repoRoot, '.opencode', 'plugins', 'nokia-sr.js');
const skillsDir = path.join(repoRoot, 'skills');
const mod = await import(pathToFileURL(pluginPath).href);

const failures = [];
const failOn = (message) => failures.push(message);

// OpenCode hands the plugin a context whose transform receives an editor;
// this stub records every registered object and nothing else.
const stubContext = (add) => ({
  skill: {
    transform: async (fn) => {
      await fn({ list: () => [], get: () => undefined, add, update: () => {}, remove: () => {} });
    },
  },
});

const registered = [];
await mod.default.setup(stubContext((skill) => registered.push(skill)));

const expectedIds = fs
  .readdirSync(skillsDir, { withFileTypes: true })
  .filter((entry) => entry.isDirectory() && !entry.name.startsWith('.'))
  .map((entry) => entry.name)
  .filter((id) => fs.existsSync(path.join(skillsDir, id, 'SKILL.md')))
  .sort();

if (expectedIds.length === 0) failOn('no skills/<name>/SKILL.md found to register');
if (registered.map((skill) => skill.id).sort().join() !== expectedIds.join()) {
  failOn(`registered ids ${registered.map((skill) => skill.id).sort().join() || '(none)'} do not match skills/ ${expectedIds.join()}`);
}

for (const skill of registered) {
  if (skill.path !== path.join(skillsDir, skill.id, 'SKILL.md') || !fs.existsSync(skill.path)) {
    failOn(`skill "${skill.id}": expected an existing absolute "path", got ${JSON.stringify(skill.path)}`);
  }
  if ('location' in skill) failOn(`skill "${skill.id}": the pre-2.0.4 field "location" must not be sent`);
  if (!skill.name) failOn(`skill "${skill.id}": "name" is empty`);
  if (!skill.description) failOn(`skill "${skill.id}": "description" is empty, the host would hide the skill`);
  if (/^["']|["']$/.test(skill.description ?? '')) {
    failOn(`skill "${skill.id}": "description" kept its surrounding quotes: ${JSON.stringify(skill.description)}`);
  }
  if (!skill.content?.trim()) failOn(`skill "${skill.id}": "content" is empty`);
  if (skill.content?.startsWith('---')) failOn(`skill "${skill.id}": "content" still carries the frontmatter block`);
}

// Two fixture skills exercise the loop: the first add() throws the way the host
// does on a schema mismatch, and the second must still register.
const fixtures = fs.mkdtempSync(path.join(os.tmpdir(), 'nokia-sr-opencode-'));
try {
  const plugin = path.join(fixtures, '.opencode', 'plugins', 'nokia-sr.js');
  fs.mkdirSync(path.dirname(plugin), { recursive: true });
  fs.copyFileSync(pluginPath, plugin);
  fs.mkdirSync(path.join(fixtures, 'skills', 'aaa'), { recursive: true });
  fs.mkdirSync(path.join(fixtures, 'skills', 'bbb'), { recursive: true });
  fs.writeFileSync(path.join(fixtures, 'skills', 'aaa', 'SKILL.md'), '---\nname: aaa\ndescription: "first"\n---\n\n# a\n');
  fs.writeFileSync(path.join(fixtures, 'skills', 'bbb', 'SKILL.md'), '---\nname: bbb\ndescription: "second"\n---\n\n# b\n');

  const fixtureMod = await import(pathToFileURL(plugin).href);
  const survived = [];
  await fixtureMod.default.setup(
    stubContext((skill) => {
      if (skill.id === 'aaa') throw new Error('simulated decode failure');
      survived.push(skill.id);
    }),
  );
  if (survived.join() !== 'bbb') failOn(`expected "bbb" to survive a rejected "aaa", got ${JSON.stringify(survived)}`);
} finally {
  fs.rmSync(fixtures, { recursive: true, force: true });
}

// OpenCode V1 passes a context without the skill domain; the plugin must ignore it.
let threw = null;
try {
  await mod.default.setup({});
} catch (err) {
  threw = err;
}
if (threw) failOn(`setup() must ignore a V1 context, but it threw: ${threw.message}`);

if (failures.length > 0) {
  for (const failure of failures) console.error(`FAIL - ${failure}`);
  process.exit(1);
}

console.log(`ok - OpenCode plugin registers ${registered.length} skill(s) and survives a rejected registration`);
