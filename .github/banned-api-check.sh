#!/usr/bin/env bash
# Banned API check: fails when runtime C# uses an API that Coding.md (Performance / General) bans
# and the hit is not on .github/banned-api-allow.txt. Same script in every Oox package repo.
#
# Checked: Camera.main, Resources.Load*, GameObject.Find, Find(GameObject(s))WithTag,
# FindObject(s)OfType, FindObjectsByType / FindFirstObjectByType / FindAnyObjectByType,
# and Debug.Log* outside an `#if UNITY_EDITOR` block.
# Skipped: Editor/ and Tests/ folders, Editor-only asmdefs, code inside `#if UNITY_EDITOR`, comments.
# Allow-list lines: `path/to/File.cs: API  # reason` (file + API, no line numbers).
#
# Usage: .github/banned-api-check.sh   (from anywhere inside the repo)
set -euo pipefail

cd "$(dirname "$0")/.."
ALLOW_FILE=".github/banned-api-allow.txt"

# Folders of Editor-only asmdefs ("includePlatforms": ["Editor"]) are skipped like Editor/ folders.
editor_dirs=()
while IFS= read -r asmdef; do
  if tr -d ' \t\r\n' < "$asmdef" | grep -q '"includePlatforms":\["Editor"\]'; then
    editor_dirs+=("$(dirname "$asmdef")/")
  fi
done < <(find . -name '*.asmdef' -not -path './.git/*' | sed 's|^\./||')

files=()
while IFS= read -r f; do
  case "/$f" in */Editor/* | */Tests/*) continue ;; esac
  skip=0
  for d in "${editor_dirs[@]+"${editor_dirs[@]}"}"; do
    case "$f" in "$d"*) skip=1 ;; esac
  done
  [ "$skip" -eq 0 ] && files+=("$f")
done < <(find . -name '*.cs' -not -path './.git/*' | sed 's|^\./||' | sort)

# Hits as `file<TAB>line<TAB>API`. POSIX awk (mawk on ubuntu-latest): no \b, so word edges are spelled out.
hits=""
if [ "${#files[@]}" -gt 0 ]; then
  hits=$(awk '
    function editor_only(cond) {
      gsub(/[ \t\r]/, "", cond)
      if (cond ~ /\|\|/ || cond ~ /!/) return 0
      return cond ~ /(^|[^A-Za-z0-9_])UNITY_EDITOR([^A-Za-z0-9_]|$)/
    }
    function in_editor(  i) {
      for (i = 1; i <= depth; i++) if (ed[i]) return 1
      return 0
    }
    function report(api) { printf "%s\t%d\t%s\n", FILENAME, FNR, api }
    FNR == 1 { depth = 0; in_block = 0 }
    {
      line = $0
      sub(/\r$/, "", line)

      # Preprocessor: track #if UNITY_EDITOR nesting.
      if (line ~ /^[ \t]*#[ \t]*if[ \t(]/) {
        cond = line; sub(/^[ \t]*#[ \t]*if/, "", cond); sub(/\/\/.*/, "", cond)
        depth++; ed[depth] = editor_only(cond)
        tmp = cond; gsub(/[ \t()]/, "", tmp); neg[depth] = (tmp == "!UNITY_EDITOR")
        next
      }
      if (line ~ /^[ \t]*#[ \t]*elif[ \t(]/) {
        cond = line; sub(/^[ \t]*#[ \t]*elif/, "", cond); sub(/\/\/.*/, "", cond)
        if (depth > 0) { ed[depth] = editor_only(cond); neg[depth] = 0 }
        next
      }
      if (line ~ /^[ \t]*#[ \t]*else/) { if (depth > 0) ed[depth] = neg[depth]; next }
      if (line ~ /^[ \t]*#[ \t]*endif/) { if (depth > 0) depth--; next }

      # Comments: block comments, then line comments.
      if (in_block) {
        if (index(line, "*/") == 0) next
        line = substr(line, index(line, "*/") + 2); in_block = 0
      }
      while (index(line, "/*") > 0) {
        start = index(line, "/*")
        rest = substr(line, start + 2)
        if (index(rest, "*/") == 0) { line = substr(line, 1, start - 1); in_block = 1; break }
        line = substr(line, 1, start - 1) " " substr(rest, index(rest, "*/") + 2)
      }
      sub(/\/\/.*/, "", line)

      if (in_editor()) next
      L = " " line " "
      W = "[^A-Za-z0-9_]"
      if (match(L, W "Camera\\.main" W)) report("Camera.main")
      if (match(L, W "Resources\\.Load[A-Za-z]*" W)) report(substr(L, RSTART + 1, RLENGTH - 2))
      if (match(L, W "GameObject\\.Find" W)) report("GameObject.Find")
      if (match(L, W "Find(GameObjectWithTag|GameObjectsWithTag|WithTag)" W)) report(substr(L, RSTART + 1, RLENGTH - 2))
      if (match(L, W "Find(ObjectOfType|ObjectsOfType|ObjectsByType|FirstObjectByType|AnyObjectByType)" W)) report(substr(L, RSTART + 1, RLENGTH - 2))
      if (match(L, W "Debug\\.Log[A-Za-z]*" W)) report(substr(L, RSTART + 1, RLENGTH - 2))
    }
  ' "${files[@]}")
fi

# Allow-list as `file<TAB>API` keys.
allowed=""
if [ -f "$ALLOW_FILE" ]; then
  allowed=$(sed -e 's/#.*//' -e 's/\r$//' "$ALLOW_FILE" \
    | awk -F': ' 'NF >= 2 { f = $1; a = $2; gsub(/^[ \t]+|[ \t]+$/, "", f); gsub(/^[ \t]+|[ \t]+$/, "", a); if (f != "" && a != "") print f "\t" a }')
fi

failed=0
used=""
while IFS=$'\t' read -r file line api; do
  [ -z "$file" ] && continue
  if printf '%s\n' "$allowed" | grep -qxF "$file"$'\t'"$api"; then
    used+="$file"$'\t'"$api"$'\n'
    continue
  fi
  what="$api"
  case "$api" in Debug.Log*) what="$api outside #if UNITY_EDITOR" ;; esac
  echo "$file:$line: $what — not allowed (add to $ALLOW_FILE if intended)"
  failed=1
done <<< "$hits"

# Entries that no longer match anything: warn only, so the list can be tidied.
while IFS= read -r entry; do
  [ -z "$entry" ] && continue
  if ! printf '%s' "$used" | grep -qxF "$entry"; then
    echo "warning: unused allow-list entry: ${entry/$'\t'/: }"
  fi
done <<< "$allowed"

if [ "$failed" -ne 0 ]; then
  echo "Banned API check failed. See Coding.md (Performance, General) for the rules."
  exit 1
fi
echo "Banned API check passed (${#files[@]} runtime C# files)."
