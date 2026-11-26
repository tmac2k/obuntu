# shellcheck shell=bash disable=SC2034,SC2154
# obuntu doctor: compare the system with the restore points' journals and
# baselines, and report drift. Needs lib/common.sh and lib/journal.sh.
#
#   half-done   an action journaled "started" but never "done" (a crash, a
#               kill, a power cut); --fix undoes it
#   missing     something a "done" action made is gone (deleted by hand)
#   removed     a package Obuntu installed was removed by hand
#   session     the login screen's default session is not the one recorded
#               before Obuntu (Obuntu never changes it)

DOCTOR_PROBLEMS=0
DOCTOR_HALF=()     # "run_dir<TAB>id" of each half-done action

_doc_problem() { printf '  %s✗%s %s\n' "$_c_red" "$_c_off" "$*"; DOCTOR_PROBLEMS=$((DOCTOR_PROBLEMS + 1)); }

_doc_check_action() {
  local run=$1 id=$2 type path p
  type=${JR[$id.type]}; path=${JR[$id.path]:-}
  case $type in
    file-create)
      [[ ${JR[$id.generated]:-0} == 1 ]] && return 0
      [[ -e $path || -L $path ]] || _doc_problem "missing: $path (created by Obuntu, since deleted)" ;;
    file-modify | block-add | conf-set | json-set | json-array-add)
      [[ -e $path ]] || _doc_problem "missing: $path (changed by Obuntu, since deleted)"
      if [[ $type == block-add && -f $path ]] && ! grep -qxF -- "${JR[$id.begin]}" "$path"; then
        _doc_problem "missing: Obuntu's lines in $path (taken out by hand)"
      fi ;;
    dir-create)
      [[ -d $path ]] || _doc_problem "missing: $path/" ;;
    link-create)
      if [[ ! -L $path ]]; then _doc_problem "missing: $path (a link to ${JR[$id.target]})"
      elif [[ $(readlink -- "$path") != "${JR[$id.target]}" ]]; then _doc_problem "changed: $path points somewhere else now"
      fi ;;
    source-build)
      for p in ${JR[$id.paths]}; do
        [[ -e $p ]] || _doc_problem "missing: $p (${JR[$id.name]} ${JR[$id.tag]})"
      done ;;
    apt-install)
      for p in ${JR[$id.installed]:-}; do
        pkg_installed "$p" || _doc_problem "removed: package $p (installed by Obuntu, since removed by hand)"
      done ;;
    systemd-user-enable)
      have systemctl || return 0
      systemctl --user is-enabled --quiet -- "${JR[$id.unit]}" 2>/dev/null ||
        _doc_problem "disabled: ${JR[$id.unit]} (enabled by Obuntu)" ;;
  esac
}

# doctor_check RUN_DIR...
doctor_check() {
  local run id base_session now_session
  now_session=$(baseline_session)
  for run in "$@"; do
    [[ -f $run/journal.jsonl ]] || { _doc_problem "$(basename -- "$run"): no journal"; continue; }
    _journal_load "$run/journal.jsonl"
    for id in "${JIDS[@]}"; do
      case ${JR[$id.state]} in
        started)
          _doc_problem "half-done: ${JR[$id.type]} ${JR[$id.path]:-${JR[$id.packages]:-${JR[$id.name]:-}}} (run $(basename -- "$run"))"
          DOCTOR_HALF+=("$run"$'\t'"$id") ;;
        "done") _doc_check_action "$run" "$id" ;;
      esac
    done
    if [[ -f $run/baseline.txt ]]; then
      base_session=$(baseline_section "$run/baseline.txt" session | sed -n 's/^default_session=//p')
      if [[ -n $base_session && -n $now_session && $base_session != "$now_session" ]]; then
        _doc_problem "session: the login screen's default is now '$now_session' (it was '$base_session' before Obuntu)"
      fi
    fi
  done
}

# doctor_fix: undo every half-done action, newest first.
doctor_fix() {
  local i run id
  for ((i = ${#DOCTOR_HALF[@]} - 1; i >= 0; i--)); do
    run=${DOCTOR_HALF[i]%$'\t'*}; id=${DOCTOR_HALF[i]##*$'\t'}
    _journal_load "$run/journal.jsonl"
    _undo_run_dir=$run
    JOURNAL=$run/journal.jsonl
    if _undo_one "$id" 0; then
      _journal_append "$(json_obj id "$id" state undone)"
      ok "undone: ${JR[$id.type]} ${JR[$id.path]:-${JR[$id.name]:-}}"
    else
      err "could not undo: ${JR[$id.type]} ${JR[$id.path]:-}"
    fi
  done
}
