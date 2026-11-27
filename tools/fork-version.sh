#!/usr/bin/env bash
set -euo pipefail

usage='Usage: tools/fork-version.sh --next | --help'
if [[ "$#" -ne 1 ]]; then
  printf '%s\n' "$usage" >&2
  exit 2
fi
case "$1" in
  --help)
    printf '%s\n' "$usage" \
      'After a hard kill or power loss the five version files may disagree, so --next refuses until git checkout -- on those five files restores them.'
    exit 0 ;;
  --next) ;;
  *) printf '%s\n' "$usage" >&2; exit 2 ;;
esac

increment_decimal() {
  local digits="$1" zeros=
  digits=${digits#"${digits%%[!0]*}"}
  while [[ "$digits" == *9 ]]; do
    digits=${digits%9}
    zeros+='0'
  done
  local prefix=${digits%?} last=${digits: -1}
  printf '%s%s%s\n' "$prefix" "$(( ${last:-0} + 1 ))" "$zeros"
}

root=$(CDPATH='' cd "$(dirname "$0")/.." && pwd)
upstream="$root/tools/bump-version.sh"
if ! check=$(bash "$upstream" --verify 2>&1); then
  printf '%s\n' "$check" >&2
  exit 1
fi
current=$(tr -d '[:space:]' < "$root/VERSION")
version_pattern='^([0-9]+\.[0-9]+\.[0-9]+)(-fork\.([0-9]+))?$'
if ! [[ "$current" =~ $version_pattern ]]; then
  printf 'Expected X.Y.Z or X.Y.Z-fork.N, got %s\n' "$current" >&2
  exit 1
fi
next="${BASH_REMATCH[1]}-fork.$(increment_decimal "${BASH_REMATCH[3]:-0}")"
files=$(bash "$upstream" --files)

paths=()
destinations=()
staged=()
backups=()
replaced=0
cleanup() {
  local temp
  for temp in ${staged[@]+"${staged[@]}"} ${backups[@]+"${backups[@]}"}; do
    if [[ -n "$temp" ]]; then
      rm -f -- "$temp"
    fi
  done
}
restore_replaced() {
  local i=0 failed=0
  while [[ "$i" -lt "$replaced" ]]; do
    if cmp -s -- "${backups[i]}" "${destinations[i]}"; then
      :
    elif ! mv -f -- "${backups[i]}" "${destinations[i]}"; then
      printf 'Could not restore %s, run: git checkout -- %s (old copy kept at %s)\n' "${paths[i]}" "${paths[i]}" "${backups[i]}" >&2
      backups[i]=
      failed=1
    fi
    i=$((i + 1))
  done
  return "$failed"
}
abort() {
  trap - ERR INT TERM HUP
  if restore_replaced; then
    printf 'Version files left at %s\n' "$current" >&2
  fi
  exit "$1"
}
trap cleanup EXIT
trap 'abort 1' ERR
trap 'abort 129' HUP
trap 'abort 130' INT
trap 'abort 143' TERM
while IFS= read -r path; do
  dest="$root/$path"
  backup=$(mktemp "$dest.backup.XXXXXX")
  backups+=("$backup")
  cp -p -- "$dest" "$backup"
  temp=$(mktemp "$dest.XXXXXX")
  staged+=("$temp")
  paths+=("$path")
  destinations+=("$dest")
  cp -p -- "$dest" "$temp"
  case "$path" in
    VERSION | plugin/VERSION) printf '%s\n' "$next" > "$temp" ;;
    plugin/.claude-plugin/plugin.json) jq --arg v "$next" '.version = $v' "$dest" > "$temp" ;;
    .claude-plugin/marketplace.json | marketplace.json)
      jq --arg v "$next" '.plugins[0].version = $v' "$dest" > "$temp" ;;
    *) printf 'Unexpected version file: %s\n' "$path" >&2; exit 1 ;;
  esac
done <<< "$files"

for i in "${!staged[@]}"; do
  replaced=$((i + 1))
  mv -- "${staged[i]}" "${destinations[i]}"
done
trap - ERR HUP INT TERM
printf 'Version is now %s\n' "$next"
