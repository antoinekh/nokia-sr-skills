#!/bin/bash
# Fake tar for offline tests. Simulates extraction of the downloaded tarball by
# writing a .yang file under the directory given by -C, nested like the real
# repos. Honours $TAR_STUB_NOS (sros under YANG/, srlinux under
# srlinux-yang-models/srl_nokia/models/). The tarball file (-f) is ignored.
# $TAR_STUB_MODE=fail exits 2 like a corrupt archive; =empty extracts no .yang file.
dir=""
while (( $# )); do
  case "$1" in
    -C) dir=$2; shift 2 ;;
    *)  shift ;;
  esac
done

[[ -z $dir ]] && exit 0
case "${TAR_STUB_MODE:-}" in
  fail)
    echo "tar: This does not look like a tar archive" >&2
    exit 2
    ;;
  empty)
    mkdir -p "$dir/docs"
    printf 'readme\n' > "$dir/docs/README.md"
    exit 0
    ;;
esac
case "${TAR_STUB_NOS:-sros}" in
  srlinux)
    sub="$dir/srlinux-yang-models/srl_nokia/models/system"
    mkdir -p "$sub"
    # Both if-feature shapes of the real models: one line, and a statement split over lines.
    printf 'module srl_nokia-system {\n  container system {\n    if-feature "not srl-feat:a";\n    if-feature\n      "srl-feat:b or\n       srl-feat:c";\n  }\n}\n' \
      > "$sub/srl_nokia-system.yang"
    ;;
  *)
    sub="$dir/YANG/nokia-combined"
    mkdir -p "$sub"
    # One status for each rule of the index: on a container, on a choice, on an enum, in a grouping,
    # in a comment and in a quoted string.
    cat > "$sub/nokia-conf.yang" << 'EOF'
module nokia-conf {
  container configure {
    description "A brace { and a status obsolete; in a string";
    // status obsolete; in a comment
    list router {
      key "router-name";
      list interface {
        key "interface-name";
        leaf admin-state { type string; }
      }
    }
    container system {
      container management-interface {
        leaf configuration-mode {
          type enumeration {
            enum classic { status obsolete; }
            enum mixed;
            enum model-driven;
          }
        }
      }
      container bluetooth {
        status obsolete;
        leaf passkey { type string; }
        list module {
          key "cpm-slot";
          leaf provisioned-identifier { type string; }
        }
      }
      choice banner {
        status deprecated;
        case text {
          leaf motd { type string; }
        }
      }
    }
  }
  grouping admin-state {
    leaf admin-state { status obsolete; type string; }
  }
}
EOF
    cat > "$sub/nokia-state.yang" << 'EOF'
module nokia-state {
  container state {
    container system {
      leaf up-time { status "deprecated"; type uint64; }
    }
  }
}
EOF
    ;;
esac
exit 0
