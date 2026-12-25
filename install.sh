#!/usr/bin/env bash
set -euo pipefail

DEFAULT_HOME="${HOME:-${USERPROFILE:-}}"
SKILLS_DIR="${DEFAULT_HOME:+${DEFAULT_HOME}/.agents/skills}"
AGENTS_DIR="${DEFAULT_HOME:+${DEFAULT_HOME}/.omp/agent/agents}"
DRY_RUN=0
NO_BACKUP=0

while [[ $# -gt 0 ]]; do
  case "$1" in
    --skills-dir) SKILLS_DIR="$2"; shift 2 ;;
    --agents-dir) AGENTS_DIR="$2"; shift 2 ;;
    --dry-run)    DRY_RUN=1; shift ;;
    --no-backup)  NO_BACKUP=1; shift ;;
    -h|--help)
      echo "Usage: $0 [--skills-dir PATH] [--agents-dir PATH] [--dry-run] [--no-backup]"
      exit 0
      ;;
    *)
      echo "Unknown option: $1" >&2
      exit 2
      ;;
  esac
done

if [[ -z "$SKILLS_DIR" || -z "$AGENTS_DIR" ]]; then
  echo "HOME/USERPROFILE is unset; pass --skills-dir and --agents-dir explicitly." >&2
  exit 2
fi

PKG_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
STAMP="$(date +%Y%m%d-%H%M%S)"

install_entry() {
  local src="$1" dst="$2" is_dir="$3"
  if [[ "$DRY_RUN" -eq 1 ]]; then
    if [[ -e "$dst" && "$NO_BACKUP" -eq 0 ]]; then
      echo "[DRY-RUN] backup + overwrite: $src -> $dst"
    elif [[ -e "$dst" ]]; then
      echo "[DRY-RUN] overwrite: $src -> $dst"
    else
      echo "[DRY-RUN] create: $src -> $dst"
    fi
    return
  fi

  mkdir -p "$(dirname "$dst")"
  if [[ -e "$dst" && "$NO_BACKUP" -eq 0 ]]; then
    mv "$dst" "${dst}.bak.${STAMP}"
    echo "[BACKUP] $dst -> ${dst}.bak.${STAMP}"
  fi
  if [[ "$is_dir" -eq 1 ]]; then
    rm -rf "$dst"
    cp -r "$src" "$dst"
  else
    cp "$src" "$dst"
  fi
  echo "[OK] $dst"
}

skill_count=0
for dir in "${PKG_ROOT}/skills"/*; do
  [[ -d "$dir" ]] || continue
  install_entry "$dir" "${SKILLS_DIR}/$(basename "$dir")" 1
  skill_count=$((skill_count + 1))
done

agent_count=0
for file in "${PKG_ROOT}/agents"/*.md; do
  [[ -f "$file" ]] || continue
  install_entry "$file" "${AGENTS_DIR}/$(basename "$file")" 0
  agent_count=$((agent_count + 1))
done

echo
if [[ "$DRY_RUN" -eq 1 ]]; then
  echo "Dry run complete. No files were changed."
else
  echo "Installed ${skill_count} skills to ${SKILLS_DIR} and ${agent_count} agents to ${AGENTS_DIR}."
  echo "Verify with: omp skill list --json"
fi
