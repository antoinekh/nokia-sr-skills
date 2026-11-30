#!/bin/bash
# Plain-bash test suite for ensure-yang.sh. Sources the script for unit tests and
# execs it (with stubbed curl + tar on PATH) for integration tests. No network, no bats.
#
# shellcheck disable=SC2015,SC2030,SC2031
# SC2015: '&& pass || fail' is safe here - pass() never fails.
# SC2030/SC2031: env changes being local to each ( ) subshell is the point - it is
# how tests stay isolated from each other.
set -uo pipefail

TEST_DIR=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
SUT="$TEST_DIR/../skills/nokia-sr/scripts/ensure-yang.sh"
# One root for every temp file and sandbox, removed on exit.
TEST_TMP=$(mktemp -d)
trap 'rm -rf "$TEST_TMP"' EXIT
# Failures are recorded in a file, not a counter: most tests run in ( ) subshells,
# where a counter increment would be lost and the suite would wrongly exit 0.
FAIL_FLAG="$TEST_TMP/failures"
: > "$FAIL_FLAG"

pass() { printf 'ok   - %s\n' "$1"; }
fail() { printf 'FAIL - %s (expected [%s] got [%s])\n' "$1" "$3" "$2"; echo "$1" >> "$FAIL_FLAG"; }
assert_eq() { [[ $2 == "$3" ]] && pass "$1" || fail "$1" "$2" "$3"; }

# Fresh sandbox HOME + stubbed curl/tar on PATH for one integration run.
make_sandbox() {
  SANDBOX=$(mktemp -d -p "$TEST_TMP")
  mkdir -p "$SANDBOX/bin"
  cp "$TEST_DIR/curl-stub.sh" "$SANDBOX/bin/curl"
  cp "$TEST_DIR/tar-stub.sh" "$SANDBOX/bin/tar"
  cp "$TEST_DIR/gnmic-stub.sh" "$SANDBOX/bin/gnmic"
  chmod +x "$SANDBOX/bin/curl" "$SANDBOX/bin/tar" "$SANDBOX/bin/gnmic"
  export CURL_STUB_LOG="$SANDBOX/curl.log" GNMIC_STUB_LOG="$SANDBOX/gnmic.log"
  : > "$CURL_STUB_LOG"
  : > "$GNMIC_STUB_LOG"
  unset CURL_STUB_FAIL_REFS CURL_STUB_SLEEP CURL_STUB_TAGS_FAIL TAR_STUB_NOS TAR_STUB_MODE GNMIC_STUB_MODE GITHUB_TOKEN GH_TOKEN
}

# make_sandbox, plus HOME and the stubbed PATH, so a run of the script stays offline and isolated.
make_e2e_sandbox() {
  make_sandbox
  export HOME="$SANDBOX" PATH="$SANDBOX/bin:$PATH"
  unset NOKIA_SR_YANG_DIR XDG_CACHE_HOME
}

# filter_path <tool>... -> PATH holds the sandbox stubs and the basic tools of the script and the tests,
# without these tools, so a test of a missing tool does not depend on what the host has installed.
# A fixed list: listing every PATH dir is slow on WSL, where PATH also holds the Windows dirs.
filter_path() {
  local sys="$SANDBOX/sys" tool path
  mkdir -p "$sys"
  for tool in bash cat chmod cp find grep head mkdir mktemp mv python3 rm sed sleep sort tail tr wc; do
    [[ " $* " == *" $tool "* ]] && continue
    path=$(command -v "$tool") && ln -s "$path" "$sys/$tool"
  done
  export PATH="$SANDBOX/bin:$sys"
}

# --- unit: source the script, call pure functions directly ---
unset GITHUB_TOKEN GH_TOKEN  # keep CURL_OPTS deterministic regardless of caller env
# shellcheck disable=SC1090
source "$SUT"

# sros version parsing
normalize_version sros "25.10.R4"
assert_eq "sros canon from 25.10.R4"   "$CANON_VER"  "25.10.R4"
assert_eq "sros ref from 25.10.R4"     "$REF"        "sros_25.10.r4"

normalize_version sros "25.10.r4"
assert_eq "sros canon from lowercase"  "$CANON_VER"  "25.10.R4"
assert_eq "sros ref from lowercase"    "$REF"        "sros_25.10.r4"

if normalize_version sros "25.10"; then
  fail "reject bare sros version (no revision)" "accepted" "rejected"; else pass "reject bare sros version (no revision)"; fi

normalize_version sros "  25.10.R4  "
assert_eq "sros trims whitespace"      "$CANON_VER"  "25.10.R4"

# srlinux version parsing
normalize_version srlinux "25.10.3"
assert_eq "srlinux canon from 25.10.3" "$CANON_VER"  "25.10.3"
assert_eq "srlinux ref from 25.10.3"   "$REF"        "v25.10.3"

normalize_version srlinux "v25.10.3"
assert_eq "srlinux canon from v-prefix" "$CANON_VER" "25.10.3"

if normalize_version sros "garbage"; then
  fail "reject garbage sros version" "accepted" "rejected"; else pass "reject garbage sros version"; fi

if normalize_version srlinux "25.10"; then
  fail "reject 2-part srlinux version" "accepted" "rejected"; else pass "reject 2-part srlinux version"; fi

normalize_version frobnos "25.10.R4"; rc=$?
assert_eq "unknown nos returns 2" "$rc" "2"

set_repo sros;    assert_eq "set_repo sros"    "$REPO" "nokia/7x50_YangModels"
set_repo srlinux; assert_eq "set_repo srlinux" "$REPO" "nokia/srlinux-yang-models"
set_repo frobnos; assert_eq "set_repo unknown nos returns 2" "$?" "2"

# one_line_error joins a multi-line error and falls back when the file is empty
( make_sandbox
  printf 'curl: (22) 404\n\n' > "$SANDBOX/err"
  assert_eq "error: one trimmed line" "$(one_line_error "$SANDBOX/err" fallback)" "curl: (22) 404"
  : > "$SANDBOX/err"
  assert_eq "error: empty file -> fallback" "$(one_line_error "$SANDBOX/err" fallback)" "fallback" )

# resolve_latest picks the highest version from the tags API (stubbed curl)
( make_sandbox; export PATH="$SANDBOX/bin:$PATH"
  export CURL_STUB_TAGS_JSON='[{"name":"sros_25.10.r4"},{"name":"sros_26.3.r3"},{"name":"sros_26.3.r1"},{"name":"junk"}]'
  set_repo sros
  out=$(resolve_latest sros)
  assert_eq "latest: sros newest tag" "$out" "26.3.r3" )

( make_sandbox; export PATH="$SANDBOX/bin:$PATH"
  export CURL_STUB_TAGS_JSON='[{"name":"v25.10.3"},{"name":"v26.3.1"},{"name":"v25.7.2"}]'
  set_repo srlinux
  out=$(resolve_latest srlinux)
  assert_eq "latest: srlinux newest tag" "$out" "26.3.1" )

# resolve_cache_dir honours explicit override
( export NOKIA_SR_YANG_DIR="/tmp/override"; resolve_cache_dir
  assert_eq "cache: explicit override" "$CACHE_DIR" "/tmp/override" )

# falls back to the dedicated XDG cache when no override is set
( make_sandbox; export HOME="$SANDBOX"; unset NOKIA_SR_YANG_DIR XDG_CACHE_HOME
  resolve_cache_dir
  assert_eq "cache: xdg fallback" "$CACHE_DIR" "$HOME/.cache/nokia-sr/yang" )

# finds a populated tree (recursively)
( make_sandbox; CACHE_DIR="$SANDBOX/yang"; CANON_VER="25.10.R4"
  mkdir -p "$CACHE_DIR/sros/25.10.R4/YANG"
  printf 'module x { }\n' > "$CACHE_DIR/sros/25.10.R4/YANG/x.yang"
  out=$(find_existing_yang sros); rc=$?
  assert_eq "presence: found rc" "$rc" "0"
  assert_eq "presence: release dir path" "$out" "$CACHE_DIR/sros/25.10.R4" )

# empty dir (no .yang files) is NOT a hit
( make_sandbox; CACHE_DIR="$SANDBOX/yang"; CANON_VER="25.10.R4"
  mkdir -p "$CACHE_DIR/sros/25.10.R4/YANG"
  if find_existing_yang sros > /dev/null; then
    fail "presence: empty dir miss" "found" "miss"; else pass "presence: empty dir miss"; fi )

# fetch sros uses the revision tag
( make_sandbox; export PATH="$SANDBOX/bin:$PATH"
  CACHE_DIR="$SANDBOX/yang"; CANON_VER="25.10.R4"; REPO="nokia/7x50_YangModels"
  REF=sros_25.10.r4
  out=$(fetch_yang sros)
  assert_eq "fetch: returns release path" "$out" "$CACHE_DIR/sros/25.10.R4"
  grep -q -- "tarball/sros_25.10.r4" "$CURL_STUB_LOG" \
    && pass "fetch: used tag ref" || fail "fetch: used tag ref" "missing" "present" )

# a missing revision tag fails: the branch holds another revision, so it is never fetched
( make_sandbox; export PATH="$SANDBOX/bin:$PATH"; export CURL_STUB_FAIL_REFS="sros_25.10.r4"
  CACHE_DIR="$SANDBOX/yang"; CANON_VER="25.10.R4"; REPO="nokia/7x50_YangModels"
  REF=sros_25.10.r4
  fetch_yang sros > /dev/null 2>&1; rc=$?
  assert_eq "fetch: missing tag exit 1" "$rc" "1"
  grep -q -- "tarball/sros_25.10$" "$CURL_STUB_LOG" \
    && fail "fetch: never fetches the branch" "fetched" "not fetched" \
    || pass "fetch: never fetches the branch"
  [[ -d $CACHE_DIR/sros/25.10.R4 ]] \
    && fail "fetch: missing tag caches nothing" "cached" "absent" \
    || pass "fetch: missing tag caches nothing" )

# a failed (re)fetch must not destroy an existing good cache (atomic temp+rename).
( make_sandbox; export PATH="$SANDBOX/bin:$PATH"; export CURL_STUB_FAIL_REFS="sros_25.10.r4"
  CACHE_DIR="$SANDBOX/yang"; CANON_VER="25.10.R4"; REPO="nokia/7x50_YangModels"
  REF=sros_25.10.r4
  good="$CACHE_DIR/sros/25.10.R4/YANG"; mkdir -p "$good"; printf 'module x { }\n' > "$good/x.yang"
  fetch_yang sros > /dev/null 2>&1; rc=$?
  assert_eq "fetch: failed refresh exit 1" "$rc" "1"
  [[ -f $good/x.yang ]] && pass "fetch: failed refresh preserves existing cache" \
                        || fail "fetch: failed refresh preserves existing cache" "destroyed" "preserved" )

# a successful fetch leaves no leftover temp dir behind.
( make_sandbox; export PATH="$SANDBOX/bin:$PATH"
  CACHE_DIR="$SANDBOX/yang"; CANON_VER="25.10.R4"; REPO="nokia/7x50_YangModels"
  REF=sros_25.10.r4
  fetch_yang sros > /dev/null
  leftover=$(find "$CACHE_DIR/sros" -maxdepth 1 -name '25.10.R4.tmp.*' -print -quit 2>/dev/null)
  [[ -z $leftover ]] && pass "fetch: no leftover temp dir" \
                     || fail "fetch: no leftover temp dir" "$leftover" "none" )

# a tar failure exits 1 with tar's own error and caches nothing
( make_sandbox; export PATH="$SANDBOX/bin:$PATH" TAR_STUB_MODE=fail
  CACHE_DIR="$SANDBOX/yang"; CANON_VER="25.10.R4"; REPO="nokia/7x50_YangModels"
  REF=sros_25.10.r4
  err=$(fetch_yang sros 2>&1 >/dev/null); rc=$?
  assert_eq "fetch: tar failure exit 1" "$rc" "1"
  case "$err" in
    *"does not look like a tar archive"*) pass "fetch: surfaces tar's error" ;;
    *) fail "fetch: surfaces tar's error" "$err" "contains tar's message" ;;
  esac
  leftover=$(find "$CACHE_DIR/sros" -mindepth 1 -print -quit 2>/dev/null)
  [[ -z $leftover ]] && pass "fetch: tar failure leaves nothing" \
                     || fail "fetch: tar failure leaves nothing" "$leftover" "none" )

# a tarball without .yang files exits 1 and caches nothing
( make_sandbox; export PATH="$SANDBOX/bin:$PATH" TAR_STUB_MODE=empty
  CACHE_DIR="$SANDBOX/yang"; CANON_VER="25.10.R4"; REPO="nokia/7x50_YangModels"
  REF=sros_25.10.r4
  err=$(fetch_yang sros 2>&1 >/dev/null); rc=$?
  assert_eq "fetch: no .yang exit 1" "$rc" "1"
  case "$err" in
    *"contained no .yang files"*) pass "fetch: reports a tarball without .yang" ;;
    *) fail "fetch: reports a tarball without .yang" "$err" "contains 'contained no .yang files'" ;;
  esac
  leftover=$(find "$CACHE_DIR/sros" -mindepth 1 -print -quit 2>/dev/null)
  [[ -z $leftover ]] && pass "fetch: no .yang leaves nothing" \
                     || fail "fetch: no .yang leaves nothing" "$leftover" "none" )

# fetch srlinux uses the v-tag and nests like the real repo
( make_sandbox; export PATH="$SANDBOX/bin:$PATH"; export TAR_STUB_NOS="srlinux"
  CACHE_DIR="$SANDBOX/yang"; CANON_VER="25.10.3"; REPO="nokia/srlinux-yang-models"
  REF=v25.10.3
  out=$(fetch_yang srlinux)
  assert_eq "fetch: srlinux release path" "$out" "$CACHE_DIR/srlinux/25.10.3"
  grep -q -- "tarball/v25.10.3" "$CURL_STUB_LOG" \
    && pass "fetch: srlinux used v-tag" || fail "fetch: srlinux used v-tag" "missing" "present"
  [[ -n $(find "$out" -name '*.yang' -print -quit) ]] \
    && pass "fetch: srlinux extracted yang" || fail "fetch: srlinux extracted yang" "none" "present" )

# an interrupted download (signal to the whole process group, like Ctrl-C) leaves no temp files
( make_e2e_sandbox; export CURL_STUB_SLEEP=30
  setsid bash "$SUT" sros 25.10.R4 > /dev/null 2>&1 &
  pid=$!
  cache="$HOME/.cache/nokia-sr/yang/sros"
  for _ in {1..50}; do
    [[ -n $(find "$cache" -name '25.10.R4.tar.*' -print -quit 2>/dev/null) ]] && break
    sleep 0.1
  done
  kill -TERM -- "-$pid"; wait "$pid"
  leftover=$(find "$cache" -mindepth 1 -print -quit 2>/dev/null)
  [[ -z $leftover ]] && pass "e2e: interrupted download leaves no temp files" \
                     || fail "e2e: interrupted download leaves no temp files" "$leftover" "none" )

# end-to-end: sros missing -> fetches -> prints path, exit 0
( make_e2e_sandbox
  out=$(bash "$SUT" sros 25.10.R4 2>/dev/null); rc=$?
  assert_eq "e2e: sros exit 0 on fetch" "$rc" "0"
  assert_eq "e2e: sros prints xdg path" "$out" "$HOME/.cache/nokia-sr/yang/sros/25.10.R4" )

# end-to-end: srlinux missing -> fetches -> prints path, exit 0
( make_e2e_sandbox; export TAR_STUB_NOS="srlinux"
  out=$(bash "$SUT" srlinux v25.10.3 2>/dev/null); rc=$?
  assert_eq "e2e: srlinux exit 0 on fetch" "$rc" "0"
  assert_eq "e2e: srlinux prints xdg path" "$out" "$HOME/.cache/nokia-sr/yang/srlinux/25.10.3" )

# end-to-end: already present -> prints path, does NOT call curl
( make_e2e_sandbox
  d="$HOME/.cache/nokia-sr/yang/sros/25.10.R4/YANG"; mkdir -p "$d"; printf 'module x { }\n' > "$d/x.yang"
  out=$(bash "$SUT" sros 25.10.R4 2>/dev/null); rc=$?
  assert_eq "e2e: exit 0 when present" "$rc" "0"
  assert_eq "e2e: returns existing path" "$out" "$HOME/.cache/nokia-sr/yang/sros/25.10.R4"
  [[ -s $CURL_STUB_LOG ]] && fail "e2e: skips curl when present" "called" "skipped" \
                          || pass "e2e: skips curl when present" )

# end-to-end: latest -> resolves newest tag, fetches, prints path
( make_e2e_sandbox
  export CURL_STUB_TAGS_JSON='[{"name":"sros_25.10.r4"},{"name":"sros_26.3.r3"}]'
  out=$(bash "$SUT" sros latest 2>/dev/null); rc=$?
  assert_eq "e2e: latest exit 0" "$rc" "0"
  assert_eq "e2e: latest resolves newest path" "$out" "$HOME/.cache/nokia-sr/yang/sros/26.3.R3" )

# latest: an unreachable API exits 1 with a clear error and downloads nothing
( make_e2e_sandbox; export CURL_STUB_TAGS_FAIL=1
  err=$(bash "$SUT" sros latest 2>&1 >/dev/null); rc=$?
  assert_eq "e2e: latest exit 1 when the API fails" "$rc" "1"
  case "$err" in
    *"could not resolve latest sros version"*) pass "e2e: latest reports the API failure" ;;
    *) fail "e2e: latest reports the API failure" "$err" "contains 'could not resolve latest sros version'" ;;
  esac
  grep -q -- "/tarball/" "$CURL_STUB_LOG" \
    && fail "e2e: latest API failure downloads nothing" "downloaded" "nothing" \
    || pass "e2e: latest API failure downloads nothing" )

# latest: no tag of the NOS's version shape -> resolve_latest returns 1
( make_sandbox; export PATH="$SANDBOX/bin:$PATH"
  export CURL_STUB_TAGS_JSON='[{"name":"junk"},{"name":"sros_23.10.r6-1"}]'
  set_repo sros
  if resolve_latest sros > /dev/null; then
    fail "latest: no matching tag returns 1" "found" "none"; else pass "latest: no matching tag returns 1"; fi )

# index: a fetch builds paths.csv from the gnmic JSON, one rule per line
( make_e2e_sandbox
  out=$(bash "$SUT" sros 25.10.R4 2>/dev/null); rc=$?
  assert_eq "index: sros exit 0" "$rc" "0"
  assert_eq "index: stdout is only the release dir" "$out" "$HOME/.cache/nokia-sr/yang/sros/25.10.R4"
  index="$out/paths.csv"
  assert_eq "index: header" "$(sed -n 1p "$index")" "path,flag,type,default,enum,if-feature,status"
  assert_eq "index: config leaf with its default, a status in a grouping, comment or string ignored" \
    "$(sed -n 2p "$index")" \
    "/configure/router[router-name=*]/interface[interface-name=*]/admin-state,rw,admin-state,enable,,,"
  assert_eq "index: a status on a list is found without the list keys" "$(sed -n 3p "$index")" \
    "/configure/system/bluetooth/module[cpm-slot=*]/provisioned-identifier,rw,string,,,,obsolete"
  assert_eq "index: a container status applies to its leaves" "$(sed -n 4p "$index")" \
    "/configure/system/bluetooth/passkey,rw,string,123456,,,obsolete"
  assert_eq "index: enum values, an enum status ignored" "$(sed -n 5p "$index")" \
    "/configure/system/management-interface/configuration-mode,rw,enumeration,,classic|mixed|model-driven,,"
  assert_eq "index: a choice status applies to its leaves" "$(sed -n 6p "$index")" \
    "/configure/system/motd,rw,string,,,,deprecated"
  assert_eq "index: state leaf flagged ro, with a quoted status" "$(sed -n 8p "$index")" \
    "/state/system/up-time,ro,uint64,,,,deprecated"
  assert_eq "index: a container with a leaf below is dropped" "$(sed -n 11p "$index")" \
    "/system/information/version,ro,string,,,,"
  assert_eq "index: a default with a comma is quoted" "$(sed -n 10p "$index")" \
    '/system/information/description,rw,string,"a, b",,,'
  assert_eq "index: a tools container is kept when only the config tree has a leaf below it" \
    "$(sed -n 12p "$index")" "/system/maintenance,tools,container,,,,"
  assert_eq "index: SR Linux tools leaves flagged tools" "$(sed -n 9p "$index")" \
    "/system/configuration/confirmed-accept/persist-id,tools,string,,,,"
  assert_eq "index: a container with no leaf below is kept, with its if-feature" "$(sed -n 7p "$index")" \
    "/interface[name=*]/subinterface[index=*]/vlan/encap/untagged,rw,container,,,srl_nokia-feat:bridged,"
  assert_eq "index: lists and OpenConfig nodes are dropped" "$(wc -l < "$index")" "13"
  tail -n +2 "$index" | LC_ALL=C sort -c 2>/dev/null && pass "index: rows sorted" \
    || fail "index: rows sorted" "unsorted" "sorted"
  grep -q -- "--file $out/YANG/nokia-combined/nokia-conf.yang --file $out/YANG/nokia-combined/nokia-state.yang" \
    "$GNMIC_STUB_LOG" && pass "index: sros indexes the conf and state trees" \
    || fail "index: sros indexes the conf and state trees" "$(cat "$GNMIC_STUB_LOG")" "conf and state modules"
  leftover=$(find "$out" -maxdepth 1 -name 'paths.csv.*' ! -name 'paths.csv.format' -print -quit)
  [[ -z $leftover ]] && pass "index: temp files removed" || fail "index: temp files removed" "$leftover" "none" )

( make_e2e_sandbox; export TAR_STUB_NOS="srlinux"
  out=$(bash "$SUT" srlinux 25.10.3 2>/dev/null)
  [[ -s $out/paths.csv ]] && pass "index: srlinux builds paths.csv" \
                          || fail "index: srlinux builds paths.csv" "missing" "present"
  grep -q -- "--dir $out/srlinux-yang-models --file $out/srlinux-yang-models/srl_nokia/models" "$GNMIC_STUB_LOG" \
    && pass "index: srlinux indexes the native modules" \
    || fail "index: srlinux indexes the native modules" "$(cat "$GNMIC_STUB_LOG")" "srl_nokia/models" )

# index: an SR Linux status statement is not indexed, so the build says so
( make_e2e_sandbox; export TAR_STUB_NOS="srlinux"
  out=$(bash "$SUT" --no-index srlinux 25.10.3 2>/dev/null)
  bash "$SUT" srlinux 25.10.3 > /dev/null 2> "$SANDBOX/err"
  grep -q "status column" "$SANDBOX/err" && fail "index: no status note without srlinux statuses" "noted" "silent" \
                                         || pass "index: no status note without srlinux statuses"
  rm "$out/paths.csv"
  printf 'module srl_nokia-old {\n  leaf old { status deprecated; type string; }\n}\n' \
    > "$out/srlinux-yang-models/srl_nokia/models/system/srl_nokia-old.yang"
  bash "$SUT" srlinux 25.10.3 > /dev/null 2> "$SANDBOX/err"
  grep -q "the status column of $out/paths.csv is empty" "$SANDBOX/err" && pass "index: srlinux status statements noted" \
    || fail "index: srlinux status statements noted" "$(cat "$SANDBOX/err")" "the status column ... is empty" )

# index: without gnmic, Docker runs the pinned gnmic image on the release mounted at /yang
( make_e2e_sandbox; export TAR_STUB_NOS="srlinux"
  filter_path gnmic docker
  mv "$SANDBOX/bin/gnmic" "$SANDBOX/gnmic-stub"
  cp "$TEST_DIR/docker-stub.sh" "$SANDBOX/bin/docker"; chmod +x "$SANDBOX/bin/docker"
  export GNMIC_STUB="$SANDBOX/gnmic-stub" DOCKER_STUB_LOG="$SANDBOX/docker.log"
  out=$(bash "$SUT" srlinux 25.10.3 2> "$SANDBOX/err"); rc=$?
  assert_eq "index: docker exit 0" "$rc" "0"
  assert_eq "index: docker builds the index" "$(sed -n 1p "$out/paths.csv")" "path,flag,type,default,enum,if-feature,status"
  grep -q -- "run --rm -v $out:/yang:ro ghcr.io/openconfig/gnmic:" "$DOCKER_STUB_LOG" \
    && pass "index: docker mounts the release at /yang" \
    || fail "index: docker mounts the release at /yang" "$(cat "$DOCKER_STUB_LOG")" "-v $out:/yang:ro"
  grep -q -- "--dir /yang/srlinux-yang-models --file /yang/srlinux-yang-models/srl_nokia/models" "$GNMIC_STUB_LOG" \
    && pass "index: docker paths are under /yang" \
    || fail "index: docker paths are under /yang" "$(cat "$GNMIC_STUB_LOG")" "/yang/srlinux-yang-models"
  grep -q "pulls ghcr.io/openconfig/gnmic:" "$SANDBOX/err" && pass "index: docker note names the image" \
    || fail "index: docker note names the image" "$(cat "$SANDBOX/err")" "pulls ghcr.io/openconfig/gnmic:" )

# index: a gnmic binary older than the pinned image is not used: Docker runs the image instead
( make_e2e_sandbox; export GNMIC_STUB_VERSION=0.44.0
  filter_path gnmic docker
  cp "$TEST_DIR/gnmic-stub.sh" "$SANDBOX/gnmic-stub"; chmod +x "$SANDBOX/gnmic-stub"
  cp "$TEST_DIR/docker-stub.sh" "$SANDBOX/bin/docker"; chmod +x "$SANDBOX/bin/docker"
  export GNMIC_STUB="$SANDBOX/gnmic-stub" DOCKER_STUB_LOG="$SANDBOX/docker.log"
  out=$(bash "$SUT" sros 25.10.R4 2>/dev/null)
  [[ -s $DOCKER_STUB_LOG ]] && pass "index: old gnmic falls back to docker" \
    || fail "index: old gnmic falls back to docker" "docker not run" "docker run"
  [[ -s $out/paths.csv ]] && pass "index: old gnmic, docker builds the index" \
    || fail "index: old gnmic, docker builds the index" "missing" "present" )

( make_e2e_sandbox; export GNMIC_STUB_VERSION=0.44.0
  filter_path gnmic docker
  out=$(bash "$SUT" sros 25.10.R4 2> "$SANDBOX/err")
  grep -q "install gnmic" "$SANDBOX/err" && pass "index: old gnmic without docker notes it" \
    || fail "index: old gnmic without docker notes it" "$(cat "$SANDBOX/err")" "install gnmic"
  [[ -e $out/paths.csv ]] && fail "index: old gnmic without docker writes no index" "written" "absent" \
                          || pass "index: old gnmic without docker writes no index" )

# index: a newer gnmic binary is used
( make_e2e_sandbox; export GNMIC_STUB_VERSION=0.50.0
  out=$(bash "$SUT" sros 25.10.R4 2>/dev/null)
  [[ -s $out/paths.csv ]] && pass "index: newer gnmic is used" || fail "index: newer gnmic is used" "missing" "present" )

# index: a cached release without an index gets one, without a download
( make_e2e_sandbox
  # The tar stub writes the models of a release, as an earlier download did.
  tar -C "$HOME/.cache/nokia-sr/yang/sros/25.10.R4"
  bash "$SUT" sros 25.10.R4 > /dev/null 2>&1
  [[ -s $HOME/.cache/nokia-sr/yang/sros/25.10.R4/paths.csv ]] \
    && pass "index: built for a cached release" || fail "index: built for a cached release" "missing" "present"
  [[ -s $CURL_STUB_LOG ]] && fail "index: cached release downloads nothing" "called" "skipped" \
                          || pass "index: cached release downloads nothing" )

# index: an existing index is not built again
( make_e2e_sandbox
  bash "$SUT" sros 25.10.R4 > /dev/null 2>&1
  : > "$GNMIC_STUB_LOG"
  bash "$SUT" sros 25.10.R4 > /dev/null 2>&1
  [[ -s $GNMIC_STUB_LOG ]] && fail "index: not rebuilt when present" "rebuilt" "kept" \
                           || pass "index: not rebuilt when present" )

# index: the format file records the format the index was built in
( make_e2e_sandbox
  out=$(bash "$SUT" sros 25.10.R4 2>/dev/null)
  assert_eq "index: format file holds INDEX_FORMAT" "$(cat "$out/paths.csv.format")" "${INDEX_FORMAT:-unset}" )

# index: an index with no format file, or another format, is built again
for format in none old; do
  ( make_e2e_sandbox
    out=$(bash "$SUT" sros 25.10.R4 2>/dev/null)
    printf 'stale\n' > "$out/paths.csv"
    if [[ $format == none ]]; then rm "$out/paths.csv.format"; else printf '0\n' > "$out/paths.csv.format"; fi
    : > "$GNMIC_STUB_LOG"
    bash "$SUT" sros 25.10.R4 > /dev/null 2>&1
    [[ -s $GNMIC_STUB_LOG ]] && pass "index: rebuilt when the format is $format" \
                             || fail "index: rebuilt when the format is $format" "kept" "rebuilt"
    assert_eq "index: stale content replaced ($format)" "$(sed -n 1p "$out/paths.csv")" \
      "path,flag,type,default,enum,if-feature,status"
    assert_eq "index: format file rewritten ($format)" "$(cat "$out/paths.csv.format")" "$INDEX_FORMAT" )
done

# index: a read-only release still prints its dir and exits 0, with or without an old index
for nos in sros srlinux; do
  for stale in no yes; do
    ( make_e2e_sandbox; export TAR_STUB_NOS=$nos
      version=25.10.R4; [[ $nos == srlinux ]] && version=25.10.3
      name="index: read-only $nos release, old index $stale"
      if (( EUID == 0 )); then pass "$name (skipped: root can write a read-only dir)"; exit 0; fi
      out=$(bash "$SUT" $nos $version 2>/dev/null)
      rm -f "$out/paths.csv.format"
      [[ $stale == no ]] && rm -f "$out/paths.csv"
      chmod a-w "$out"
      : > "$GNMIC_STUB_LOG"
      got=$(bash "$SUT" $nos $version 2> "$SANDBOX/err"); rc=$?
      chmod u+w "$out"
      assert_eq "$name: exit 0" "$rc" "0"
      assert_eq "$name: prints the release dir" "$got" "$out"
      [[ -s $GNMIC_STUB_LOG ]] && fail "$name: gnmic not run" "run" "not run" || pass "$name: gnmic not run"
      expected="the directory is read-only"; [[ $stale == yes ]] && expected="older format"
      grep -q "$expected" "$SANDBOX/err" && pass "$name: warns" \
        || fail "$name: warns" "$(cat "$SANDBOX/err")" "$expected" )
  done
done

# index: without gnmic and Docker, or without python3, the models are still returned, with a note
for missing in "gnmic docker" python3; do
  ( make_e2e_sandbox
    # shellcheck disable=SC2086  # one name per word
    filter_path $missing
    for tool in $missing; do rm -f "$SANDBOX/bin/$tool"; done
    name="index: no $missing"
    out=$(bash "$SUT" sros 25.10.R4 2> "$SANDBOX/err"); rc=$?
    assert_eq "$name: exit 0" "$rc" "0"
    assert_eq "$name: prints the release dir" "$out" "$HOME/.cache/nokia-sr/yang/sros/25.10.R4"
    expected="install gnmic"; [[ $missing == python3 ]] && expected="python3 is not installed"
    grep -q "$expected" "$SANDBOX/err" && pass "$name: note on stderr" \
      || fail "$name: note on stderr" "$(cat "$SANDBOX/err")" "$expected"
    [[ -e $out/paths.csv ]] && fail "$name: writes no index" "written" "absent" \
                            || pass "$name: writes no index" )
done

# index: a gnmic failure or an empty result keeps the models usable and writes no index
for mode in fail empty; do
  ( make_e2e_sandbox; export GNMIC_STUB_MODE=$mode
    out=$(bash "$SUT" sros 25.10.R4 2> "$SANDBOX/err"); rc=$?
    assert_eq "index: gnmic $mode exit 0" "$rc" "0"
    expected="gnmic could not build it"; [[ $mode == fail ]] && expected="Error: module not found"
    grep -q "warning: no paths.csv index .*: $expected" "$SANDBOX/err" && pass "index: gnmic $mode warns" \
      || fail "index: gnmic $mode warns" "$(cat "$SANDBOX/err")" "$expected"
    leftover=$(find "$out" -maxdepth 1 -name 'paths.csv*' -print -quit)
    [[ -z $leftover ]] && pass "index: gnmic $mode leaves no index file" \
                       || fail "index: gnmic $mode leaves no index file" "$leftover" "none" )
done

# several versions: one directory per release, in argument order, one download each
( make_e2e_sandbox
  out=$(bash "$SUT" sros 26.3.R1 22.10.R1 25.10.R4 2>/dev/null); rc=$?
  cache="$HOME/.cache/nokia-sr/yang/sros"
  assert_eq "multi: exit 0" "$rc" "0"
  assert_eq "multi: one dir per release, in argument order" "$out" \
    "$cache/26.3.R1"$'\n'"$cache/22.10.R1"$'\n'"$cache/25.10.R4"
  assert_eq "multi: one download per release" "$(grep -c -- /tarball/ "$CURL_STUB_LOG")" "3"
  for version in 26.3.R1 22.10.R1 25.10.R4; do
    [[ -s $cache/$version/paths.csv ]] && pass "multi: $version indexed" \
                                       || fail "multi: $version indexed" "missing" "present"
  done )

# several versions are fetched at the same time
( make_e2e_sandbox; export CURL_STUB_SLEEP=2
  start=$SECONDS
  bash "$SUT" sros 22.10.R1 23.10.R1 24.10.R1 > /dev/null 2>&1
  (( SECONDS - start < 5 )) && pass "multi: releases fetched in parallel" \
    || fail "multi: releases fetched in parallel" "$(( SECONDS - start )) s" "under 5 s" )

# more versions than MAX_JOBS: every release is still fetched and printed
( make_e2e_sandbox
  out=$(bash "$SUT" sros 21.10.R1 22.10.R1 23.10.R1 24.10.R1 25.10.R1 2>/dev/null); rc=$?
  assert_eq "multi: more than MAX_JOBS exit 0" "$rc" "0"
  assert_eq "multi: more than MAX_JOBS prints every release" "$(wc -l <<< "$out")" "5" )

# the same release twice, in two spellings, is fetched once and printed once
( make_e2e_sandbox
  out=$(bash "$SUT" sros 25.10.R4 25.10.r4 2>/dev/null)
  assert_eq "multi: duplicate printed once" "$out" "$HOME/.cache/nokia-sr/yang/sros/25.10.R4"
  assert_eq "multi: duplicate fetched once" "$(grep -c -- /tarball/ "$CURL_STUB_LOG")" "1" )

# latest given twice is resolved with one tags request
( make_e2e_sandbox
  export CURL_STUB_TAGS_JSON='[{"name":"sros_25.10.r4"},{"name":"sros_26.3.r3"}]'
  out=$(bash "$SUT" sros latest 25.10.R4 latest 2>/dev/null)
  assert_eq "multi: latest and a version" "$out" \
    "$HOME/.cache/nokia-sr/yang/sros/26.3.R3"$'\n'"$HOME/.cache/nokia-sr/yang/sros/25.10.R4"
  assert_eq "multi: latest resolved once" "$(grep -c -- /tags "$CURL_STUB_LOG")" "1" )

# one failed release: exit 1, the error names it, the other releases are still printed
( make_e2e_sandbox; export CURL_STUB_FAIL_REFS="sros_23.10.r1"
  out=$(bash "$SUT" sros 22.10.R1 23.10.R1 24.10.R1 2> "$SANDBOX/err"); rc=$?
  cache="$HOME/.cache/nokia-sr/yang/sros"
  assert_eq "multi: a failed release exits 1" "$rc" "1"
  assert_eq "multi: the other releases are printed" "$out" "$cache/22.10.R1"$'\n'"$cache/24.10.R1"
  grep -q "failed to fetch sros YANG for 23.10.R1" "$SANDBOX/err" && pass "multi: error names the failed release" \
    || fail "multi: error names the failed release" "$(cat "$SANDBOX/err")" "failed to fetch sros YANG for 23.10.R1" )

# a bad version among several exits 2 before any download
( make_e2e_sandbox
  bash "$SUT" sros 25.10.R4 garbage > /dev/null 2>&1; rc=$?
  assert_eq "multi: a bad version exits 2" "$rc" "2"
  [[ -s $CURL_STUB_LOG ]] && fail "multi: a bad version downloads nothing" "downloaded" "nothing" \
                          || pass "multi: a bad version downloads nothing" )

# an interrupt of the script alone also stops its jobs and leaves no temp files
( make_e2e_sandbox; export CURL_STUB_SLEEP=30
  bash "$SUT" sros 25.10.R4 26.3.R1 > /dev/null 2>&1 &
  pid=$!
  cache="$HOME/.cache/nokia-sr/yang/sros"
  for _ in {1..50}; do
    (( $(find "$cache" -name '*.tar.*' 2>/dev/null | wc -l) == 2 )) && break
    sleep 0.1
  done
  start=$SECONDS
  kill -TERM "$pid"; wait "$pid"; rc=$?
  assert_eq "multi: interrupted run exits 143" "$rc" "143"
  (( SECONDS - start < 10 )) && pass "multi: interrupt stops the downloads" \
    || fail "multi: interrupt stops the downloads" "$(( SECONDS - start )) s" "under 10 s"
  leftover=$(find "$cache" -mindepth 1 -print -quit 2>/dev/null)
  [[ -z $leftover ]] && pass "multi: interrupted run leaves no temp files" \
                     || fail "multi: interrupted run leaves no temp files" "$leftover" "none" )

# --no-index: the models are fetched, gnmic does not run, and no index is written
( make_e2e_sandbox
  out=$(bash "$SUT" --no-index sros 25.10.R4 26.3.R1 2>/dev/null); rc=$?
  assert_eq "no-index: exit 0" "$rc" "0"
  assert_eq "no-index: prints the release dirs" "$(wc -l <<< "$out")" "2"
  [[ -s $GNMIC_STUB_LOG ]] && fail "no-index: gnmic not run" "run" "not run" || pass "no-index: gnmic not run"
  leftover=$(find "$HOME/.cache/nokia-sr/yang/sros" -name 'paths.csv*' -print -quit)
  [[ -z $leftover ]] && pass "no-index: no index written" || fail "no-index: no index written" "$leftover" "none" )

# --no-index after the arguments, on a cached release: no download and the existing index is kept
( make_e2e_sandbox
  out=$(bash "$SUT" sros 25.10.R4 2>/dev/null)
  : > "$GNMIC_STUB_LOG"; : > "$CURL_STUB_LOG"
  printf '0\n' > "$out/paths.csv.format"
  bash "$SUT" sros 25.10.R4 --no-index > /dev/null 2>&1
  [[ -s $GNMIC_STUB_LOG || -s $CURL_STUB_LOG ]] && fail "no-index: cached release untouched" "run" "untouched" \
                                                || pass "no-index: cached release untouched"
  [[ -s $out/paths.csv ]] && pass "no-index: existing index kept" || fail "no-index: existing index kept" "removed" "kept" )

# --list: cached releases only, oldest first; temp dirs and dirs without .yang are skipped
( make_e2e_sandbox
  cache="$HOME/.cache/nokia-sr/yang/sros"
  for version in 26.3.R1 24.10.R10 24.10.R9 22.10.R1 25.10.R4.tmp.123; do
    mkdir -p "$cache/$version/YANG"; printf 'module x { }\n' > "$cache/$version/YANG/x.yang"
  done
  mkdir -p "$cache/25.10.R1"
  out=$(bash "$SUT" --list sros 2>/dev/null); rc=$?
  assert_eq "list: exit 0" "$rc" "0"
  assert_eq "list: cached releases, oldest first" "$out" \
    "22.10.R1"$'\n'"24.10.R9"$'\n'"24.10.R10"$'\n'"26.3.R1"
  [[ -s $CURL_STUB_LOG || -s $GNMIC_STUB_LOG ]] && fail "list: downloads and indexes nothing" "run" "nothing" \
                                                || pass "list: downloads and indexes nothing" )

# --list: an empty cache prints nothing; NOKIA_SR_YANG_DIR is the cache
( make_e2e_sandbox
  out=$(bash "$SUT" --list srlinux 2>/dev/null); rc=$?
  assert_eq "list: empty cache exit 0" "$rc" "0"
  assert_eq "list: empty cache prints nothing" "$out" ""
  export NOKIA_SR_YANG_DIR="$SANDBOX/other"
  mkdir -p "$NOKIA_SR_YANG_DIR/srlinux/25.10.3/srl_nokia"; printf 'module x { }\n' > "$NOKIA_SR_YANG_DIR/srlinux/25.10.3/srl_nokia/x.yang"
  assert_eq "list: NOKIA_SR_YANG_DIR is listed" "$(bash "$SUT" --list srlinux 2>/dev/null)" "25.10.3" )

# --list takes the nos only
for list_args in "--list" "--list sros 25.10.R4" "--list frobnos"; do
  ( make_e2e_sandbox
    # shellcheck disable=SC2086  # one argument per word
    bash "$SUT" $list_args > /dev/null 2>&1; rc=$?
    assert_eq "list: exit 2 on '$list_args'" "$rc" "2" )
done

# an unknown option exits 2 with the usage
( make_e2e_sandbox; err=$(bash "$SUT" --frob sros 25.10.R4 2>&1 >/dev/null); rc=$?
  assert_eq "e2e: exit 2 on an unknown option" "$rc" "2"
  case "$err" in
    *"unknown option '--frob'"*"Usage: ensure-yang.sh"*) pass "e2e: unknown option names it and prints usage" ;;
    *) fail "e2e: unknown option names it and prints usage" "$err" "unknown option and usage" ;;
  esac )

# bad version -> exit 2
( make_e2e_sandbox; out=$(bash "$SUT" sros garbage 2>/dev/null); rc=$?
  assert_eq "e2e: exit 2 on bad version" "$rc" "2" )

# bare sros version (no revision) -> exit 2
( make_e2e_sandbox; bash "$SUT" sros 25.10 > /dev/null 2>&1; rc=$?
  assert_eq "e2e: exit 2 on bare sros version" "$rc" "2" )

# unknown nos -> exit 2
( make_e2e_sandbox; bash "$SUT" frobnos 25.10.R4 > /dev/null 2>&1; rc=$?
  assert_eq "e2e: exit 2 on unknown nos" "$rc" "2" )

# missing args -> exit 2, usage on stderr
( make_e2e_sandbox; bash "$SUT" sros > /dev/null 2>&1; rc=$?
  assert_eq "e2e: exit 2 on missing version" "$rc" "2" )
( make_e2e_sandbox; err=$(bash "$SUT" 2>&1 >/dev/null); rc=$?
  assert_eq "e2e: exit 2 on no args" "$rc" "2"
  case "$err" in
    *"Usage: ensure-yang.sh"*) pass "e2e: no args prints usage on stderr" ;;
    *) fail "e2e: no args prints usage on stderr" "$err" "contains 'Usage: ensure-yang.sh'" ;;
  esac )

# --help / -h -> usage on stdout, exit 0
( make_e2e_sandbox; out=$(bash "$SUT" --help); rc=$?
  assert_eq "e2e: --help exits 0" "$rc" "0"
  case "$out" in
    *"Usage: ensure-yang.sh"*) pass "e2e: --help prints usage" ;;
    *) fail "e2e: --help prints usage" "$out" "contains 'Usage: ensure-yang.sh'" ;;
  esac )
( make_e2e_sandbox; bash "$SUT" -h > /dev/null; rc=$?
  assert_eq "e2e: -h exits 0" "$rc" "0" )

# GITHUB_TOKEN -> Authorization header on every GitHub request
( make_e2e_sandbox; export GITHUB_TOKEN="t0ken"
  bash "$SUT" sros 25.10.R4 > /dev/null 2>&1
  grep -q -- "Authorization: Bearer t0ken" "$CURL_STUB_LOG" \
    && pass "e2e: token sent as Authorization header" \
    || fail "e2e: token sent as Authorization header" "missing" "present" )

# no token -> no Authorization header
( make_e2e_sandbox
  bash "$SUT" sros 25.10.R4 > /dev/null 2>&1
  grep -q -- "Authorization:" "$CURL_STUB_LOG" \
    && fail "e2e: no Authorization header without token" "present" "absent" \
    || pass "e2e: no Authorization header without token" )

# relative cache dir is rejected (rm -rf safety guard)
( make_e2e_sandbox; export NOKIA_SR_YANG_DIR="relative/cache"
  bash "$SUT" sros 25.10.R4 > /dev/null 2>&1; rc=$?
  assert_eq "e2e: exit 2 on relative cache dir" "$rc" "2" )

# root '/' cache dir is rejected (rm -rf safety guard)
( make_e2e_sandbox; export NOKIA_SR_YANG_DIR="/"
  bash "$SUT" sros 25.10.R4 > /dev/null 2>&1; rc=$?
  assert_eq "e2e: exit 2 on root cache dir" "$rc" "2" )

# total download failure surfaces a diagnostic and exits 1
( make_e2e_sandbox
  export CURL_STUB_FAIL_REFS="sros_25.10.r4"
  err=$(bash "$SUT" sros 25.10.R4 2>&1 >/dev/null); rc=$?
  assert_eq "e2e: exit 1 when all downloads fail" "$rc" "1"
  case "$err" in
    *"failed to fetch"*) pass "e2e: surfaces fetch error" ;;
    *) fail "e2e: surfaces fetch error" "$err" "contains 'failed to fetch'" ;;
  esac
  case "$err" in
    *"curl:"*"404"*) pass "e2e: surfaces curl's real error" ;;
    *) fail "e2e: surfaces curl's real error" "$err" "contains curl 404" ;;
  esac )

echo
FAILS=$(wc -l < "$FAIL_FLAG")
if (( FAILS > 0 )); then
  printf '%d test(s) failed\n' "$FAILS"; exit 1
fi
echo "all tests passed"
