# SR OS NETCONF

SR OS deviates from textbook NETCONF in ways that fail silently if ignored.

## Configuration mode (device-wide)

This system-wide setting decides whether NETCONF and MD-CLI can edit the candidate. It is distinct from the per-session MD-CLI candidate modes (see `mdcli.md`).

| Mode | Who can configure | NETCONF / MD-CLI candidate |
|------|-------------------|----------------------------|
| `classic` | Classic CLI only | Not available: the NETCONF server does not advertise `:candidate` |
| `mixed` | Classic CLI **and** MD-CLI / NETCONF | Available, next to classic |
| `model-driven` | MD-CLI / NETCONF / gNMI only | Full candidate workflow |

The leaf is `configure system management-interface configuration-mode`. A change applies at once, without a reboot, in any direction (`model-driven` to `mixed` to `classic`, and `classic` directly back to `model-driven`), each in seconds (checked on SR-SIM 26.3.R1; the log shows "configuration mode change ... was initiated", then "has completed").

**Detect it:**

- MD-CLI: from `configure system management-interface`, run `info` and read the `configuration-mode` line.
- Any CLI: `show system information | match Mode` prints `Configuration Mode Cfg` and `Configuration Mode Oper`.
- Saved config: `grep -n 'configuration-mode' <file>`.
- NETCONF: `<get-config>` that leaf; check its path in the pinned models (`grep -rn 'configuration-mode' "$YANG/YANG/nokia-combined/nokia-conf.yang"`, see `../global/yang-models.md`). The operational mode is the state leaf `/nokia-state:state/system/management-interface/configuration-oper-mode` (26.3.R1).
- Prompt (interactive only, not proof): model-driven MD-CLI shows a `[/...]` context line above `A:admin@node#`; classic CLI shows `A:node#` (`*A:node#` with unsaved changes) with no context line. In `mixed` and `classic` modes, a new SSH session starts in the classic CLI.

In `classic` mode, NETCONF candidate edits do not work: switch the box to `mixed` or `model-driven` (no reboot), or use the classic CLI.

## Quirks

- **`<default-operation>` is ignored** in `<edit-config>`. Set `nc:operation` explicitly on the `<configure>` root or on the element that changes.
- **Operation placement matters.** Put `nc:operation="replace"` on the smallest container or leaf that must change, never on a shared parent that holds entries of other services, or you wipe the siblings. Full-subtree replace:

  ```xml
  <configure
    xmlns="urn:nokia.com:sros:ns:yang:sr:conf"
    xmlns:nc="urn:ietf:params:xml:ns:netconf:base:1.0"
    nc:operation="replace">
    <!-- subtree -->
  </configure>
  ```

- **Error options:** `stop-on-error` and `rollback-on-error` both roll back fully. `continue-on-error` is NOT supported and raises an RPC error.
- **`lock` authorization:** `<lock>` / `<unlock>` on the `candidate` need `netconf base-op-authorization lock true` in the user's AAA profile, in any configuration mode. Without it they fail with `MINOR: MGMT_CORE #2102: Unsupported operation - Operation is not authorized under the profile config (base-op-authorization)` (26.3.R1). The start of the text differs between releases: match on `not authorized under the profile config (base-op-authorization)`, warn, and continue without the lock (the edit then shares the global candidate, see below).
- **Commit with comment** needs the capability `urn:nokia.com:sros:ns:yang:sr:ietf-netconf-augments`. Check `server_capabilities` first, then send:

  ```xml
  <commit xmlns="urn:ietf:params:xml:ns:netconf:base:1.0">
    <comment>your comment here</comment>
  </commit>
  ```

## Shared candidate

NETCONF sessions edit the shared global candidate, like MD-CLI `configure global`: an uncommitted change of one NETCONF session is visible to every other NETCONF session and to `configure global` (not to `configure private`), and a `<commit>` from any session commits it too. To keep two automations apart, take `<lock>` on the candidate: while one session holds it, an edit from another session fails with "Global datastore access unavailable - NETCONF has exclusive lock on configuration" (SR-SIM 26.3.R1).

## Compare before you commit: md-compare (SR OS 22.7 and later)

Propose a diff to the user before every `<commit>`. The YANG action `md-compare` of `nokia-oper-global` diffs candidate vs running:

```xml
<action xmlns="urn:ietf:params:xml:ns:yang:1">
  <global-operations xmlns="urn:nokia.com:sros:ns:yang:sr:oper-global">
    <md-compare>
      <source><candidate/></source>
      <destination><running/></destination>
      <format>md-cli</format>
    </md-compare>
  </global-operations>
</action>
```

The diff is in `<results><md-compare-output>` of the reply. `<format>` defaults to `xml`; `md-cli` gives the same `+`/`-` diff as MD-CLI `compare`. The optional `<path>` input limits the diff to a subtree; check its shape in the pinned `nokia-oper-global.yang`, because it changed between releases. Before 22.7, run `compare /configure` in MD-CLI instead.

Nokia SR OS NETCONF guide: <https://documentation.nokia.com/sr/> (System Management > NETCONF).
