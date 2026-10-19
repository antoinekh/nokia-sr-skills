/**
 * OpenCode plugin that exposes the nokia-sr skill.
 *
 * OpenCode V2 (2.0.4 and later) loads this file and calls setup(). Every object
 * passed to the skill transform is decoded against the host Skill.Info schema
 * { id, name, description?, path, content }, where `path` replaced `location` in
 * 2.0.4; an object the host rejects disables the whole plugin.
 *
 * No dependency on @opencode/plugin: plain JavaScript keeps the package
 * installable from git without a build or an install step.
 */
import fs from 'fs';
import path from 'path';
import { fileURLToPath } from 'url';

const skillsDir = path.resolve(path.dirname(fileURLToPath(import.meta.url)), '../../skills');

const parseSkillFile = (file) => {
  const raw = fs.readFileSync(file, 'utf8');
  const match = raw.match(/^---\r?\n([\s\S]*?)\r?\n---\r?\n?([\s\S]*)$/);
  if (!match) return { frontmatter: {}, content: raw };

  const frontmatter = {};
  for (const line of match[1].split(/\r?\n/)) {
    const field = line.match(/^([A-Za-z0-9_-]+):\s*(.*)$/);
    if (!field) continue;
    frontmatter[field[1]] = field[2].trim().replace(/^(["'])([\s\S]*)\1$/, '$2');
  }
  return { frontmatter, content: match[2] };
};

const readSkills = () => {
  if (!fs.existsSync(skillsDir)) return [];
  return fs
    .readdirSync(skillsDir, { withFileTypes: true })
    .filter((entry) => entry.isDirectory() && !entry.name.startsWith('.'))
    .map((entry) => path.join(skillsDir, entry.name, 'SKILL.md'))
    .filter((file) => fs.existsSync(file))
    .map((file) => {
      const { frontmatter, content } = parseSkillFile(file);
      const id = path.basename(path.dirname(file));
      return {
        id,
        name: frontmatter.name || id,
        ...(frontmatter.description ? { description: frontmatter.description } : {}),
        path: file,
        content,
      };
    });
};

export default {
  id: 'nokia-sr-skills',
  async setup(ctx) {
    // OpenCode V1 has no skill domain, and this plugin does not support V1.
    if (!ctx || !ctx.skill || typeof ctx.skill.transform !== 'function') return;

    const skills = readSkills();
    await ctx.skill.transform((draft) => {
      for (const skill of skills) {
        // One rejected object must not cost the other skills their registration.
        try {
          draft.add(skill);
        } catch (err) {
          console.error(`[nokia-sr-skills] skill "${skill.id}" rejected by the host:`, err);
        }
      }
    });
  },
};
