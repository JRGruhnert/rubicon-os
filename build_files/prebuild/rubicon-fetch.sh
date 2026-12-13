[[ $- == *i* && -z ${SSH_CONNECTION:-} && -z ${RUBICON_FETCH_SHOWN:-} ]] || return 0
export RUBICON_FETCH_SHOWN=1
command -v fastfetch >/dev/null && fastfetch
