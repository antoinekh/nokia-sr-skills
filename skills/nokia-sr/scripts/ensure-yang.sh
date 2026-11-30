#!/bin/bash
# ensure-yang.sh - make Nokia SR YANG models available locally.
# Run with --help (or see usage() below) for arguments, environment, and sources.
#
# Downloads the matching release as a GitHub tarball - the same source the
# srpls language server / vscode-sr extension use - and caches it locally.
# Prints each local YANG release directory on stdout (grep it recursively).
# With gnmic 0.45.0 or newer (or Docker) and python3, also writes <release dir>/paths.csv.

GITHUB_API="https://api.github.com/repos"
# Bump when the content of paths.csv changes, so an index built by an older script is built again.
INDEX_FORMAT=3
# The index is checked with this gnmic release: it runs through Docker, and an older gnmic binary is not used.
GNMIC_IMAGE="ghcr.io/openconfig/gnmic:0.45.0"
# An SR OS index build holds about 1.2 GiB in gnmic, so only a few releases run at a time.
MAX_JOBS=4
CURL_OPTS=(-fsSL --retry 3 -H "Accept: application/vnd.github+json" -A "nokia-sr-skill")
# Unauthenticated api.github.com allows only 60 requests/hour per IP; a token lifts that.
if [[ -n ${GITHUB_TOKEN:-${GH_TOKEN:-}} ]]; then
  CURL_OPTS+=(-H "Authorization: Bearer ${GITHUB_TOKEN:-$GH_TOKEN}")
fi

usage() {
  cat << 'EOF'
Usage: ensure-yang.sh [--no-index] <nos> <version>...
       ensure-yang.sh --list <nos>

Make Nokia SR YANG models available locally: check the cache and download the
matching GitHub release tarball only if missing. Prints the local YANG release
directory on stdout (grep it recursively), one line per release, in argument order.
With several versions, up to 4 releases are fetched and indexed at the same time.

With gnmic 0.45.0 or newer (or Docker) and python3, it also writes
<release dir>/paths.csv once per release: one line per leaf, and per container with no leaf below it
(type container), as path,flag,type,default,enum,if-feature,status; flag is rw
(config), ro (state) or tools (SR Linux tools); status is deprecated or obsolete
(SR OS only), empty when current, e.g.
  /configure/system/management-interface/configuration-mode,rw,enumeration,,classic|mixed|model-driven,,
  /configure/system/bluetooth/passkey,rw,string,123456,,,obsolete

Arguments:
  nos      sros | srlinux
  version  sros:    MAJOR.MINOR.Rn        e.g. 25.10.R4 (a revision is required)
           srlinux: [v]MAJOR.MINOR.PATCH  e.g. 25.10.3 or v25.10.3
           either:  latest                resolve the newest release from GitHub

Options:
  --no-index  Do not build paths.csv: for a grep on the .yang files only. A release
              takes about 4 s instead of up to 20 s. An existing paths.csv is kept.
  --list      Print the version of each release in the cache, oldest first, and exit.
              Downloads nothing.
  -h, --help  Show this help and exit.

Environment:
  NOKIA_SR_YANG_DIR       Cache directory (default: ${XDG_CACHE_HOME:-~/.cache}/nokia-sr/yang).
  GITHUB_TOKEN / GH_TOKEN GitHub token sent as an Authorization header; lifts the
                          unauthenticated api.github.com rate limit (60 requests/hour per IP).

Sources:
  sros    -> github.com/nokia/7x50_YangModels      tag sros_<mm>.r<n>
  srlinux -> github.com/nokia/srlinux-yang-models  tag v<maj>.<min>.<patch>

Exit status:
  0  every release is available
  1  a release could not be fetched; the directories of the others are still printed
  2  bad arguments; nothing is fetched

Examples:
  ensure-yang.sh sros 25.10.R4
  ensure-yang.sh srlinux 25.10.3
  ensure-yang.sh sros latest
  ensure-yang.sh --no-index sros 22.10.R1 24.10.R1 latest
  ensure-yang.sh --list sros
EOF
}

# set_repo <nos> -> sets REPO. Returns 2 for an unknown nos.
set_repo() {
  case $1 in
    sros)    REPO="nokia/7x50_YangModels" ;;
    srlinux) REPO="nokia/srlinux-yang-models" ;;
    *)       return 2 ;;
  esac
}

# normalize_version <nos> <version>
# Sets: CANON_VER (canonical version used for the cache dir),
#       REF (the release tag). Returns 1 on bad version, 2 on bad nos.
# A concrete version is required here - 'latest' is resolved earlier, in main.
normalize_version() {
  local nos=$1
  local raw=${2,,}
  # Trim surrounding whitespace so copy-pasted values (e.g. " 25.10.R4 ") still parse.
  raw=${raw#"${raw%%[![:space:]]*}"}
  raw=${raw%"${raw##*[![:space:]]}"}
  case $nos in
    sros)
      # Only the revision tag holds that exact release: the sros_<mm> branch
      # follows the newest revision, so it is never a fallback.
      if [[ $raw =~ ^([0-9]+\.[0-9]+)\.r([0-9]+)$ ]]; then
        local mm=${BASH_REMATCH[1]} rev=${BASH_REMATCH[2]}
        CANON_VER="${mm}.R${rev}"
        REF="sros_${mm}.r${rev}"
        return 0
      fi
      return 1
      ;;
    srlinux)
      if [[ $raw =~ ^v?([0-9]+\.[0-9]+\.[0-9]+)$ ]]; then
        CANON_VER="${BASH_REMATCH[1]}"
        REF="v${CANON_VER}"  # yang files live only on the version tag, not main
        return 0
      fi
      return 1
      ;;
    *)
      return 2
      ;;
  esac
}

# resolve_latest <nos> -> echoes the newest concrete version (REPO must be set).
# Reads the GitHub tags API and picks the highest version with `sort -V`.
# Returns 1 if the API is unreachable or no matching tag is found.
resolve_latest() {
  local nos=$1 names ver=""
  # One page is enough: GitHub lists tags newest version first (observed, not documented).
  names=$(curl "${CURL_OPTS[@]}" "$GITHUB_API/$REPO/tags?per_page=100" 2>/dev/null) || true
  [[ -z $names ]] && return 1
  local tags
  tags=$(printf '%s' "$names" | grep -oE '"name": *"[^"]*"' | sed -E 's/.*"([^"]*)"$/\1/') || true
  case $nos in
    sros)    ver=$(printf '%s\n' "$tags" | grep -E '^sros_[0-9]+\.[0-9]+\.r[0-9]+$' | sed 's/^sros_//' | sort -V | tail -1) || true ;;
    srlinux) ver=$(printf '%s\n' "$tags" | grep -E '^v[0-9]+\.[0-9]+\.[0-9]+$'      | sed 's/^v//'      | sort -V | tail -1) || true ;;
  esac
  [[ -z $ver ]] && return 1
  printf '%s\n' "$ver"
}

# resolve_cache_dir -> sets CACHE_DIR (a dedicated cache, distinct from ~/.srpls).
resolve_cache_dir() {
  if [[ -n ${NOKIA_SR_YANG_DIR:-} ]]; then
    CACHE_DIR=$NOKIA_SR_YANG_DIR
  else
    CACHE_DIR="${XDG_CACHE_HOME:-$HOME/.cache}/nokia-sr/yang"
  fi
}

# version_dir <nos> -> the release dir for CANON_VER inside the cache.
version_dir() {
  printf '%s\n' "$CACHE_DIR/$1/$CANON_VER"
}

# find_existing_yang <nos> -> prints the release dir if it holds .yang files. Returns 1 if not.
# Searches recursively because each NOS nests its modules differently
# (sros under YANG/, srlinux under srlinux-yang-models/srl_nokia/).
find_existing_yang() {
  local d
  d=$(version_dir "$1")
  if [[ -d $d ]] && [[ -n $(find "$d" -name '*.yang' -print -quit 2>/dev/null) ]]; then
    printf '%s\n' "$d"
    return 0
  fi
  return 1
}

# Ctrl-C or kill must also remove the temp files, so INT and TERM exit through the EXIT trap.
remove_on_exit() {
  # shellcheck disable=SC2064  # expand the paths now, so the trap does not depend on local scope
  trap "rm -rf $(printf '%q ' "$@")" EXIT
  trap 'exit 130' INT
  trap 'exit 143' TERM
}

keep_on_exit() {
  trap - EXIT INT TERM
}

# one_line_error <file> <fallback> -> prints the file on one trimmed line, or the fallback if it is empty.
one_line_error() {
  local msg
  msg=$(tr '\n' ' ' < "$1")
  msg=${msg%"${msg##*[![:space:]]}"}
  printf '%s\n' "${msg:-$2}"
}

# fetch_yang <nos> -> downloads the tarball for REF and extracts it into the
# release dir; prints the dir. Returns 1 on failure.
# Downloads to a temp file (so curl's exit code and error are checked explicitly,
# not hidden behind a pipe) and extracts into a temp sibling, renaming atomically
# on success: a partial download never lands in the final path, so a failed
# re-fetch leaves a good cache untouched.
fetch_yang() {
  local nos=$1
  local dest tmp tarfile errfile
  dest=$(version_dir "$nos")
  tmp="${dest}.tmp.$$"
  tarfile="${dest}.tar.$$"
  errfile="${dest}.err.$$"
  # An interrupted download (Ctrl-C, kill) must not leave partial files in the cache.
  remove_on_exit "$tmp" "$tarfile" "$errfile"
  mkdir -p "$CACHE_DIR/$nos"
  local url="$GITHUB_API/$REPO/tarball/$REF" err=""
  if ! curl "${CURL_OPTS[@]}" -o "$tarfile" "$url" 2> "$errfile"; then
    err=$(one_line_error "$errfile" "curl failed for $url")
  else
    mkdir -p "$tmp"
    # GitHub's tarball has a single top-level dir; --strip-components=1 drops it
    # so modules land directly under the release dir, like the language server.
    if ! tar -xzf "$tarfile" --strip-components=1 -C "$tmp" 2> "$errfile"; then
      err=$(one_line_error "$errfile" "tar failed to extract $url")
    elif [[ -n $(find "$tmp" -name '*.yang' -print -quit 2>/dev/null) ]]; then
      rm -f "$tarfile" "$errfile"
      rm -rf "$dest"
      mv "$tmp" "$dest"
      printf '%s\n' "$dest"
      keep_on_exit
      return 0
    else
      err="ref '$REF' contained no .yang files"
    fi
  fi
  rm -rf "$tmp"; rm -f "$tarfile" "$errfile"
  # Surface the diagnostic so a network/DNS/TLS/404 failure is distinguishable from a bad version.
  [[ -n $err ]] && printf 'download: %s\n' "$err" >&2
  keep_on_exit
  return 1
}

# index_is_current <index> -> true if the index exists and has the format of this script.
index_is_current() {
  [[ -s $1 && $(cat "$1.format" 2> /dev/null) == "$INDEX_FORMAT" ]]
}

# gnmic_is_recent -> true if the gnmic on PATH is at least the release of GNMIC_IMAGE.
gnmic_is_recent() {
  local version minimum=${GNMIC_IMAGE##*:}
  version=$(gnmic version 2> /dev/null | sed -n 's/^version *: *//p')
  [[ -n $version && $(printf '%s\n' "$minimum" "$version" | sort -V | head -1) == "$minimum" ]]
}

# skip_index <dir> <reason> -> warns that the release has no usable index.
skip_index() {
  echo "warning: no paths.csv index for $1: $2; grep the .yang files instead" >&2
}

# to_index_csv <gnmic json> [<yang file>...] -> paths.csv on stdout.
# A container with no leaf below it (such as an SR Linux vlan encap untagged) is a setting of its
# own, so it stays in the index; every other container and list shows in the paths of its leaves.
# The status column comes from the yang files, because gnmic does not print the YANG status.
to_index_csv() {
  python3 -I - "$@" << 'EOF'
import csv
import json
import re
import sys
from dataclasses import dataclass, field

# Comments and quoted strings are single tokens, so a brace or a semicolon inside a description is not a statement.
TOKEN = re.compile(r'//[^\n]*|/\*.*?\*/|"(?:[^"\\]|\\.)*"|\'[^\']*\'|[{};]|[^\s{};"\']+', re.S)
DATA_NODES = {"container", "list", "leaf", "leaf-list"}
# A choice or a case passes its status to the nodes below it, but it is not a step of their path.
SCHEMA_NODES = {"choice", "case"}
RANK = {"current": 0, "deprecated": 1, "obsolete": 2}


@dataclass
class Statement:
    keyword: str
    name: str
    status: str = "current"
    children: list["Statement"] = field(default_factory=list)


def parse(text: str) -> Statement:
    root = Statement("", "")
    stack: list[Statement] = [root]
    words: list[str] = []
    for match in TOKEN.finditer(text):
        token = match.group()
        if token.startswith(("//", "/*")):
            continue
        if token == "{":
            node = Statement(words[0] if words else "", words[1].strip("\"'") if len(words) > 1 else "")
            stack[-1].children.append(node)
            stack.append(node)
            words = []
        elif token == ";":
            if len(words) > 1 and words[0] == "status":
                stack[-1].status = words[1].strip("\"'")
            words = []
        elif token == "}":
            stack.pop()
            words = []
        else:
            words.append(token)
    return root


def collect_statuses(node: Statement, path: str, inherited: str, statuses: dict[str, str]) -> None:
    status = max(node.status, inherited, key=RANK.__getitem__)
    if node.keyword in DATA_NODES:
        path = f"{path}/{node.name}"
        if status != "current":
            statuses[path] = status
    elif node.keyword not in SCHEMA_NODES and node.keyword not in {"", "module", "submodule"}:
        # A grouping, an augment or a typedef is not a data tree, and an enum status is not the status of its leaf.
        return
    for child in node.children:
        collect_statuses(child, path, status, statuses)


def flag_of(node: dict) -> str:
    # SR Linux tools trees reuse the config root names (/system), so only the module tells them apart.
    if node["path-with-prefix"].startswith("/srl_nokia-tools-"):
        return "tools"
    return "ro" if node.get("is-state") else "rw"


# gnmic also prints the top-level nodes of imported OpenConfig modules, which are not native paths.
nodes: list[dict] = [node for node in json.load(open(sys.argv[1]))
                     if node["path-with-prefix"].startswith(("/nokia-", "/srl_nokia-"))]
# Keyed by the path without list keys, the way the yang files nest the nodes.
statuses: dict[str, str] = {}
for yang_file in sys.argv[2:]:
    with open(yang_file) as yang:
        collect_statuses(parse(yang.read()), "", "current", statuses)
has_leaf: set[tuple[bool, str]] = set()
for node in nodes:
    if not node["type"].startswith("["):
        tools = flag_of(node) == "tools"
        parent: str = node["path"]
        while "/" in parent:
            parent = parent.rsplit("/", 1)[0]
            has_leaf.add((tools, parent))
rows: list[list[str]] = []
for node in nodes:
    flag = flag_of(node)
    if node["type"] == "[container]" and (flag == "tools", node["path"]) not in has_leaf:
        node_type = "container"
    elif node["type"].startswith("["):
        continue
    else:
        node_type = node["type"]
    rows.append([node["path"], flag, node_type, node.get("default", ""),
                 "|".join(node.get("enum-values", [])), " and ".join(node.get("if-features", [])),
                 statuses.get(re.sub(r"\[[^\]]*\]", "", node["path"]), "")])
out = csv.writer(sys.stdout, lineterminator="\n")
out.writerow(["path", "flag", "type", "default", "enum", "if-feature", "status"])
# gnmic prints a config node and a tools node of the same path in either order; sorting keeps builds identical.
out.writerows(sorted(rows))
EOF
}

# A grep on the .yang files finds a leaf but not its parents; this index gives each leaf's full path.
# The models stay usable when the index fails, so no failure here may stop the script.
build_index() {
  local nos=$1 dir=$2
  local index="$dir/paths.csv"
  index_is_current "$index" && return 0
  if [[ ! -w $dir ]]; then
    if [[ -e $index ]]; then
      skip_index "$dir" "its paths.csv has an older format and the directory is read-only, so do not use it"
    else
      skip_index "$dir" "the directory is read-only"
    fi
    return 0
  fi
  # An index in an older format can hold wrong paths.
  rm -f "$index" "$index.format"
  local root note="once per release, up to 20 s"
  local -a gnmic
  if command -v gnmic > /dev/null 2>&1 && gnmic_is_recent; then
    gnmic=(gnmic)
    root=$dir
  elif command -v docker > /dev/null 2>&1; then
    # A mount at the release's own path fails on some Docker hosts, so it goes to a fixed path.
    gnmic=(docker run --rm -v "$dir:/yang:ro" "$GNMIC_IMAGE")
    root=/yang
    note+="; the first run also pulls $GNMIC_IMAGE"
  else
    echo "note: no paths.csv index for $dir: install gnmic (https://gnmic.openconfig.net/install/) or Docker" >&2
    return 0
  fi
  if ! command -v python3 > /dev/null 2>&1; then
    echo "note: no paths.csv index for $dir: python3 is not installed" >&2
    return 0
  fi
  local -a models status_files=()
  case $nos in
    sros)
      models=(--dir "$root/YANG" --file "$root/YANG/nokia-combined/nokia-conf.yang"
        --file "$root/YANG/nokia-combined/nokia-state.yang")
      # The combined modules hold no grouping or augment, so their nesting gives each node's path.
      status_files=("$dir/YANG/nokia-combined/nokia-conf.yang" "$dir/YANG/nokia-combined/nokia-state.yang")
      ;;
    srlinux)
      models=(--dir "$root/srlinux-yang-models" --file "$root/srlinux-yang-models/srl_nokia/models")
      # Statuses inside SR Linux groupings and augments need a YANG compiler to place them, so they are not indexed.
      if grep -rqsE --include='*.yang' 'status +"?(deprecated|obsolete)' "$dir/srlinux-yang-models/srl_nokia"; then
        echo "note: the status column of $index is empty, but srl_nokia models have status statements: grep them in the .yang files" >&2
      fi
      ;;
  esac
  local json="$index.json.$$" tmp="$index.tmp.$$" err="$index.err.$$"
  remove_on_exit "$json" "$tmp" "$err"
  echo "note: building $index ($note)" >&2
  if ! { "${gnmic[@]}" generate path "${models[@]}" --json --types --with-non-leaves > "$json" 2> "$err" \
      && to_index_csv "$json" "${status_files[@]}" > "$tmp" 2>> "$err" \
      && (( $(wc -l < "$tmp") > 1 )) \
      && mv "$tmp" "$index" \
      && printf '%s\n' "$INDEX_FORMAT" > "$index.format"; }; then
    rm -f "$tmp" "$index" "$index.format"
    skip_index "$dir" "$(one_line_error "$err" "gnmic could not build it")"
  fi
  rm -f "$json" "$err"
  keep_on_exit
}

# list_cached <nos> -> prints the version of each release in the cache, oldest first.
list_cached() {
  local nos=$1 dir name CANON_VER REF
  for dir in "$CACHE_DIR/$nos"/*/; do
    name=$(basename "$dir")
    # A temp dir of a running or interrupted fetch has a suffix after the version, so it is not a release.
    if normalize_version "$nos" "$name" && [[ $CANON_VER == "$name" ]] && find_existing_yang "$nos" > /dev/null; then
      printf '%s\n' "$CANON_VER"
    fi
  done | sort -V
}

# ensure_release <nos> <version> <yes|no> -> makes one release available from the cache or a download,
# then builds its index if the third argument is yes. Prints nothing on stdout. Returns 1 if the models are not available.
ensure_release() {
  local nos=$1 index=$3
  local CANON_VER REF dir manual
  normalize_version "$nos" "$2"
  if ! dir=$(find_existing_yang "$nos"); then
    manual="curl -fsSL $GITHUB_API/$REPO/tarball/$REF -o /tmp/yang.tar.gz && mkdir -p $(version_dir "$nos") && tar -xz --strip-components=1 -f /tmp/yang.tar.gz -C $(version_dir "$nos")"
    if ! command -v curl > /dev/null 2>&1 || ! command -v tar > /dev/null 2>&1; then
      echo "error: need both 'curl' and 'tar'. Install them, or fetch manually:" >&2
      echo "  $manual" >&2
      return 1
    fi
    if ! dir=$(fetch_yang "$nos"); then
      echo "error: failed to fetch $nos YANG for ${CANON_VER} (tag $REF). Check that the tag exists in https://github.com/$REPO/tags, or fetch manually:" >&2
      echo "  $manual" >&2
      return 1
    fi
  fi
  if [[ $index == "yes" ]]; then
    build_index "$nos" "$dir"
  fi
}

# descendants <pid> -> prints the pid of every process below the given one.
descendants() {
  local child
  for child in $(pgrep -P "$1"); do
    printf '%s\n' "$child"
    descendants "$child"
  done
}

# stop_jobs <status> -> stops the running release jobs, waits for their cleanup, and exits with the status.
stop_jobs() {
  trap '' INT TERM
  local -a tree=()
  local pid
  for pid in "${JOB_PIDS[@]}"; do
    tree+=("$pid")
    mapfile -t -O "${#tree[@]}" tree < <(descendants "$pid")
  done
  # A shell runs its cleanup trap only when its foreground command ends, so curl and gnmic get the signal too.
  kill -TERM "${tree[@]}" 2> /dev/null || true
  wait
  exit "$1"
}

# ensure_releases <nos> <yes|no> <canonical version>... -> runs ensure_release for each version, MAX_JOBS at a time,
# and prints the directory of each available release in argument order. Returns 1 if a release is not available.
ensure_releases() {
  local nos=$1 index=$2
  shift 2
  local -a versions=("$@")
  local -a ready=()
  local start i rc=0 CANON_VER
  JOB_PIDS=()
  trap 'stop_jobs 130' INT
  trap 'stop_jobs 143' TERM
  for (( start = 0; start < ${#versions[@]}; start += MAX_JOBS )); do
    JOB_PIDS=()
    for CANON_VER in "${versions[@]:start:MAX_JOBS}"; do
      # The trap makes a job wait for the cleanup of its download subshell before it exits.
      ( trap 'exit 143' TERM; ensure_release "$nos" "$CANON_VER" "$index" ) &
      JOB_PIDS+=("$!")
    done
    for i in "${!JOB_PIDS[@]}"; do
      if wait "${JOB_PIDS[i]}"; then
        ready+=("${versions[start + i]}")
      else
        rc=1
      fi
    done
  done
  JOB_PIDS=()
  trap - INT TERM
  for CANON_VER in "${ready[@]}"; do
    version_dir "$nos"
  done
  return "$rc"
}

main() {
  set -euo pipefail
  local index=yes list=no arg
  local -a args=()
  for arg in "$@"; do
    case $arg in
      -h|--help) usage; exit 0 ;;
      --no-index) index=no ;;
      --list) list=yes ;;
      -*) echo "error: unknown option '$arg'" >&2; usage >&2; exit 2 ;;
      *) args+=("$arg") ;;
    esac
  done
  local -i min_args=2 max_args=0
  if [[ $list == "yes" ]]; then
    min_args=1 max_args=1
  fi
  if (( ${#args[@]} < min_args || (max_args > 0 && ${#args[@]} > max_args) )); then
    usage >&2
    exit 2
  fi
  local nos=${args[0]}
  if ! set_repo "$nos"; then
    echo "error: unknown nos '$nos' (expected 'sros' or 'srlinux')" >&2
    exit 2
  fi

  if [[ $list == "yes" ]]; then
    resolve_cache_dir
    list_cached "$nos"
    exit 0
  fi

  local version latest="" rc
  local -a versions=()
  for version in "${args[@]:1}"; do
    if [[ ${version,,} == "latest" ]]; then
      if [[ -z $latest ]]; then
        latest=$(resolve_latest "$nos") || { echo "error: could not resolve latest $nos version (network/API issue?)" >&2; exit 1; }
      fi
      version=$latest
    fi
    rc=0
    normalize_version "$nos" "$version" || rc=$?
    if (( rc != 0 )); then
      echo "error: cannot parse $nos version '$version' (sros needs MAJOR.MINOR.Rn e.g. 25.10.R4; srlinux needs MAJOR.MINOR.PATCH e.g. 25.10.3)" >&2
      exit 2
    fi
    # Two jobs on one release would race on its cache directory.
    if [[ " ${versions[*]} " != *" $CANON_VER "* ]]; then
      versions+=("$CANON_VER")
    fi
  done

  resolve_cache_dir
  # Guard the rm -rf in fetch_yang: only ever operate under an absolute, non-root cache dir.
  if [[ $CACHE_DIR != /* || $CACHE_DIR == "/" ]]; then
    echo "error: cache dir must be an absolute path other than '/' (got '$CACHE_DIR'). Check NOKIA_SR_YANG_DIR." >&2
    exit 2
  fi

  if ! ensure_releases "$nos" "$index" "${versions[@]}"; then
    exit 1
  fi
}

# Run main only when executed directly, so tests can source pure functions.
if [[ ${BASH_SOURCE[0]} == "${0}" ]]; then
  main "$@"
fi
