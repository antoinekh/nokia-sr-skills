# nokia-sr-skills

A skill plugin for Claude Code and OpenCode that teaches the agent how to inspect and operate Nokia's two SR network operating systems - **SR OS** (SROS) and **SR Linux** (SRL): telling the two apart, fetching the right YANG models on demand, reading the software version, understanding each NOS's config formats, and applying NETCONF / MD-CLI / gNMI behaviors. It also points to Nokia's `srpls` language server.

## Install

### Claude Code

```
/plugin marketplace add antoinekh/nokia-sr-skills
/plugin install nokia-sr-skills@antoinekh
```

### OpenCode

OpenCode 2.0.4 and later installs the plugin itself and registers the skill through its plugin API:

```
opencode plugin add github:antoinekh/nokia-sr-skills
```

### Other Agent Skills harnesses

Harnesses that read the [Agent Skills](https://agentskills.io) layout install neither manifest. Link the skill folder into a skill directory they scan, for example `~/.agents/skills`:

```
mkdir -p ~/.agents/skills
ln -s "$PWD/skills/nokia-sr" ~/.agents/skills/nokia-sr
```

## What it does

- **NOS detection** - tell SR OS from SR Linux (file, config, live device); ask the user when unsure.
- **On-demand YANG models** - `ensure-yang.sh [--no-index] <nos> <version>...` checks a dedicated local cache (`~/.cache/nokia-sr/yang/<nos>/<version>`) and downloads the matching release tarball - the same source and repos the [srpls](https://github.com/srl-labs/srpls) language server uses - only if missing. SR OS from [nokia/7x50_YangModels](https://github.com/nokia/7x50_YangModels), SR Linux from [nokia/srlinux-yang-models](https://github.com/nokia/srlinux-yang-models). With [gnmic](https://gnmic.openconfig.net) 0.45.0 or newer (or Docker) and python3, it also writes `paths.csv`: one line per config and state leaf with its full path, type, default, enum values, features and SR OS status (`deprecated`, `obsolete`), so the agent finds a path with one grep. Several versions in one call are fetched in parallel (up to 4 at a time), `--no-index` skips `paths.csv` when the agent only greps the `.yang` files, and `--list <nos>` prints the cached releases.
- **Version detection** - per NOS, from a live device or a config file.
- **Config formats** - SR OS `info` / `info flat` / `info full-context` / `info json`; SR Linux braced vs `set` flat, JSON, platform-aware interfaces.
- **Operations** - SR OS NETCONF / MD-CLI quirks; SR Linux gNMI / JSON-RPC / NETCONF / CLI.
- **Language server** - pointers to `srpls` and the `vscode-sr` extension.

## Configuration

| Environment variable | Default | Purpose |
|----------------------|---------|---------|
| `NOKIA_SR_YANG_DIR` | `${XDG_CACHE_HOME:-~/.cache}/nokia-sr/yang` | Override the directory where YANG releases are cached and looked up. |
| `GITHUB_TOKEN` / `GH_TOKEN` | unset | Sent as an Authorization header on GitHub API requests; lifts the unauthenticated rate limit (60 requests/hour per IP). |

## Layout

```
skills/nokia-sr/
  SKILL.md
  scripts/ensure-yang.sh
  references/
    global/{detecting-nos,yang-models,yang-tooling,language-server}.md
    sros/{version-detection,config-format,operate}.md
    srlinux/{version-detection,config-format,operate}.md
.claude-plugin/                 Claude Code marketplace and plugin manifests
.opencode/plugins/nokia-sr.js   OpenCode plugin that registers the skill
index.js                        Entrypoint for directory-form OpenCode installs
package.json                    Entrypoint metadata for npm and git OpenCode installs
tests/
  test_ensure_yang.sh
  test_opencode_plugin.mjs
```

## Tests

```
bash tests/test_ensure_yang.sh
node tests/test_opencode_plugin.mjs
```

CI runs ShellCheck, both suites, the Agent Skills validator (`skills-ref validate`) and `claude plugin validate --strict` on every push and pull request.

## Releasing

1. Bump `version` in `.claude-plugin/plugin.json` and `package.json` (the marketplace entry takes its version from `plugin.json`).
2. Move the `## Unreleased` entries of `CHANGELOG.md` into a new `## vX.Y.Z - <date>` block.
3. Commit and tag `vX.Y.Z`.

## Attribution

YANG models are downloaded from Nokia's public [7x50_YangModels](https://github.com/nokia/7x50_YangModels) and [srlinux-yang-models](https://github.com/nokia/srlinux-yang-models) repositories and are subject to Nokia's license. This plugin does not redistribute them.

## License

MIT
