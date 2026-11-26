# shellcheck shell=bash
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
  _journal_append "$(json_obj id 0 state done type run-start ts "$ts" version "${OBUNTU_VERSION:-dev}")"
}

# journal_start TYPE key value ...  Records the action before it runs.
journal_start() {
  local type=$1; shift
  _journal_next=$((_journal_next + 1))
  JOURNAL_ID=$_journal_next
  _journal_append "$(json_obj id "$JOURNAL_ID" state started type "$type" "$@")"
}

# journal_done [key value ...]  Marks the last started action done.
journal_done() {
  _journal_append "$(json_obj id "$JOURNAL_ID" state done "$@")"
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

# Ask what to do with a file the user changed after Obuntu wrote it.
_undo_changed_file() {
  local path=$1 backup=$2 ans
  say ""
  warn "$path was changed after Obuntu wrote it."
  if [[ -n $backup && -f $backup ]]; then
    diff -u --label "original (before Obuntu)" --label "yours (now)" -- "$backup" "$path" | sed 's/^/    /' | head -n 80
    ans=$(choose "What should happen to $path?" "Keep mine" "Restore original" "Save both")
  else
    ans=$(choose "Obuntu created $path. What should happen to it?" "Keep mine" "Delete it")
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
        cur=$(sha256_of "$path")
        if [[ $cur == "${JR[$id.sha256]}" || $state == started ]]; then
          run_sudo rm -f -- "$path" || return 1
        else
          warn "$path changed since Obuntu installed it; leaving it"; UNDO_KEPT+=("$path")
        fi
        return 0
      fi
      [[ -e $path || -L $path ]] || return 0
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
        if [[ -z $(ls -A -- "$path" 2>/dev/null) ]]; then run_sudo rmdir -- "$path" || return 1
        else warn "$path is not empty; leaving it"; UNDO_KEPT+=("$path")
        fi
      elif [[ ${JR[$id.generated]:-0} == 1 ]]; then rm -rf -- "$path"
      else rmdir -- "$path" 2>/dev/null || { warn "$path is not empty; leaving it"; UNDO_KEPT+=("$path"); }
      fi ;;
    link-create)
      if [[ -L $path && $(readlink -- "$path") == "${JR[$id.target]}" ]]; then rm -f -- "$path"; fi ;;
    systemd-user-enable)
      systemctl --user disable --now -- "${JR[$id.unit]}" 2>/dev/null || true ;;
    gsetting-set)
      gsettings set "${JR[$id.schema]}" "${JR[$id.key]}" "${JR[$id.old]}" || return 1 ;;
    source-build)
      local p
      for p in ${JR[$id.paths]}; do
        [[ -e $p ]] && { run_sudo rm -f -- "$p" || return 1; }
      done
      if [[ $purge == 1 && -n ${JR[$id.cache]:-} ]]; then rm -rf -- "${JR[$id.cache]}"; fi ;;
    apt-install)
      _undo_apt "$id" || return 1 ;;
    *) warn "unknown journal action '$type' (id $id); skipping" ;;
  esac
}

_undo_apt() {
  local id=$1 run_dir=$_undo_run_dir set=() p sim extra=()
  if [[ ${JR[$id.state]} == done ]]; then
    read -r -a set <<<"${JR[$id.installed]}"
  else
    # Interrupted: everything installed now that was not there at the baseline.
    mapfile -t set < <(comm -13 <(baseline_section "$run_dir/baseline.txt" dpkg | cut -f1) \
      <(dpkg_installed_list | cut -f1))
  fi
  local present=()
  for p in "${set[@]}"; do pkg_installed "$p" && present+=("$p"); done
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
