---
name: nokia-sr
description: "Nokia network operating systems (NOS): SR OS (SROS, TiMOS, MD-CLI, classic CLI, pySROS; 7750 SR, 7250 IXR, 7950 XRS) and SR Linux (SRL, sr_cli; 7220 IXR, 7250 IXR, 7730 SXR). Use for any task on them, even a task you think you know: answer a config or show question, write or review config, NETCONF or gNMI payloads and templates, read state, find the software release, fetch the YANG models, tell the two apart. Also the srpls language server."
---

# Nokia SR (SR OS & SR Linux)

Do the steps in order, and load only the reference you need. In every command, `<skill-dir>` is the absolute path of the directory that holds this `SKILL.md`.

## 1. Identify the NOS

Unless you know it, tell SR OS from SR Linux with `references/global/detecting-nos.md`: it decides the models, CLI and syntax. **If the signals are missing or conflict, ask the user which NOS it is, and wait for the answer.**

## 2. Answer from the YANG models of the device's release

**Answer every config or "how do I X" question, and write every filter or template, from the YANG models of the device's release.** Paths are case-sensitive and change between releases.

1. Get the release: ask the user, or read it from the device or config (`references/sros/version-detection.md`, `references/srlinux/version-detection.md`). If the user does not know it, show how to read it and wait. Use `latest` only if the user agrees.
2. Fetch the models: `"<skill-dir>/scripts/ensure-yang.sh" <sros|srlinux> <version>`, with SR OS `25.10.R4` (the revision is required), SR Linux `25.10.3`, or `latest`. It prints the release directory. When you choose the releases yourself (to compare releases), run `ensure-yang.sh --list <sros|srlinux>` first and prefer a cached revision of each MAJOR.MINOR. Give several versions in one call: they are fetched in parallel, one directory per line. Add `--no-index` when you only grep the `.yang` files. With gnmic 0.45.0 or newer (or Docker), that directory holds `paths.csv`: the full path, flag, type, default, enum values, features and status of each leaf. See `references/global/yang-models.md`.
3. Check: the answer is done when every path, keyword and enum value in it is in `paths.csv` (or the `.yang` files), and a path that is `deprecated` or `obsolete` in its `status` column is named as such in the answer. End with one line that names the release, what you checked, and what the models do not hold (such as a `show` command), for example `Checked against SR OS 25.10.R4 YANG: /configure/system/management-interface/configuration-mode`.

## References

| Need | Read |
|------|------|
| Search the models, `paths.csv` | `references/global/yang-models.md` |
| Choices and mandatory nodes; validate data offline (pyang, yanglint) | `references/global/yang-tooling.md` |
| srpls language server, VS Code extension | `references/global/language-server.md` |
| SR OS `info` / `info flat` / `info full-context` / `info json` | `references/sros/config-format.md` |
| SR OS NETCONF: configuration mode, quirks, md-compare | `references/sros/netconf.md` |
| SR OS MD-CLI: candidate modes, state, `show` keywords, commit | `references/sros/mdcli.md` |
| SR Linux config: braced, `set` flat, platform | `references/srlinux/config-format.md` |
| SR Linux gNMI, JSON-RPC, NETCONF, CLI | `references/srlinux/operate.md` |

## Before you act

- Before a commit, propose a diff: "Compare before you commit" in `references/sros/mdcli.md`, `references/sros/netconf.md` or `references/srlinux/operate.md`.
- Before an SR OS NETCONF edit: `references/sros/netconf.md`.
- Before you give config as commands to paste: "Full context" in `references/sros/config-format.md`, or "Flat" in `references/srlinux/config-format.md`.
