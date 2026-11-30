# Changelog

## Unreleased

### Added

- `ensure-yang.sh`: when `pyang` is installed, it writes `paths.csv` in the release directory, once per release: one line per leaf of the native models (SR OS `nokia-conf` and `nokia-state`, SR Linux `srl_nokia`), as `path,flag,type,default`, with the list keys in the path and no module prefixes. `flag` is `rw` (config), `ro` (state) or `tools` (SR Linux tools leaves, whose paths reuse config roots such as `/system`). For SR Linux, the script indexes a copy of the models without `if-feature`, because pyang turns every feature on and so drops the nodes under `not <feature>` (for example `/system/sflow`). A grep on the `.yang` files finds a leaf but not its parents, so the agent had to rebuild the path by hand. Without pyang, or when pyang fails, the script still returns the models, writes a message on stderr and writes no index. Checked with the script on SR OS 22.10.R1 and 26.3.R1 (one line for each `leaf` and `leaf-list` statement, 86,262 and 95,790 lines) and SR Linux 25.10.3 and 26.3.1 (13,365 and 13,986 lines; every native leaf name is in the index, except in groupings that no module uses); no path repeats and no path keeps a module prefix.

### Changed

- `SKILL.md` step 2: the YANG check now has a done-state (every path, keyword and enum value in the answer is found in the pinned models), and the answer ends with one line that names the release and what was checked, or what the models do not hold.
- `SKILL.md`: the introduction that repeated the description is gone. "Key reminders" is now "Before you act": short pointers to the rules in the references, not copies of them; the version and NOS rules stay only in steps 1 and 2.
- `SKILL.md`, `detecting-nos.md` and SR OS `operate.md` state the rule to follow first ("answer from the YANG models of the device's release", "ask the user ... and wait", "take each `show` keyword from the device") in place of "do not answer from memory" and "do not guess".
- `plugin.json`, `marketplace.json` and `package.json` share one description.
- `SKILL.md` description: the skill now loads for any SR OS or SR Linux task, not only when the agent thinks it must look something up, so the "never answer from memory" rule reaches it. It also names config and template authoring, and the tokens that identify each NOS (TiMOS, MD-CLI, sr_cli, pySROS, platforms).

## v0.5.0 - 2026-10-19

### Added

- OpenCode: `.opencode/plugins/nokia-sr.js` registers the skill through the plugin API, so `opencode plugin add github:antoinekh/nokia-sr-skills` installs it on OpenCode 2.0.4 and later. The README documents the install.
- `package.json` and `index.js`: entrypoints for npm, git and directory-form OpenCode plugin installs.
- `tests/test_opencode_plugin.mjs` checks the registered payload against the OpenCode `Skill.Info` contract; CI runs it.

## v0.4.1 - 2026-10-14

### Fixed

- SR OS MD-CLI: `info from state` is invalid (`from` accepts only `candidate`, `running`, `baseline` or `intended`); `operate.md` now shows how to read a `/state` path with `info /state ...` or by entering the context. `show` command keywords are not in the YANG models (for example `incl-mcast`, not `inclusive-mcast`), so the doc says to list them with `?` instead of guessing. Checked on an SR-SIM 26.3.R1 node.

## v0.4.0 - 2026-10-09

### Added

- CI: `skills-ref validate` checks the SKILL.md frontmatter against the Agent Skills spec (it catches the invalid YAML fixed in v0.2.1), and `claude plugin validate --strict` checks `plugin.json` and `marketplace.json`.
- Tests for a tar failure, a tarball without `.yang` files, an unreachable tags API, and a tags list without a matching version.
- README: how to use the skill in OpenCode and other Agent Skills harnesses.

### Changed

- `SKILL.md`: when the user does not know the version, Claude shows how to read it and waits; it uses `latest` only with the user's agreement and names the release it checked.
- `SKILL.md`: removed a sentence that repeated the case-sensitive / version-dependent warning; the "ask for the version, never answer from memory" rule stays in Step 2 and in the key reminders on purpose.
- `ensure-yang.sh`: the error-file trimming is one helper instead of two copies, and `set_repo` runs once instead of twice.
- `marketplace.json`: the plugin entry no longer repeats `version` and `author`; Claude Code takes them from `plugin.json`, so the version is set in one place only.
- CI: the workflow token is read-only (`permissions: contents: read`).
- `ensure-yang.sh`: a comment records why `latest` reads only the first page of tags (GitHub lists the newest version first).

### Fixed

- SR OS NETCONF `lock`: the `RPCError` comes from the AAA profile (`netconf base-op-authorization lock`), not from mixed mode; on 26.3.R1 the text is "Operation is not authorized under the profile config (base-op-authorization)". Checked on an SR-SIM 26.3.R1 node.
- SR OS NETCONF: sessions edit the shared global candidate, not a private one; a `<commit>` from one session also commits the uncommitted changes of the others. A candidate `<lock>` blocks the edits of other sessions. Checked on an SR-SIM 26.3.R1 node.
- SR OS configuration mode: a change applies at once without a reboot, including `classic` to `model-driven` directly; in `classic` mode the NETCONF server does not advertise `:candidate`; `show system information` and the `configuration-oper-mode` state leaf show the mode. Checked on an SR-SIM 26.3.R1 node.
- `language-server.md`: no longer says that srpls cannot run without VS Code; it works with any LSP editor, and `vscode-sr` only installs and runs it for VS Code.
- SR Linux gNMI: gnmic's default encoding is `json`, not `json_ietf`; the doc now says to pass `--encoding json_ietf`.
- README layout: lists `yang-tooling.md`.
- Header directives, checked against the srpls source: `# version=` must be on line 1; SR Linux `# platform=` is read in the first 5 lines and accepts the full or short name (`7220-ixr-d3l` or `ixr-d3l`); an unknown platform falls back to `7220-IXR-D2L`; srpls reads no platform directive for SR OS.
- `SKILL.md` key reminder: the SR OS flat form that is valid input from any context is `info full-context`, not `info flat`.
- Test suite: every end-to-end test runs in a sandbox with stubbed `curl`/`tar`, so no test can reach the network or the real cache, even after a regression.
- Test suite: the sandbox directories are removed on exit; each run left about 18 directories in `/tmp`.
- `ensure-yang.sh`: an interrupted download (Ctrl-C, kill) no longer leaves the partial tarball and temp directory in the cache.
- SR OS version detection: the header of an MD-CLI saved config is now shown as checked on an SR-SIM 26.3.R1 node, in place of a "verify it yourself" note.
- SR OS MD-CLI: `configure` needs a mode (a bare `configure` fails); `compare` and `discard` act only on the current context, so the pre-commit check is now `compare /configure`. Checked on an SR-SIM 26.3.R1 node.
- SR OS config format: MD-CLI `info` prints one leaf per line; `info flat` paths are relative to the current context; `info full-context` gives the absolute `/configure ...` lines that are valid input from any context. Checked on an SR-SIM 26.3.R1 node.
- `yang-models.md`: the manual download commands create the target directory first; `tar -C` failed on a missing directory.
- SR OS `md-compare` example: the action lives in the `nokia-oper-global` namespace under `global-operations` and takes `source`, `destination` and `format md-cli` for a readable diff; the old `conf` namespace shape fails with "Unknown namespace". It exists from 22.7, not 22.0. Checked on an SR-SIM 26.3.R1 node.
- `ensure-yang.sh`: an SR OS revision without a tag (for example `22.10.R10`) now fails with a clear error. It no longer falls back to the `sros_<maj>.<min>` branch, which holds the newest revision and was cached under the requested one.
- Skill commands call `ensure-yang.sh` by a path relative to the skill directory (Agent Skills convention), not through `${CLAUDE_PLUGIN_ROOT}`: Claude Code substitutes that variable only in `SKILL.md`, so the commands in the reference files failed, and other harnesses such as OpenCode never substitute it.

## v0.3.0 - 2026-06-09

### Added

- CI workflow (GitHub Actions): ShellCheck and the offline test suite run on every push and pull request.
- `ensure-yang.sh`: `-h`/`--help` handler backed by a single `usage()` function, also printed on the missing-argument error path.
- `ensure-yang.sh`: `GITHUB_TOKEN` / `GH_TOKEN` are sent as an Authorization header when set, lifting the unauthenticated api.github.com rate limit (60 requests/hour per IP); transient download failures are retried (`curl --retry 3`).
- This changelog, and a release checklist in the README (the plugin version lives in both `plugin.json` and `marketplace.json`).

### Fixed

- Test suite: failures inside subshell tests were not counted, so the suite could print `FAIL` lines yet still exit 0 ("all tests passed"). Failures are now tracked in a file so they propagate from subshells.

## v0.2.1 - 2026-06-04

### Fixed

- Quote the SKILL.md `description` to fix invalid YAML frontmatter.

## v0.2.0 - 2026-06-04

- Initial release: `nokia-sr` skill - NOS detection (SR OS vs SR Linux), on-demand YANG models via `ensure-yang.sh`, per-NOS version detection, config formats, NETCONF / MD-CLI / gNMI operations, and srpls language server pointers.
