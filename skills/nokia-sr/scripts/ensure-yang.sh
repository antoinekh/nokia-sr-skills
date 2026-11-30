#!/bin/bash
# ensure-yang.sh - make Nokia SR YANG models available locally.
# Run with --help (or see usage() below) for arguments, environment, and sources.
#
# Downloads the matching release as a GitHub tarball - the same source the
# srpls language server / vscode-sr extension use - and caches it locally.
# Prints the local YANG release directory on stdout (grep it recursively).
# With pyang on PATH, also writes <release dir>/paths.csv: one line per leaf.

GITHUB_API="https://api.github.com/repos"
CURL_OPTS=(-fsSL --retry 3 -H "Accept: application/vnd.github+json" -A "nokia-sr-skill")
# Unauthenticated api.github.com allows only 60 requests/hour per IP; a token lifts that.
if [[ -n ${GITHUB_TOKEN:-${GH_TOKEN:-}} ]]; then
  CURL_OPTS+=(-H "Authorization: Bearer ${GITHUB_TOKEN:-$GH_TOKEN}")
fi

usage() {
  cat << 'EOF'
Usage: ensure-yang.sh <nos> <version>

Make Nokia SR YANG models available locally: check the cache and download the
matching GitHub release tarball only if missing. Prints the local YANG release
directory on stdout (grep it recursively).

With pyang on PATH, it also writes <release dir>/paths.csv once per release:
one line per leaf, and per container with no leaf below it (type container),
as path,flag,type,default, with list keys in the path and no module prefixes;
flag is rw (config), ro (state) or tools (SR Linux tools), e.g.
  /configure/router[router-name]/interface[interface-name]/admin-state,rw,...

Arguments:
  nos      sros | srlinux
  version  sros:    MAJOR.MINOR.Rn        e.g. 25.10.R4 (a revision is required)
           srlinux: [v]MAJOR.MINOR.PATCH  e.g. 25.10.3 or v25.10.3
           either:  latest                resolve the newest release from GitHub

Options:
  -h, --help  Show this help and exit.

Environment:
  NOKIA_SR_YANG_DIR       Cache directory (default: ${XDG_CACHE_HOME:-~/.cache}/nokia-sr/yang).
  GITHUB_TOKEN / GH_TOKEN GitHub token sent as an Authorization header; lifts the
                          unauthenticated api.github.com rate limit (60 requests/hour per IP).

Sources:
  sros    -> github.com/nokia/7x50_YangModels      tag sros_<mm>.r<n>
  srlinux -> github.com/nokia/srlinux-yang-models  tag v<maj>.<min>.<patch>

Examples:
  ensure-yang.sh sros 25.10.R4
  ensure-yang.sh srlinux 25.10.3
  ensure-yang.sh sros latest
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

# A container with no leaf below it (such as an SR Linux vlan encap untagged) is a setting of its
# own, so it stays in the index; every other container already shows in the paths of its leaves.
keep_leaves_and_leafless_containers() {
  awk -F, '
    NR == 1 { print "xpath,flag,type,default"; next }
    {
      n++
      path[n] = $1; keyword[n] = $2
      rest[n] = substr($0, length($1) + length($2) + 3)
      if ($2 != "container") {
        parent = $1
        while (sub(/\/[^\/]*$/, "", parent) && parent != "") has_leaf[parent] = 1
      }
    }
    END {
      for (i = 1; i <= n; i++) {
        if (keyword[i] != "container") {
          print path[i] "," rest[i]
        } else if (!(path[i] in has_leaf)) {
          split(rest[i], column, ",")
          print path[i] "," column[1] ",container,"
        }
      }
    }'
}

# A grep on the .yang files finds a leaf but not its parents; this index gives each leaf's full path.
build_index() {
  local nos=$1 dir=$2
  local index="$dir/paths.csv"
  [[ -s $index ]] && return 0
  if ! command -v pyang > /dev/null 2>&1; then
    echo "note: no paths.csv index for $dir: pyang is not installed (uv tool install pyang)" >&2
    return 0
  fi
  local tmp="$index.tmp.$$" models="$index.models.$$"
  local -a search modules
  remove_on_exit "$tmp" "$models"
  case $nos in
    sros)
      # pyang -p does not recurse, so each import dir is listed.
      search=(-p "$dir/YANG" -p "$dir/YANG/ietf" -p "$dir/YANG/openconfig")
      modules=("$dir/YANG/nokia-combined/nokia-conf.yang" "$dir/YANG/nokia-combined/nokia-state.yang")
      ;;
    srlinux)
      if ! command -v perl > /dev/null 2>&1; then
        echo "warning: no paths.csv index for $dir: perl is not installed; grep the .yang files instead" >&2
        keep_on_exit
        return 0
      fi
      # pyang turns every feature on, so it drops each node under "not <feature>" (such as
      # /system/sflow); a copy without if-feature keeps the nodes of every platform.
      cp -r "$dir/srlinux-yang-models" "$models"
      find "$models" -name '*.yang' -exec perl -0pi -e 's/^[ \t]*if-feature\b[^;]*;[ \t]*\n//mg' {} +
      search=(-p "$(find "$models" -type d | paste -sd:)")
      mapfile -t modules < <(find "$models/srl_nokia/models" -name '*.yang' | sort)
      ;;
  esac
  # pyang reads stdin when it gets no module, so it would wait forever.
  if (( ${#modules[@]} == 0 )); then
    rm -rf "$models"
    echo "warning: no module to index in $dir; grep the .yang files instead" >&2
    keep_on_exit
    return 0
  fi
  echo "note: building $index (once per release, up to a minute)" >&2
  # pyang writes CSV with \r\n line ends. SR Linux tools trees reuse the config root names (/system),
  # so their flag must say tools before the module prefixes come off the path column.
  if pyang "${search[@]}" -f flatten --flatten-keys-in-xpath --flatten-keyword --flatten-flag \
      --flatten-type --flatten-default --flatten-filter-keyword=leaf \
      --flatten-filter-keyword=leaf-list --flatten-filter-keyword=container \
      "${modules[@]}" 2> /dev/null \
      | sed -E 's#\r$##; s#^(/srl_nokia-tools-[^,]*,[^,]*),[^,]*,#\1,tools,#; :a; s#^([^,]*)/[A-Za-z0-9_.-]+:#\1/#; ta' \
      | keep_leaves_and_leafless_containers > "$tmp" \
      && (( $(wc -l < "$tmp") > 1 )); then
    mv "$tmp" "$index"
  else
    rm -f "$tmp"
    echo "warning: pyang could not build $index; grep the .yang files instead" >&2
  fi
  rm -rf "$models"
  keep_on_exit
}

main() {
  set -euo pipefail
  case ${1:-} in
    -h|--help) usage; exit 0 ;;
  esac
  local nos=${1:-} version=${2:-}
  if [[ -z $nos || -z $version ]]; then
    usage >&2
    exit 2
  fi
  if ! set_repo "$nos"; then
    echo "error: unknown nos '$nos' (expected 'sros' or 'srlinux')" >&2
    exit 2
  fi

  if [[ ${version,,} == "latest" ]]; then
    local latest
    latest=$(resolve_latest "$nos") || { echo "error: could not resolve latest $nos version (network/API issue?)" >&2; exit 1; }
    version=$latest
  fi

  local rc=0
  normalize_version "$nos" "$version" || rc=$?
  if (( rc != 0 )); then
    echo "error: cannot parse $nos version '$version' (sros needs MAJOR.MINOR.Rn e.g. 25.10.R4; srlinux needs MAJOR.MINOR.PATCH e.g. 25.10.3)" >&2
    exit 2
  fi

  resolve_cache_dir
  # Guard the rm -rf in fetch_yang: only ever operate under an absolute, non-root cache dir.
  if [[ $CACHE_DIR != /* || $CACHE_DIR == "/" ]]; then
    echo "error: cache dir must be an absolute path other than '/' (got '$CACHE_DIR'). Check NOKIA_SR_YANG_DIR." >&2
    exit 2
  fi

  local existing
  if existing=$(find_existing_yang "$nos"); then
    build_index "$nos" "$existing"
    printf '%s\n' "$existing"
    exit 0
  fi

  local manual
  manual="curl -fsSL $GITHUB_API/$REPO/tarball/$REF -o /tmp/yang.tar.gz && mkdir -p $(version_dir "$nos") && tar -xz --strip-components=1 -f /tmp/yang.tar.gz -C $(version_dir "$nos")"
  if ! command -v curl > /dev/null 2>&1 || ! command -v tar > /dev/null 2>&1; then
    echo "error: need both 'curl' and 'tar'. Install them, or fetch manually:" >&2
    echo "  $manual" >&2
    exit 1
  fi

  local result
  if result=$(fetch_yang "$nos"); then
    build_index "$nos" "$result"
    printf '%s\n' "$result"
    exit 0
  fi

  echo "error: failed to fetch $nos YANG for ${CANON_VER} (tag $REF). Check that the tag exists in https://github.com/$REPO/tags, or fetch manually:" >&2
  echo "  $manual" >&2
  exit 1
}

# Run main only when executed directly, so tests can source pure functions.
if [[ ${BASH_SOURCE[0]} == "${0}" ]]; then
  main "$@"
fi
