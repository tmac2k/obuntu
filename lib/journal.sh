# shellcheck shell=bash disable=SC2034
# Restore points and the action journal.
#
# Each install run gets ~/.local/state/obuntu/restore/<timestamp>/ with
#   baseline.txt   the state before the run (packages, gsettings, dconf,
#                  login session, checksums of files Obuntu may touch)
#   journal.jsonl  one "started" line per action, fsynced BEFORE the action
#                  runs, then a "done" line after it (and "undone" when undone)
#   files/         byte-for-byte copies of files Obuntu modified
#
# Every action type has an inverse in journal_undo_run, so a run can be
# undone after a failure, a crash, or on request. Needs lib/common.sh.

# ---- JSON (flat objects of string values; we only parse what we write) ----

json_str() {
  local s=$1
  s=${s//\\/\\\\}; s=${s//\"/\\\"}; s=${s//$'\n'/\\n}; s=${s//$'\t'/\\t}; s=${s//$'\r'/\\r}
  printf '"%s"' "$s"
}

# json_obj k1 v1 k2 v2 ...  -> {"k1":"v1",...}
json_obj() {
  local out='{' sep=''
  while (($# >= 2)); do
    out+="$sep$(json_str "$1"):$(json_str "$2")"; sep=','
    shift 2
  done
  printf '%s}' "$out"
}

# json_parse LINE: fills the global associative array J. Returns 1 on a
# malformed line (such as a half-written last line after a power cut).
json_parse() {
  local s=$1 key val c
  declare -gA J=()
  [[ $s == \{* ]] || return 1
  s=${s:1}
  while :; do
    [[ $s =~ ^[[:space:]]*\} ]] && return 0
    [[ $s =~ ^[[:space:]]*\"([^\"\\]*)\"[[:space:]]*:[[:space:]]*\" ]] || return 1
    key=${BASH_REMATCH[1]}
    s=${s:${#BASH_REMATCH[0]}}
    val=''
    while :; do
      if [[ $s =~ ^[^\"\\]+ ]]; then
        val+=${BASH_REMATCH[0]}; s=${s:${#BASH_REMATCH[0]}}
      fi
      case $s in
        \\*)
          c=${s:1:1}
          case $c in n) val+=$'\n' ;; t) val+=$'\t' ;; r) val+=$'\r' ;; '') return 1 ;; *) val+=$c ;; esac
          s=${s:2} ;;
        \"*) s=${s:1}; break ;;
        *) return 1 ;;
      esac
    done
    J[$key]=$val
    [[ $s =~ ^[[:space:]]*,[[:space:]]* ]] && s=${s:${#BASH_REMATCH[0]}}
  done
}

# journal_last_sha PATH: the sha256 of what Obuntu last wrote to PATH, from
# every restore point's journal, oldest first. Fails if it never wrote it.
# A file whose checksum still matches is one the user hasn't edited.
journal_last_sha() {
  local key line last='' f
  key="\"path\":$(json_str "$1"),"
  for f in "$OBUNTU_RESTORE"/*/journal.jsonl; do
    [[ -f $f ]] || continue
    while IFS= read -r line; do
      [[ $line == *'"type":"file-create"'* || $line == *'"type":"file-modify"'* ]] && last=$line
    done < <(grep -F -- "$key" "$f")
  done
  [[ -n $last ]] && json_parse "$last" && [[ -n ${J[sha256]:-} ]] && printf '%s' "${J[sha256]}"
}

# ---- Writing ----

JOURNAL_RUN=''      # restore point directory of the current run
JOURNAL=''          # its journal.jsonl
JOURNAL_ID=0        # id of the last started action
_journal_next=0

_journal_append() {
  printf '%s\n' "$1" >>"$JOURNAL"
  sync -- "$JOURNAL" 2>/dev/null || sync
}

# journal_open_run: create a new restore point. Paths that may be touched
# are passed so baseline.txt records their checksums.
journal_open_run() {
  local ts
  ts=$(timestamp)
  while [[ -e $OBUNTU_RESTORE/$ts ]]; do sleep 1; ts=$(timestamp); done
  JOURNAL_RUN=$OBUNTU_RESTORE/$ts
  JOURNAL=$JOURNAL_RUN/journal.jsonl
  mkdir -p -- "$JOURNAL_RUN/files"
  chmod 700 -- "$OBUNTU_STATE" "$OBUNTU_RESTORE" "$JOURNAL_RUN"
  : >"$JOURNAL"
  baseline_write "$JOURNAL_RUN/baseline.txt" "$@"
  _journal_append "$(json_obj id 0 state "done" type run-start ts "$ts" version "${OBUNTU_VERSION:-dev}")"
}

# journal_start TYPE key value ...  Records the action before it runs.
journal_start() {
  local type=$1; shift
  _journal_next=$((_journal_next + 1))
  JOURNAL_ID=$_journal_next
  _journal_append "$(json_obj id "$JOURNAL_ID" state started type "$type" "$@")"
  # tests/kill-test.sh: die like a power cut, right after action N is journaled.
  if [[ -n ${OBUNTU_TEST_KILL_AT:-} && $OBUNTU_TEST_KILL_AT == "$JOURNAL_ID" ]]; then kill -9 "$$"; fi
}

# journal_done [key value ...]  Marks the last started action done.
journal_done() {
  _journal_append "$(json_obj id "$JOURNAL_ID" state "done" "$@")"
}

# ---- Baseline ----

baseline_session() {
  local uid
  uid=$(id -u)
  busctl get-property org.freedesktop.Accounts "/org/freedesktop/Accounts/User$uid" \
    org.freedesktop.Accounts.User Session 2>/dev/null | sed 's/^s //; s/"//g'
}

dpkg_installed_list() {
  dpkg-query -W -f='${db:Status-Abbrev}\t${Package}:${Architecture}\t${Version}\n' 2>/dev/null |
    awk -F'\t' '$1 ~ /^ii/ {print $2 "\t" $3}' | LC_ALL=C sort
}

# baseline_write FILE [path ...]
baseline_write() {
  local f=$1 p; shift
  {
    echo "# Obuntu baseline, $(date -Is)"
    echo "## os"
    grep -E '^(PRETTY_NAME|VERSION_ID)=' /etc/os-release
    echo "## session"
    printf 'default_session=%s\n' "$(baseline_session)"
    echo "## files"
    for p in "$@"; do
      if [[ -L $p ]]; then printf 'link\t%s\t%s\n' "$p" "$(readlink -- "$p")"
      elif [[ -f $p ]]; then printf 'file\t%s\t%s\n' "$p" "$(sha256_of "$p")"
      elif [[ -d $p ]]; then printf 'dir\t%s\t-\n' "$p"
      else printf 'absent\t%s\t-\n' "$p"
      fi
    done
    echo "## dpkg"
    dpkg_installed_list
    echo "## gsettings"
    gsettings list-recursively 2>/dev/null | LC_ALL=C sort
    echo "## dconf"
    dconf dump / 2>/dev/null
    echo "## end"
  } >"$f"
}

# baseline_section FILE NAME: print one section's lines.
baseline_section() {
  awk -v s="## $2" '$0 == s {on=1; next} /^## / {on=0} on' "$1"
}

# ---- Actions: each journals, then acts, then marks done ----

# j_mkdir DIR [generated]: create DIR and any missing parents, one dir-create
# per created directory. "generated" marks a directory whose whole content
# is Obuntu's (rendered output, the copied source): undo removes it with
# everything in it. Otherwise undo removes it only when empty.
j_mkdir() {
  local dir=$1 gen=${2:-} d todo=()
  d=$dir
  while [[ ! -e $d && $d != / && $d != . ]]; do todo=("$d" "${todo[@]}"); d=$(dirname -- "$d"); done
  for d in "${todo[@]}"; do
    journal_start dir-create path "$d" generated "$([[ $d == "$dir" && $gen == generated ]] && echo 1 || echo 0)"
    mkdir -- "$d"
    journal_done
  done
}

# j_root_mkdir DIR: like j_mkdir, for root-owned directories under /usr.
j_root_mkdir() {
  local dir=$1 d todo=()
  d=$dir
  while [[ ! -e $d && $d != / ]]; do todo=("$d" "${todo[@]}"); d=$(dirname -- "$d"); done
  for d in "${todo[@]}"; do
    journal_start dir-create path "$d" generated 0 root 1
    run_sudo mkdir -m 755 -- "$d"
    journal_done
  done
}

# j_write SRC DEST [MODE]: put a file in $HOME. A new file is file-create; an
# existing one that differs is backed up and becomes file-modify.
j_write() {
  local src=$1 dest=$2 mode=${3:-644} new old tmp backup
  new=$(sha256_of "$src")
  j_mkdir "$(dirname -- "$dest")"
  tmp="$dest.obuntu-tmp.$$"
  if [[ -L $dest ]]; then
    die "$dest is a symlink; refusing to replace it (move it aside and re-run)"
  elif [[ -e $dest ]]; then
    old=$(sha256_of "$dest")
    [[ $old == "$new" ]] && return 0
    backup=$JOURNAL_RUN/files${dest}
    journal_start file-modify path "$dest" backup "$backup" old_sha256 "$old" \
      sha256 "$new" mode "$(stat -c %a -- "$dest")" owner "$(stat -c %U:%G -- "$dest")" tmp "$tmp"
    mkdir -p -- "$(dirname -- "$backup")"
    cp -a -- "$dest" "$backup"
    sync -- "$backup" 2>/dev/null || true
  else
    journal_start file-create path "$dest" sha256 "$new" tmp "$tmp"
  fi
  install -m "$mode" -T -- "$src" "$tmp"
  mv -f -- "$tmp" "$dest"
  journal_done
}

# j_link TARGET LINK
j_link() {
  local target=$1 link=$2
  j_mkdir "$(dirname -- "$link")"
  if [[ -L $link && $(readlink -- "$link") == "$target" ]]; then return 0; fi
  [[ -e $link || -L $link ]] && die "$link already exists; move it aside and re-run"
  journal_start link-create path "$link" target "$target"
  ln -s -- "$target" "$link"
  journal_done
}

# j_generated PATH: a file that Obuntu's own commands rewrite all the time
# (such as current-theme). Recorded before it first exists; undo deletes it
# whatever it holds.
j_generated() {
  [[ -e $1 ]] && return 0
  journal_start file-create path "$1" generated 1
  journal_done
}

# Before an in-place edit, keep a copy of the file in the restore point, so
# nothing is ever lost even if an inverse below cannot apply.
_journal_keep_copy() {
  local f=$1 backup
  [[ -f $f ]] || return 0
  backup=$JOURNAL_RUN/files$(readlink -f -- "$f")
  [[ -e $backup ]] && return 0
  mkdir -p -- "$(dirname -- "$backup")"
  cp -a -- "$(readlink -f -- "$f")" "$backup"
}

OBUNTU_BLOCK_BEGIN=">>> obuntu (added by the Obuntu installer; uninstall.sh removes it)"
OBUNTU_BLOCK_END="<<< obuntu"

_block_text() { # <file> <begin> <end>: the lines between the markers
  awk -v b="$2" -v e="$3" '$0 == b { on = 1; next } on && $0 == e { exit } on' "$1"
}

# j_block FILE LEADER BODY: append BODY between marker comments (LEADER is
# the file's comment leader: #, --, "). Written in place, so a config that is
# a symlink (a dotfiles repository) stays one. Undo takes the block out again.
j_block() {
  local file=$1 leader=$2 body=$3 begin end created=0
  begin="$leader $OBUNTU_BLOCK_BEGIN"; end="$leader $OBUNTU_BLOCK_END"
  if [[ -f $file ]] && grep -qxF -- "$begin" "$file"; then return 0; fi
  [[ -e $file ]] || created=1
  j_mkdir "$(dirname -- "$file")"
  _journal_keep_copy "$file"
  journal_start block-add path "$file" begin "$begin" end "$end" created "$created" \
    sha256 "$(printf '%s\n' "$body" | sha256sum | cut -d' ' -f1)"
  if ((created)); then
    printf '%s\n%s\n%s\n' "$begin" "$body" "$end" >"$file"
  else
    # A blank line first, unless the file ends with one or is empty.
    if [[ -s $file && -n $(tail -c 1 -- "$file") ]]; then printf '\n' >>"$file"; fi
    if [[ -s $file && -n $(tail -n 1 -- "$file") ]]; then printf '\n' >>"$file"; fi
    printf '%s\n%s\n%s\n' "$begin" "$body" "$end" >>"$file"
  fi
  journal_done
}

# key = value files (btop.conf). conf_get prints the value, or fails if unset.
conf_get() { [[ -f $1 ]] && grep -qE "^$2[[:space:]]*=" "$1" && sed -n "s/^$2[[:space:]]*=[[:space:]]*//p" "$1" | tail -n 1; }
conf_put() { # <file> <key> <value>, in place
  local tmp
  tmp=$(mktemp)
  if grep -qE "^$2[[:space:]]*=" "$1"; then
    awk -v k="$2" -v v="$3" '$0 ~ "^" k "[ \t]*=" { print k " = " v; next } { print }' "$1" >"$tmp"
  else
    cat -- "$1" >"$tmp"; printf '%s = %s\n' "$2" "$3" >>"$tmp"
  fi
  cat -- "$tmp" >"$1"; rm -f -- "$tmp"
}
conf_del() {
  local tmp
  tmp=$(mktemp)
  awk -v k="$2" '$0 !~ "^" k "[ \t]*=" { print }' "$1" >"$tmp"
  cat -- "$tmp" >"$1"; rm -f -- "$tmp"
}

# j_conf_set FILE KEY VALUE: set one line; undo puts the old value back if
# the line still has Obuntu's value (an app or you may have changed it since).
j_conf_set() {
  local file=$1 key=$2 value=$3 old had=1 created=0
  [[ -e $file ]] || created=1
  old=$(conf_get "$file" "$key") || had=0
  [[ $had == 1 && $old == "$value" ]] && return 0
  j_mkdir "$(dirname -- "$file")"
  _journal_keep_copy "$file"
  journal_start conf-set path "$file" key "$key" old "${old:-}" had "$had" new "$value" created "$created"
  [[ -e $file ]] || : >"$file"
  conf_put "$file" "$key" "$value"
  journal_done
}

# j_json_set FILE KEY JSON: one top-level key of a JSON file (VS Code's
# settings.json), with jq. A file jq can't parse (comments, trailing commas)
# is left alone: returns 2 so the caller can say what to set by hand.
j_json_set() {
  local file=$1 key=$2 value=$3 old='' had=0 created=0 tmp
  if [[ -e $file ]]; then
    jq -e 'type == "object"' "$file" >/dev/null 2>&1 || return 2
    if [[ $(jq --arg k "$key" 'has($k)' "$file") == true ]]; then had=1; old=$(jq -c --arg k "$key" '.[$k]' "$file"); fi
  else
    created=1
  fi
  [[ $had == 1 && $old == "$(jq -c -n --argjson v "$value" '$v')" ]] && return 0
  j_mkdir "$(dirname -- "$file")"
  _journal_keep_copy "$file"
  journal_start json-set path "$file" key "$key" old "$old" had "$had" new "$(jq -c -n --argjson v "$value" '$v')" created "$created"
  [[ -e $file ]] || printf '{}\n' >"$file"
  tmp=$(mktemp)
  jq --indent 4 --arg k "$key" --argjson v "$value" '.[$k] = $v' "$file" >"$tmp" && cat -- "$tmp" >"$file"
  rm -f -- "$tmp"
  journal_done
}

# j_systemd_user_enable UNIT: enable and start a user unit (a timer).
# OBUNTU_NO_SYSTEMD=1 skips it (the tests: systemctl --user always talks to
# the real user manager, whatever HOME is).
j_systemd_user_enable() {
  [[ ${OBUNTU_NO_SYSTEMD:-0} == 1 ]] && return 0
  systemctl --user daemon-reload
  systemctl --user is-enabled --quiet -- "$1" 2>/dev/null && return 0
  journal_start systemd-user-enable unit "$1"
  systemctl --user enable --now -- "$1"
  journal_done
}

# j_json_array_add FILE ID ENTRY: add ENTRY to a JSON array (VS Code's
# extensions.json), replacing any entry with .identifier.id == ID.
j_json_array_add() {
  local file=$1 id=$2 entry=$3 created=0 tmp
  if [[ -e $file ]]; then
    jq -e 'type == "array"' "$file" >/dev/null 2>&1 || return 2
  else
    created=1
  fi
  _journal_keep_copy "$file"
  journal_start json-array-add path "$file" id "$id" created "$created"
  [[ -e $file ]] || printf '[]\n' >"$file"
  tmp=$(mktemp)
  jq -c --arg id "$id" --argjson e "$entry" 'map(select(.identifier.id != $id)) + [$e]' "$file" >"$tmp" && cat -- "$tmp" >"$file"
  rm -f -- "$tmp"
  journal_done
}

# j_root_install SRC DEST MODE: a root-owned file under /usr. Refuses to
# replace a file that is not identical (it belongs to something else).
j_root_install() {
  local src=$1 dest=$2 mode=$3 new
  new=$(sha256_of "$src")
  if [[ -e $dest ]]; then
    [[ $(sha256_of "$dest") == "$new" ]] && return 0
    die "$dest already exists and is not Obuntu's; remove the other copy first"
  fi
  j_root_mkdir "$(dirname -- "$dest")"
  journal_start file-create path "$dest" sha256 "$new" root 1
  run_sudo install -m "$mode" -T -- "$src" "$dest"
  journal_done
}

# j_apt_install PKG...: installs the packages that are missing. The done line
# records every package that came in (dependencies included).
j_apt_install() {
  local p want=() before after added
  for p in "$@"; do pkg_installed "$p" || want+=("$p"); done
  ((${#want[@]})) || return 0
  before=$(dpkg_installed_list | cut -f1)
  journal_start apt-install packages "${want[*]}"
  run_sudo apt-get install -y --no-install-recommends -- "${want[@]}"
  after=$(dpkg_installed_list | cut -f1)
  added=$(comm -13 <(printf '%s\n' "$before") <(printf '%s\n' "$after") | tr '\n' ' ')
  journal_done installed "${added% }"
}

# journal_start source-build ... is used directly by the build steps, since
# the build and the install of its binaries happen in several commands.

# ---- Undo ----

declare -gA JR=()
declare -ga JIDS=()

_journal_load() {
  local line id k
  JR=(); JIDS=()
  while IFS= read -r line || [[ -n $line ]]; do
    [[ -z $line ]] && continue
    if ! json_parse "$line"; then warn "skipping a damaged journal line in $1"; continue; fi
    id=${J[id]:-}
    [[ -z $id || $id == 0 ]] && continue
    [[ ${J[state]} == started ]] && JIDS+=("$id")
    for k in "${!J[@]}"; do JR[$id.$k]=${J[$k]}; done
  done <"$1"
}

UNDO_FAILED=0
UNDO_KEPT=()

# The only places Obuntu puts root-owned files (steps/session.sh). Undo runs
# sudo on paths read back from a journal in $HOME, so a damaged or tampered
# journal must not be able to point it anywhere else.
ROOT_PREFIXES=(/usr/local /usr/share/wayland-sessions)
_root_path_ok() {
  local p=$1 pre
  [[ $p == /* && $p != *$'\n'* && $p != *//* ]] || return 1
  case /$p/ in */../* | */./*) return 1 ;; esac
  for pre in "${ROOT_PREFIXES[@]}"; do
    [[ $p == "$pre" || $p == "$pre"/* ]] && return 0
  done
  return 1
}
_root_refuse() {
  warn "the journal names $1 for a root action; that is outside ${ROOT_PREFIXES[*]}, so it is left alone"
  UNDO_KEPT+=("$1")
}

# Ask what to do with a file the user changed after Obuntu wrote it.
_undo_changed_file() {
  local path=$1 backup=$2 ans
  say ""
  warn "$path was changed after Obuntu wrote it."
  if [[ -n $backup && -f $backup ]]; then
    diff -u --label "original (before Obuntu)" --label "yours (now)" -- "$backup" "$path" | sed 's/^/    /' | head -n 80
    ans=$(choose "What should happen to $path?" "Keep mine" "Restore original" "Save both") || ans="Keep mine"
  else
    ans=$(choose "Obuntu created $path. What should happen to it?" "Keep mine" "Delete it") || ans="Keep mine"
  fi
  case $ans in
    "Keep mine") UNDO_KEPT+=("$path"); say "  kept $path" ;;
    "Restore original") cp -a -- "$backup" "$path" ;;
    "Save both")
      local saved
      saved="$path.mine-$(timestamp)"
      mv -- "$path" "$saved" && cp -a -- "$backup" "$path"
      say "  your version is in $saved"; UNDO_KEPT+=("$saved") ;;
    "Delete it") rm -f -- "$path" ;;
  esac
}

_undo_one() {
  local id=$1 purge=$2 type state path cur
  type=${JR[$id.type]}; state=${JR[$id.state]}; path=${JR[$id.path]:-}
  [[ $state == undone ]] && return 0
  [[ -n ${JR[$id.tmp]:-} ]] && rm -f -- "${JR[$id.tmp]}"
  case $type in
    file-create)
      if [[ ${JR[$id.root]:-0} == 1 ]]; then
        [[ -e $path ]] || return 0
        _root_path_ok "$path" || { _root_refuse "$path"; return 0; }
        cur=$(sha256_of "$path")
        if [[ $cur == "${JR[$id.sha256]}" || $state == started ]]; then
          run_sudo rm -f -- "$path" || return 1
        else
          warn "$path changed since Obuntu installed it; leaving it"; UNDO_KEPT+=("$path")
        fi
        return 0
      fi
      [[ -e $path || -L $path ]] || return 0
      if [[ ${JR[$id.generated]:-0} == 1 ]]; then rm -f -- "$path"; return 0; fi
      cur=$(sha256_of "$path")
      if [[ $cur == "${JR[$id.sha256]}" ]]; then rm -f -- "$path"
      else _undo_changed_file "$path" ""
      fi ;;
    file-modify)
      local backup=${JR[$id.backup]}
      if [[ ! -f $backup ]]; then
        # Crashed before the backup was complete: the file was not touched yet.
        return 0
      fi
      cur=$(sha256_of "$path" || true)
      if [[ $cur == "${JR[$id.sha256]}" || $cur == "${JR[$id.old_sha256]}" || ! -e $path ]]; then
        cp -a -- "$backup" "$path"
      else
        _undo_changed_file "$path" "$backup"
      fi ;;
    dir-create)
      [[ -d $path && ! -L $path ]] || return 0
      if [[ ${JR[$id.root]:-0} == 1 ]]; then
        _root_path_ok "$path" || { _root_refuse "$path"; return 0; }
        if [[ -z $(ls -A -- "$path" 2>/dev/null) ]]; then run_sudo rmdir -- "$path" || return 1
        else warn "$path is not empty; leaving it"; UNDO_KEPT+=("$path")
        fi
      elif [[ ${JR[$id.generated]:-0} == 1 ]]; then rm -rf -- "$path"
      else rmdir -- "$path" 2>/dev/null || { warn "$path is not empty; leaving it"; UNDO_KEPT+=("$path"); }
      fi ;;
    link-create)
      if [[ -L $path && $(readlink -- "$path") == "${JR[$id.target]}" ]]; then rm -f -- "$path"; fi ;;
    systemd-user-enable)
      [[ ${OBUNTU_NO_SYSTEMD:-0} == 1 ]] && return 0
      systemctl --user disable --now -- "${JR[$id.unit]}" 2>/dev/null || true
      systemctl --user daemon-reload 2>/dev/null || true ;;
    gsetting-set)
      gsettings set "${JR[$id.schema]}" "${JR[$id.key]}" "${JR[$id.old]}" || return 1 ;;
    source-build)
      local p paths=()
      # Split on spaces only: no glob in a journaled path is ever expanded.
      read -r -a paths <<<"${JR[$id.paths]:-}"
      for p in "${paths[@]}"; do
        [[ -e $p || -L $p ]] || continue
        # root 0: a build installed in $HOME (Quickshell); niri's are root's.
        if [[ ${JR[$id.root]:-1} == 0 ]]; then rm -f -- "$p" || return 1
        elif _root_path_ok "$p"; then run_sudo rm -f -- "$p" || return 1
        else _root_refuse "$p"
        fi
      done
      if [[ $purge == 1 && -n ${JR[$id.cache]:-} ]]; then rm -rf -- "${JR[$id.cache]}"; fi ;;
    apt-install)
      _undo_apt "$id" || return 1 ;;
    block-add)
      _undo_block "$id" ;;
    conf-set)
      [[ -f $path ]] || return 0
      cur=$(conf_get "$path" "${JR[$id.key]}") || cur=''
      if [[ $cur != "${JR[$id.new]}" ]]; then
        warn "$path: ${JR[$id.key]} was changed since Obuntu set it; leaving it"; return 0
      fi
      if [[ ${JR[$id.had]} == 1 ]]; then conf_put "$path" "${JR[$id.key]}" "${JR[$id.old]}"
      else conf_del "$path" "${JR[$id.key]}"
      fi
      # A file Obuntu made that holds nothing else now.
      if [[ ${JR[$id.created]} == 1 ]] && ! grep -qvE '^[[:space:]]*(#|$)' "$path"; then rm -f -- "$path"; fi ;;
    json-set)
      _undo_json_set "$id" ;;
    json-array-add)
      [[ -f $path ]] || return 0
      local tmp
      tmp=$(mktemp)
      if jq -c --arg id "${JR[$id.id]}" 'map(select(.identifier.id != $id))' "$path" >"$tmp" 2>/dev/null; then
        if [[ ${JR[$id.created]} == 1 && $(tr -d '[:space:]' <"$tmp") == '[]' ]]; then rm -f -- "$path"
        else cat -- "$tmp" >"$path"
        fi
      else
        warn "$path is not valid JSON any more; remove the ${JR[$id.id]} entry by hand"; UNDO_KEPT+=("$path")
      fi
      rm -f -- "$tmp" ;;
    *) warn "unknown journal action '$type' (id $id); skipping" ;;
  esac
}

_undo_block() {
  local id=$1 path=${JR[$1.path]} begin=${JR[$1.begin]} end=${JR[$1.end]} sha ans tmp
  [[ -f $path ]] && grep -qxF -- "$begin" "$path" || return 0
  sha=$(_block_text "$path" "$begin" "$end" | sha256sum | cut -d' ' -f1)
  if [[ $sha != "${JR[$id.sha256]}" ]]; then
    say ""
    warn "the Obuntu lines in $path were edited since:"
    _block_text "$path" "$begin" "$end" | sed 's/^/    /'
    ans=$(choose "Remove that block from $path?" "Keep it" "Remove it") || ans="Keep it"
    [[ $ans == "Remove it" ]] || { UNDO_KEPT+=("$path (Obuntu block)"); return 0; }
  fi
  # The block, and the blank line j_block put before it.
  tmp=$(mktemp)
  awk -v b="$begin" -v e="$end" '
    $0 == b { skip = 1; held = 0; next }
    skip { if ($0 == e) skip = 0; next }
    { if (held) print ""; held = 0; if ($0 == "") { held = 1; next } print }
    END { if (held && !dropped_tail) print "" }' "$path" >"$tmp"
  if [[ ${JR[$id.created]} == 1 && -z $(tr -d '[:space:]' <"$tmp") ]]; then
    rm -f -- "$path"
  else
    cat -- "$tmp" >"$path"
  fi
  rm -f -- "$tmp"
}

_undo_json_set() {
  local id=$1 path=${JR[$1.path]} key=${JR[$1.key]} cur tmp
  [[ -f $path ]] || return 0
  if ! jq -e 'type == "object"' "$path" >/dev/null 2>&1; then
    warn "$path can't be read as plain JSON any more; set $key back by hand (it was ${JR[$id.old]:-unset})"
    UNDO_KEPT+=("$path ($key)"); return 0
  fi
  cur=$(jq -c --arg k "$key" '.[$k]' "$path")
  if [[ $cur != "${JR[$id.new]}" ]]; then
    warn "$path: $key was changed since Obuntu set it; leaving it"; return 0
  fi
  tmp=$(mktemp)
  if [[ ${JR[$id.had]} == 1 ]]; then
    jq --indent 4 --arg k "$key" --argjson v "${JR[$id.old]}" '.[$k] = $v' "$path" >"$tmp"
  else
    jq --indent 4 --arg k "$key" 'del(.[$k])' "$path" >"$tmp"
  fi
  if [[ ${JR[$id.created]} == 1 && $(tr -d '[:space:]' <"$tmp") == '{}' ]]; then rm -f -- "$path"
  else cat -- "$tmp" >"$path"
  fi
  rm -f -- "$tmp"
}

_undo_apt() {
  local id=$1 run_dir=$_undo_run_dir set=() p sim extra=()
  if [[ ${JR[$id.state]} == "done" ]]; then
    read -r -a set <<<"${JR[$id.installed]}"
  else
    # Interrupted: everything installed now that was not there at the baseline.
    mapfile -t set < <(comm -13 <(baseline_section "$run_dir/baseline.txt" dpkg | cut -f1) \
      <(dpkg_installed_list | cut -f1))
  fi
  # Never purge a package that was already there before the run, whatever
  # the journal says: it is not Obuntu's to take away.
  local before='' present=()
  ((${#set[@]})) || return 0
  [[ -f $run_dir/baseline.txt ]] && before=$(baseline_section "$run_dir/baseline.txt" dpkg | cut -f1)
  if [[ -z $before ]]; then
    warn "no package list in $run_dir/baseline.txt; leaving the packages (${set[*]}) installed"
    UNDO_KEPT+=("packages: ${set[*]}")
    return 0
  fi
  for p in "${set[@]}"; do
    [[ $p =~ ^[a-z0-9][a-z0-9+.-]*(:[a-z0-9]+)?$ ]] || { warn "skipping '$p': not a package name"; continue; }
    if grep -qxF -e "$p" -e "${p%%:*}:$(dpkg --print-architecture 2>/dev/null)" -e "${p%%:*}:all" <<<"$before"; then
      warn "$p was installed before Obuntu; leaving it"; continue
    fi
    pkg_installed "$p" && present+=("$p")
  done
  ((${#present[@]})) || return 0
  # What would apt remove? Anything outside the set depends on these packages.
  sim=$(apt-get -s purge -- "${present[@]}" 2>/dev/null | awk '/^Purg /{print $2}')
  for p in $sim; do
    [[ " ${present[*]} " == *" $p "* || " ${present[*]} " == *" ${p%%:*}:"* ]] || extra+=("$p")
  done
  if ((${#extra[@]})); then
    warn "removing Obuntu's packages would also remove: ${extra[*]}"
    warn "(installed after Obuntu and depending on them). Leaving the packages."
    UNDO_KEPT+=("packages: ${present[*]}")
    return 0
  fi
  run_sudo apt-get purge -y -- "${present[@]}"
}

# journal_undo_run DIR [purge]: undo one run, newest action first.
_undo_run_dir=''
journal_undo_run() {
  local dir=$1 purge=${2:-0} i id
  _undo_run_dir=$dir
  JOURNAL=$dir/journal.jsonl
  [[ -f $JOURNAL ]] || { warn "no journal in $dir"; return 0; }
  _journal_load "$JOURNAL"
  for ((i = ${#JIDS[@]} - 1; i >= 0; i--)); do
    id=${JIDS[i]}
    [[ ${JR[$id.state]} == undone ]] && continue
    log "undo $id ${JR[$id.type]} ${JR[$id.path]:-${JR[$id.packages]:-}}"
    if _undo_one "$id" "$purge"; then
      _journal_append "$(json_obj id "$id" state undone)"
    else
      UNDO_FAILED=1
      err "could not undo: ${JR[$id.type]} ${JR[$id.path]:-}"
    fi
  done
}
