# SR OS MD-CLI

MD-CLI edits the candidate only in the `mixed` and `model-driven` configuration modes (see "Configuration mode" in `netconf.md`).

## Candidate modes (per session)

| Command | Candidate | Use when |
|---------|-----------|----------|
| `configure global` | Shared global candidate: concurrent editors (and NETCONF sessions) see each other's uncommitted changes | Coordinated single-operator work |
| `configure exclusive` | Locks the global candidate: no one else can enter `configure` | You must prevent concurrent edits |
| `configure private` | Private candidate, isolated until `commit`; conflicts detected at commit | Several operators edit different services in parallel |
| `configure read-only` | View only | Inspect the candidate without risk |

## Navigation and commit basics

- The mode is required: a bare `configure` fails with "Missing element - expected configuration mode". `exit all` returns to the root; in `configure private` with uncommitted changes, it asks to confirm that it discards them.
- `info` / `info flat` / `info full-context` / `info json` show the current context (see `config-format.md`). `pwc` prints the current context path.
- `compare` shows candidate vs running, `validate` checks the candidate without applying it, `discard` drops candidate changes. `compare` and `discard` act only on the current context and below: use `compare /configure` and `discard /configure` for the whole candidate.
- `logout` ends the session (use `exit all` to leave only the config context). Discard or commit candidate changes before logging out.

## Read state (operational data)

State is not a datastore: `info from` accepts only `candidate`, `running`, `baseline` or `intended`, and `info from state /state ...` fails with `MINOR: MGMT_CORE #2301: Invalid element value - 'from' expected keyword '(candidate|running|baseline|intended)'`. From operational mode (SR-SIM 26.3.R1), either:

- give the absolute path to `info`, from any context: `info /state router "Base" bgp statistics routes-per-family evpn`, or
- enter the context (`/state router "Base" bgp statistics routes-per-family evpn`), then run `info`.

The YANG models do not define `show` commands, so their keywords can differ from the YANG names: EVPN inclusive multicast routes are `show router bgp routes evpn incl-mcast` (26.3.R1), and `inclusive-mcast` fails with "Unknown element". Take each `show` keyword from the device: type `?` after the command to list the keywords, or ask the user to do it.

## Compare before you commit

Propose this to the user before every commit: `compare /configure` shows exactly what changes versus running, and `validate` checks that it applies. Commit only once the user confirms the diff.

- `commit` applies the candidate.
- `commit comment "text"` also attaches a comment to the rollback/log entry (over NETCONF, see "Commit with comment" in `netconf.md`).
- `commit confirmed [<minutes>]` applies, then rolls back after the timeout unless a second `commit` confirms it. Use it for remote changes that could cut your own management path.
