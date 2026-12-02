#!/usr/bin/env bash
# agy-devteam installer — installs the agy-devteam plugin for Google Antigravity App (macOS / Linux).
# Package layout expected relative to this script: ../plugins/agy-devteam
# Compatible with macOS default Bash 3.2+ and Linux Bash 4/5+.
# Usage: install.sh [--global | --project [path]] [--roles id,id...] [--force]
#                   [--uninstall [--roles id,id...]] [--help]

set -euo pipefail

SCRIPT_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
PROJECT_ROOT="$(cd -- "$SCRIPT_DIR/.." && pwd)"
SOURCE_PLUGIN_DIR="$PROJECT_ROOT/plugins/agy-devteam"
MANIFEST_NAME=".agy-devteam-manifest.sha256"

CORE_FILES=(
  "plugin.json"
  "README.md"
  "assets/logo.svg"
  "rules/AGENTS.md"
  "skills/devteam/SKILL.md"
)

SCOPE=""
PROJECT_DIR=""
ROLES_SPECIFIED=0
UNINSTALL=0
FORCE=0
SCOPE_ROOT=""
PLUGIN_DIR=""
ALL_ROLES=()
ROLE_DESC=()
REQUESTED=()
SELECTED=()
MANIFEST_WORK_FILE=""

cleanup() {
  if [[ -n "${MANIFEST_WORK_FILE:-}" && -f "$MANIFEST_WORK_FILE" ]]; then
    rm -f "$MANIFEST_WORK_FILE"
  fi
}
trap cleanup EXIT

usage() {
  cat <<'EOF'
Usage: install.sh [--global | --project [path]] [--roles id,id...] [--force]
                  [--uninstall [--roles id,id...]] [--help]

Installs or uninstalls the agy-devteam plugin for Google Antigravity App.
  --global          Install to ~/.gemini/config/plugins/agy-devteam
  --project [path]  Install to <path>/.agents/plugins/agy-devteam (default: current directory)
  --roles id,id...  Comma-separated roles (e.g. lead,reviewer,tester or devteam-lead)
  --force           Overwrite modified files without prompting
  --uninstall       Safely uninstall the plugin (or only specified --roles)
  --help            Show this help

Without scope flags in an interactive terminal, the installer prompts interactively.
EOF
}

is_interactive() {
  [[ -t 0 ]]
}

sha256_file() {
  local f="$1"
  if command -v sha256sum >/dev/null 2>&1; then
    sha256sum "$f" | awk '{print tolower($1)}'
  elif command -v shasum >/dev/null 2>&1; then
    shasum -a 256 "$f" | awk '{print tolower($1)}'
  elif command -v openssl >/dev/null 2>&1; then
    openssl dgst -sha256 "$f" | awk '{print tolower($NF)}'
  else
    echo "error: sha256sum, shasum, or openssl is required" >&2
    exit 1
  fi
}

resolve_role_id() {
  local raw="$1"
  local id
  id="$(printf '%s' "$raw" | sed 's/^[[:space:]]*//;s/[[:space:]]*$//')"
  if [[ -z "$id" ]]; then
    echo "error: empty role id in --roles" >&2
    exit 1
  fi
  if [[ ! "$id" =~ ^[A-Za-z0-9][A-Za-z0-9_-]*$ ]]; then
    echo "error: invalid role id '$id' in --roles" >&2
    exit 1
  fi
  if [[ "$id" != devteam-* ]]; then
    id="devteam-$id"
  fi
  printf '%s' "$id"
}

parse_role_ids() {
  local raw="$1"
  local part id existing
  REQUESTED=()
  IFS=',' read -r -a parts <<< "$raw"
  for part in "${parts[@]}"; do
    id="$(resolve_role_id "$part")"
    local dup=0
    if [[ ${#REQUESTED[@]} -gt 0 ]]; then
      for existing in "${REQUESTED[@]}"; do
        if [[ "$existing" == "$id" ]]; then
          dup=1
          break
        fi
        if [[ "$(printf '%s' "$existing" | tr '[:upper:]' '[:lower:]')" == "$(printf '%s' "$id" | tr '[:upper:]' '[:lower:]')" ]]; then
          echo "error: conflicting role ID casing in --roles: $id" >&2
          exit 1
        fi
      done
    fi
    if [[ $dup -eq 0 ]]; then
      REQUESTED+=("$id")
    fi
  done
}

load_roles() {
  local agents_src="$SOURCE_PLUGIN_DIR/agents"
  if [[ ! -d "$agents_src" ]]; then
    echo "error: source agents directory not found: $agents_src" >&2
    exit 1
  fi
  ALL_ROLES=()
  ROLE_DESC=()
  local f base d
  while IFS= read -r f; do
    base="$(basename "$f" .md)"
    d="$(sed -n 's/^description:[[:space:]]*//p' "$f" | head -n 1)"
    ALL_ROLES+=("$base")
    ROLE_DESC+=("$d")
  done < <(find "$agents_src" -maxdepth 1 -type f -name 'devteam-*.md' | LC_ALL=C sort)

  if [[ ${#ALL_ROLES[@]} -eq 0 ]]; then
    echo "error: no agent files (devteam-*.md) found in $agents_src" >&2
    exit 1
  fi
}

resolve_scope() {
  local global_base="$HOME/.gemini/config/plugins"
  if [[ -z "$SCOPE" ]]; then
    if ! is_interactive; then
      echo "error: no scope selected (use --global or --project)" >&2
      exit 1
    fi
    local ans
    read -r -p "Install scope - [g]lobal ($global_base/agy-devteam) or [p]roject (.agents/plugins/agy-devteam)? " ans
    case "$ans" in
      g|G*) SCOPE="global" ;;
      p|P*) SCOPE="project" ;;
      *) echo "error: no scope selected (use --global or --project)" >&2; exit 1 ;;
    esac
  fi

  if [[ "$SCOPE" == "global" ]]; then
    SCOPE_ROOT="$(cd -- "$HOME" && pwd -P)"
    PLUGIN_DIR="$SCOPE_ROOT/.gemini/config/plugins/agy-devteam"
  else
    if [[ -z "$PROJECT_DIR" ]] && is_interactive; then
      local p
      read -r -p "Project path [Enter = current directory]: " p
      p="$(printf '%s' "$p" | sed 's/^[[:space:]]*//;s/[[:space:]]*$//')"
      if [[ "$p" == "~" ]]; then
        p="$HOME"
      elif [[ "$p" == "~/"* ]]; then
        p="$HOME/${p#~/}"
      fi
      if [[ -n "$p" ]]; then
        PROJECT_DIR="$p"
      fi
    fi
    local proj="${PROJECT_DIR:-$PWD}"
    if [[ ! -d "$proj" ]]; then
      echo "error: project path does not exist: $proj" >&2
      exit 1
    fi
    SCOPE_ROOT="$(cd -- "$proj" && pwd -P)"
    PLUGIN_DIR="$SCOPE_ROOT/.agents/plugins/agy-devteam"
  fi
}

assert_safe_plugin_dir() {
  local components
  if [[ "$SCOPE" == "global" ]]; then
    components=(".gemini" "config" "plugins" "agy-devteam")
  else
    components=(".agents" "plugins" "agy-devteam")
  fi

  if [[ ! -d "$SCOPE_ROOT" || -L "$SCOPE_ROOT" ]]; then
    echo "error: unsafe root directory: $SCOPE_ROOT" >&2
    exit 1
  fi

  local cur="$SCOPE_ROOT" c
  for c in "${components[@]}"; do
    cur="$cur/$c"
    if [[ -e "$cur" || -L "$cur" ]]; then
      if [[ -L "$cur" || ! -d "$cur" ]]; then
        echo "error: unsafe plugin directory: $cur" >&2
        exit 1
      fi
    fi
  done
}

assert_safe_target_path() {
  local rel="$1"
  local cur="$PLUGIN_DIR"
  local IFS='/'
  read -r -a parts <<< "$rel"
  local i last=$((${#parts[@]} - 1))
  for ((i = 0; i < ${#parts[@]}; i++)); do
    cur="$cur/${parts[$i]}"
    if [[ -L "$cur" ]]; then
      echo "error: unsafe symlink: $cur" >&2
      exit 1
    fi
    if [[ -e "$cur" ]]; then
      if [[ $i -eq $last && -d "$cur" ]]; then
        echo "error: expected file but found directory: $cur" >&2
        exit 1
      fi
      if [[ $i -lt $last && ! -d "$cur" ]]; then
        echo "error: expected directory but found file: $cur" >&2
        exit 1
      fi
    fi
  done
}

init_manifest_work() {
  if [[ -z "$MANIFEST_WORK_FILE" ]]; then
    MANIFEST_WORK_FILE="$(mktemp "${TMPDIR:-/tmp}/agy-devteam-work.XXXXXX")"
  fi
  : > "$MANIFEST_WORK_FILE"
}

read_manifest() {
  init_manifest_work
  local m="$PLUGIN_DIR/$MANIFEST_NAME"
  if [[ ! -e "$m" && ! -L "$m" ]]; then
    return
  fi
  if [[ -L "$m" || ! -f "$m" ]]; then
    echo "error: unsafe manifest file: $m" >&2
    exit 1
  fi
  local line
  while IFS= read -r line || [[ -n "$line" ]]; do
    line="${line%$'\r'}"
    [[ -z "$line" ]] && continue
    if [[ "$line" =~ ^agy-devteam-v1\ ([0-9a-f]{64})\ (.+)$ ]]; then
      manifest_set "${BASH_REMATCH[2]}" "${BASH_REMATCH[1]}"
    fi
  done < "$m"
}

manifest_get() {
  local rel="$1"
  awk -v k="$rel" '
    $1 == "agy-devteam-v1" {
      path = substr($0, 81)
      if (path == k) { print $2; exit }
    }
  ' "$MANIFEST_WORK_FILE"
}

manifest_set() {
  local rel="$1"
  local hash="$2"
  local tmp
  tmp="$(mktemp "${TMPDIR:-/tmp}/agy-devteam-mset.XXXXXX")"
  awk -v k="$rel" '
    $1 == "agy-devteam-v1" {
      path = substr($0, 81)
      if (path != k) print $0
    }
  ' "$MANIFEST_WORK_FILE" > "$tmp"
  printf 'agy-devteam-v1 %s %s\n' "$hash" "$rel" >> "$tmp"
  LC_ALL=C sort -k3 "$tmp" > "$MANIFEST_WORK_FILE"
  rm -f "$tmp"
}

manifest_del() {
  local rel="$1"
  local tmp
  tmp="$(mktemp "${TMPDIR:-/tmp}/agy-devteam-mdel.XXXXXX")"
  awk -v k="$rel" '
    $1 == "agy-devteam-v1" {
      path = substr($0, 81)
      if (path != k) print $0
    }
  ' "$MANIFEST_WORK_FILE" > "$tmp"
  mv -f "$tmp" "$MANIFEST_WORK_FILE"
}

manifest_keys() {
  awk '$1 == "agy-devteam-v1" { print substr($0, 81) }' "$MANIFEST_WORK_FILE" | LC_ALL=C sort
}

write_manifest() {
  local m="$PLUGIN_DIR/$MANIFEST_NAME"
  assert_safe_plugin_dir
  if [[ ! -s "$MANIFEST_WORK_FILE" ]]; then
    rm -f "$m"
    return
  fi
  local tmp
  tmp="$(mktemp "$PLUGIN_DIR/.agy-devteam-manifest.tmp.XXXXXX")"
  LC_ALL=C sort -k3 "$MANIFEST_WORK_FILE" > "$tmp"
  mv -f "$tmp" "$m"
}

show_role_menu() {
  echo "Available roles:"
  local i
  for ((i = 0; i < ${#ALL_ROLES[@]}; i++)); do
    printf "  %2d) %-21s %s\n" $((i + 1)) "${ALL_ROLES[$i]}" "${ROLE_DESC[$i]}"
  done
}

parse_selection() {
  SELECTED=()
  if [[ $ROLES_SPECIFIED -eq 1 ]]; then
    local id r found
    for id in "${REQUESTED[@]}"; do
      found=0
      for r in "${ALL_ROLES[@]}"; do
        if [[ "$r" == "$id" ]]; then
          SELECTED+=("$r")
          found=1
          break
        fi
      done
      if [[ $found -eq 0 ]]; then
        echo "error: unknown role '$id'. valid roles: ${ALL_ROLES[*]}" >&2
        exit 1
      fi
    done
    return
  fi

  if ! is_interactive; then
    echo "non-interactive: installing all roles (use --roles to choose)"
    SELECTED=("${ALL_ROLES[@]}")
    return
  fi

  show_role_menu
  local input
  read -r -p "Select roles by number (e.g. 1,3,5) or press Enter for all: " input
  input="${input// /}"
  if [[ -z "$input" || "$(printf '%s' "$input" | tr '[:upper:]' '[:lower:]')" == "all" ]]; then
    SELECTED=("${ALL_ROLES[@]}")
    return
  fi

  local n role existing dup
  IFS=',' read -r -a nums <<< "$input"
  for n in "${nums[@]}"; do
    if [[ ! "$n" =~ ^[0-9]+$ ]]; then
      echo "error: invalid selection: $n" >&2
      exit 1
    fi
    if ((n < 1 || n > ${#ALL_ROLES[@]})); then
      echo "error: selection out of range: $n" >&2
      exit 1
    fi
    role="${ALL_ROLES[$((n - 1))]}"
    dup=0
    if [[ ${#SELECTED[@]} -gt 0 ]]; then
      for existing in "${SELECTED[@]}"; do
        if [[ "$existing" == "$role" ]]; then
          dup=1
          break
        fi
      done
    fi
    if [[ $dup -eq 0 ]]; then
      SELECTED+=("$role")
    fi
  done
}

copy_plugin_file() {
  local rel="$1"
  local src="$SOURCE_PLUGIN_DIR/$rel"
  local dst="$PLUGIN_DIR/$rel"
  if [[ ! -f "$src" ]]; then
    echo "error: missing source file: $src" >&2
    exit 1
  fi

  assert_safe_plugin_dir
  assert_safe_target_path "$rel"

  local src_hash dst_hash
  src_hash="$(sha256_file "$src")"

  if [[ -e "$dst" ]]; then
    dst_hash="$(sha256_file "$dst")"
    if [[ "$dst_hash" == "$src_hash" ]]; then
      manifest_set "$rel" "$src_hash"
      echo "  ${rel}: already installed, skipped"
      return
    fi
    local overwrite=0
    if [[ $FORCE -eq 1 ]]; then
      overwrite=1
    elif is_interactive; then
      local ans
      read -r -p "  ${rel}: modified at destination, overwrite? [y/N] " ans
      if [[ "$ans" =~ ^[yY]$ ]]; then
        overwrite=1
      fi
    fi
    if [[ $overwrite -eq 0 ]]; then
      echo "  ${rel}: skipped (kept existing modified file)"
      return
    fi
  fi

  local dst_dir
  dst_dir="$(dirname "$dst")"
  mkdir -p "$dst_dir"
  assert_safe_plugin_dir
  assert_safe_target_path "$rel"

  local tmp
  tmp="$(mktemp "$dst_dir/.agy-devteam-write.XXXXXX")"
  cp "$src" "$tmp"
  mv -f "$tmp" "$dst"
  manifest_set "$rel" "$src_hash"
  echo "  ${rel}: installed"
}

remove_empty_dirs() {
  local dir="$1"
  [[ -d "$dir" && ! -L "$dir" ]] || return 0
  local sub
  while IFS= read -r -d '' sub; do
    remove_empty_dirs "$sub"
  done < <(find "$dir" -mindepth 1 -maxdepth 1 -type d ! -type l -print0)
  rmdir "$dir" 2>/dev/null || true
}

array_contains() {
  local needle="$1"
  shift
  local item
  for item in "$@"; do
    if [[ "$item" == "$needle" ]]; then
      return 0
    fi
  done
  return 1
}

remove_plugin() {
  assert_safe_plugin_dir
  if [[ ! -e "$PLUGIN_DIR" ]]; then
    echo "nothing to uninstall at $PLUGIN_DIR"
    return
  fi

  read_manifest
  local targets=()

  if [[ $ROLES_SPECIFIED -eq 1 ]]; then
    local id rel expected_val
    for id in "${REQUESTED[@]}"; do
      rel="agents/$id.md"
      expected_val="$(manifest_get "$rel")"
      if [[ ! -f "$SOURCE_PLUGIN_DIR/$rel" && ! -e "$PLUGIN_DIR/$rel" && -z "$expected_val" ]]; then
        echo "error: unknown role '$id' (not packaged or installed in this scope)" >&2
        exit 1
      fi
      if [[ ${#targets[@]} -eq 0 ]] || ! array_contains "$rel" "${targets[@]}"; then
        targets+=("$rel")
      fi
    done
  else
    local k
    while IFS= read -r k; do
      [[ -z "$k" ]] && continue
      targets+=("$k")
    done < <(manifest_keys)

    if [[ -d "$PLUGIN_DIR/agents" && ! -L "$PLUGIN_DIR/agents" ]]; then
      local f rel
      while IFS= read -r f; do
        rel="agents/$(basename "$f")"
        if [[ ${#targets[@]} -eq 0 ]] || ! array_contains "$rel" "${targets[@]}"; then
          targets+=("$rel")
        fi
      done < <(find "$PLUGIN_DIR/agents" -maxdepth 1 -type f -name 'devteam-*.md' | LC_ALL=C sort)
    fi
  fi

  local kept=()
  local rel full current_hash expected automatic remove reason ans
  if [[ ${#targets[@]} -gt 0 ]]; then
    for rel in "${targets[@]}"; do
      [[ -z "$rel" ]] && continue
      full="$PLUGIN_DIR/$rel"
      if [[ ! -e "$full" && ! -L "$full" ]]; then
        manifest_del "$rel"
        echo "  ${rel}: not installed"
        continue
      fi
      if [[ -L "$full" || ! -f "$full" ]]; then
        kept+=("${rel}: not a regular file")
        continue
      fi
      current_hash="$(sha256_file "$full")"
      expected="$(manifest_get "$rel")"
      automatic=0
      if [[ -n "$expected" && "$current_hash" == "$expected" ]]; then
        automatic=1
      fi
      remove=0
      if [[ $automatic -eq 1 || $FORCE -eq 1 ]]; then
        remove=1
      fi
      if [[ -n "$expected" ]]; then
        reason="modified since installation"
      else
        reason="no valid install record (custom or manual install)"
      fi
      if [[ $remove -eq 0 ]] && is_interactive; then
        read -r -p "  ${rel}: ${reason}; delete? [y/N] " ans
        if [[ "$ans" =~ ^[yY]$ ]]; then
          remove=1
        fi
      fi
      if [[ $remove -eq 0 ]]; then
        kept+=("${rel}: ${reason}")
        continue
      fi
      assert_safe_target_path "$rel"
      rm -f "$full"
      manifest_del "$rel"
      echo "  ${rel}: removed"
    done
  fi

  write_manifest

  if [[ ${#kept[@]} -gt 0 ]]; then
    echo "Kept files:"
    local entry
    for entry in "${kept[@]}"; do
      echo "  $entry"
    done
  fi

  if [[ $ROLES_SPECIFIED -eq 0 ]]; then
    remove_empty_dirs "$PLUGIN_DIR"
    if [[ ! -e "$PLUGIN_DIR" ]]; then
      echo "removed $PLUGIN_DIR"
    fi
  else
    remove_empty_dirs "$PLUGIN_DIR/agents"
  fi
}

main() {
  while [[ $# -gt 0 ]]; do
    case "$1" in
      --global|-Global|-global)
        SCOPE="global"
        shift
        ;;
      --project|-Project|-project)
        SCOPE="project"
        if [[ $# -gt 1 && "$2" != -* ]]; then
          PROJECT_DIR="$2"
          shift 2
        else
          shift
        fi
        ;;
      --roles|-Roles|-roles)
        if [[ $# -lt 2 ]]; then
          echo "error: --roles requires an argument" >&2
          exit 1
        fi
        parse_role_ids "$2"
        ROLES_SPECIFIED=1
        shift 2
        ;;
      --force|-Force|-force)
        FORCE=1
        shift
        ;;
      --uninstall|-Uninstall|-uninstall)
        UNINSTALL=1
        shift
        ;;
      --help|-Help|-help|-h)
        usage
        exit 0
        ;;
      *)
        echo "error: unknown argument: $1" >&2
        exit 1
        ;;
    esac
  done

  resolve_scope
  if [[ $UNINSTALL -eq 1 ]]; then
    remove_plugin
    echo "done."
    exit 0
  fi

  load_roles
  parse_selection
  if [[ ${#SELECTED[@]} -eq 1 && "${SELECTED[0]}" == "devteam-lead" ]]; then
    echo "warning: devteam-lead installed without team members"
  fi

  assert_safe_plugin_dir
  mkdir -p "$PLUGIN_DIR"
  read_manifest

  echo "Installing agy-devteam into: $PLUGIN_DIR"
  local rel role
  for rel in "${CORE_FILES[@]}"; do
    copy_plugin_file "$rel"
  done
  for role in "${SELECTED[@]}"; do
    copy_plugin_file "agents/$role.md"
  done
  write_manifest

  echo ""
  echo "Next steps in Google Antigravity App:"
  echo '  1. Open Skills & Customizations and confirm "DevTeam Agent Team" (agy-devteam) is enabled.'
  echo "  2. Type /devteam in chat, or switch your main agent to devteam-lead (or any devteam-* role)."
  echo "done."
}

main "$@"
