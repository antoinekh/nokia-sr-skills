# Changelog

## Unreleased

## v0.7.1 - 2026-11-30

### Added

- **Status column in `paths.csv`.** Each SR OS path shows its YANG status, `deprecated` or `obsolete`.

## v0.7.0 - 2026-11-30

### Added

- **Several releases in one call.** `ensure-yang.sh` fetches and indexes up to 4 releases in parallel.
- **`--no-index`.** It skips the `paths.csv` build: an SR OS release takes about 4 s instead of about 17 s.
- **`--list <nos>`.** It prints the cached releases.

## v0.6.0 - 2026-11-30

### Added

- **Path index.** `ensure-yang.sh` writes `paths.csv`, built with gnmic instead of pyang: SR OS in 9 to 18 s (pyang: 28 to 30 s), SR Linux in 2 to 4 s (pyang: 16 to 20 s).
- **Checked answers.** Every config answer names the release and what was checked against its YANG models.

### Changed

- **Broader trigger.** The skill loads for any SR OS or SR Linux task.
- **Fewer tokens.** `SKILL.md` is about 830 tokens instead of 1,280, and SR OS `operate.md` is split into `netconf.md` and `mdcli.md` (about 1,270 or 770 tokens instead of 2,290).
- **Ranked NOS detection.** The agent ranks the NOS signals and asks when they are missing or disagree.

### Fixed

- Corrected NOS detection signals for SR OS and SR Linux.
- SR OS config to paste uses `info full-context`, not `set`.
- SR Linux yanglint commands work on the interface models.

## v0.5.0 - 2026-10-19

### Added

- OpenCode plugin: `opencode plugin add github:antoinekh/nokia-sr-skills` installs the skill.
- `package.json` and `index.js` entrypoints for the OpenCode plugin installs.
- A CI test checks the OpenCode plugin payload.

## v0.4.1 - 2026-10-14

### Fixed

- SR OS MD-CLI: read a `/state` path with `info /state ...`; `info from state` is invalid.
- SR OS MD-CLI: list the `show` command keywords with `?`; they are not in the YANG models.

## v0.4.0 - 2026-10-09

### Added

- CI validates the `SKILL.md` frontmatter and the plugin manifests.
- Tests for download and extraction failures.
- README: how to use the skill in OpenCode and other Agent Skills harnesses.

### Changed

- `SKILL.md`: without a known version, Claude shows how to read it and uses `latest` only with the user's agreement.
- `SKILL.md`: removed a repeated warning.
- `ensure-yang.sh`: less duplicated code.
- `marketplace.json`: the plugin version is set only in `plugin.json`.
- CI: the workflow token is read-only.
- `ensure-yang.sh`: a comment explains why `latest` reads only the first page of tags.

### Fixed

- SR OS NETCONF `lock`: the `RPCError` comes from the AAA profile, not from mixed mode.
- SR OS NETCONF: sessions edit the shared global candidate, not a private one.
- SR OS configuration mode: a mode change applies at once, without a reboot.
- `language-server.md`: srpls works with any LSP editor, not only VS Code.
- SR Linux gNMI: pass `--encoding json_ietf` to gnmic.
- README layout: lists `yang-tooling.md`.
- Header directives: corrected the `# version=` and SR Linux `# platform=` rules.
- `SKILL.md` key reminder: the SR OS flat form valid from any context is `info full-context`, not `info flat`.
- Test suite: no end-to-end test can reach the network or the real cache.
- Test suite: the sandbox directories are removed on exit; each run left about 18 directories in `/tmp`.
- `ensure-yang.sh`: an interrupted download leaves no temp files in the cache.
- SR OS version detection: the MD-CLI saved config header is verified.
- SR OS MD-CLI: `configure` needs a mode, and the pre-commit check is `compare /configure`.
- SR OS config format: corrected the `info`, `info flat` and `info full-context` outputs.
- `yang-models.md`: the manual download commands create the target directory first.
- SR OS `md-compare` example: corrected the namespace and parameters; it exists from 22.7, not 22.0.
- `ensure-yang.sh`: an SR OS revision without a tag fails with a clear error.
- Skill commands call `ensure-yang.sh` by a path relative to the skill directory, not through `${CLAUDE_PLUGIN_ROOT}`.

## v0.3.0 - 2026-06-09

### Added

- CI: ShellCheck and the offline test suite run on every push and pull request.
- `ensure-yang.sh`: `-h`/`--help` handler.
- `ensure-yang.sh`: uses `GITHUB_TOKEN` / `GH_TOKEN` when set, which lifts the 60 requests/hour API limit, and retries failed downloads 3 times.
- This changelog, and a release checklist in the README.

### Fixed

- Test suite: a failure inside a subshell test now fails the suite.

## v0.2.1 - 2026-06-04

### Fixed

- Quote the SKILL.md `description` to fix invalid YAML frontmatter.

## v0.2.0 - 2026-06-04

- Initial release: `nokia-sr` skill - NOS detection (SR OS vs SR Linux), on-demand YANG models via `ensure-yang.sh`, per-NOS version detection, config formats, NETCONF / MD-CLI / gNMI operations, and srpls language server pointers.
