#!/bin/bash
# kizuna.ranma end to end: a private, headless ranma server (its own runtime,
# state and config directories, in a tmux server of its own) loading this
# checkout, with a fake `kizuna` that prints whatever peers.json holds. Never
# touches a real session or a real agent. Needs ranma and tmux.
#
#   tests/e2e.sh          run it
#   KEEP=1 tests/e2e.sh   leave the work directory for a look afterwards
set -euo pipefail

PLUGIN=$(cd "$(dirname "$0")/.." && pwd)
BASE=${TMPDIR:-/tmp}
BASE=${BASE%/}

# Stop the processes whose XDG_RUNTIME_DIR is a run's: matching on a
# directory no other session has keeps this off the user's own ranma.
reap() { # runtime dir
  local p pids=()
  for p in $(grep -lzxF "XDG_RUNTIME_DIR=$1" /proc/[0-9]*/environ 2>/dev/null); do
    p=${p#/proc/} p=${p%/environ}
    [ "$p" = "$$" ] || pids+=("$p")
  done
  [ ${#pids[@]} -gt 0 ] || return 0
  kill "${pids[@]}" 2>/dev/null || true
  sleep 0.5
  kill -9 "${pids[@]}" 2>/dev/null || true
}

# A run that is SIGKILLed (an agent's tool timing out) runs no exit trap, and
# /tmp is RAM on the workstation: so first clear what runs whose runner is
# gone left behind. Every run names its directory and tmux server after its
# pid; a live runner's are never touched.
for d in "$BASE"/kzr-e2e.*; do
  [ -d "$d" ] || continue
  pid=${d##*/kzr-e2e.} pid=${pid%%.*}
  [[ $pid =~ ^[0-9]+$ ]] && ! kill -0 "$pid" 2>/dev/null || continue
  tmux -L "kzr-e2e-$pid" kill-server 2>/dev/null || true
  reap "$d/rt"
  rm -rf "$d"
  echo "sweep: removed $d, left by runner $pid" >&2
done
# Short: the server's socket path ($RT/ranma/1.sock) must fit in 108 bytes.
WORK=$(mktemp -d "$BASE/kzr-e2e.$$.XXXXXX")
RT=$WORK/rt CFG=$WORK/cfg SOCK=kzr-e2e-$$
mkdir -m 700 "$RT"
mkdir -p "$CFG" "$WORK/bin"

ENVV=(env -u SSH_CONNECTION -u SSH_TTY -u SSH_CLIENT -u RANMA -u RANMA_SOCKET -u RANMA_PANE -u TMUX
  "XDG_RUNTIME_DIR=$RT" "XDG_CACHE_HOME=$WORK/cache" "XDG_STATE_HOME=$WORK/state"
  "XDG_DATA_HOME=$WORK/data" "RANMA_CONFIG_DIR=$CFG" RANMA_NO_UPDATE_CHECK=1 SHELL=/bin/bash)
T() { tmux -L "$SOCK" "$@"; }

cleanup() {
  trap '' HUP INT TERM
  set +e
  T kill-server 2>/dev/null
  reap "$RT"
  if [ -z "${KEEP:-}" ]; then rm -rf "$WORK"; else echo "kept $WORK (removed by the next run)"; fi
}
trap cleanup EXIT
trap 'exit 129' HUP
trap 'exit 130' INT
trap 'exit 143' TERM

fail() { echo "FAIL: $*"; echo "--- screen:"; T capture-pane -p -t s 2>/dev/null || true; exit 1; }
ok() { echo "ok   $*"; }
# Lua in the test's server. It names the test's socket: a pane exports
# RANMA_SOCKET, and the real server is the one it would otherwise reach.
RL() { "${ENVV[@]}" "RANMA_SOCKET=$RT/ranma/1.sock" ranma lua "$1" 2>&1; }
# Wait until the screen shows (or, with !, no longer shows) a fixed string.
screen_has() { # text, what, [timeout in quarter seconds]
  for _ in $(seq 1 "${3:-60}"); do T capture-pane -p -t s | grep -qF -- "$1" && return 0; sleep 0.25; done
  fail "$2: no \"$1\" on screen"
}
screen_lacks() {
  for _ in $(seq 1 "${3:-60}"); do T capture-pane -p -t s | grep -qF -- "$1" || return 0; sleep 0.25; done
  fail "$2: \"$1\" still on screen"
}
peers() { printf '%s\n' "$1" > "$WORK/peers.json.new"; mv "$WORK/peers.json.new" "$WORK/peers.json"; }

cat > "$WORK/bin/kizuna" <<SH
#!/bin/sh
[ "\$1" = peers ] && exec cat "$WORK/peers.json"
if [ "\$1" = search ]; then printf '%s\\n' "\$@" > "$WORK/search.args"; exec cat "$WORK/search.json"; fi
if [ "\$2" = resume ]; then echo "RESUMED \$3 in \$(basename "\$(pwd)")"; exec sleep 60; fi
echo "the fake kizuna answers peers, search and resume" >&2
exit 2
SH
chmod +x "$WORK/bin/kizuna"

cat > "$CFG/init.lua" <<LUA
ranma.set { plugin_manager = "none" }
local ok, err = ranma.packadd("$PLUGIN")
if not ok then error("the plugin did not load: " .. tostring(err)) end
ranma.set { kizuna = { command = "$WORK/bin/kizuna", poll = 2, mail_notice = 3 } }
LUA

# Nothing in it types: mail is shown, never pushed into an agent's pane.
if grep -nE ':(send|paste|keys)\(' "$PLUGIN/plugin/kizuna.lua"; then fail "the plugin types into a pane"; fi
ok "the plugin never types into a pane"

# A peer in pane 1, before the server starts, so its first look sees it.
P='"id":"pro2/run-1","profile":"pro2","provider":"claude","pane":"1"'
peers "[{$P,\"state\":\"busy\"}]"
T new-session -d -s s -x 120 -y 30 "${ENVV[*]} ranma; sleep 60"
screen_has "pro2" "the agent's badge"
[ "$(RL 'return ranma.pane().id')" = "1" ] || fail "the first pane is not pane 1"
ok "the agent's pane is badged"
screen_lacks "unread" "no mail yet" 4

peers "[{$P,\"state\":\"busy\",\"unread\":2}]"
screen_has "2 unread" "unread mail"
ok "unread mail is badged"

peers "[{$P,\"state\":\"waiting\",\"unread\":2}]"
screen_has "2 blocked" "mail for an agent waiting on the owner"
ok "mail for a waiting agent is the louder badge"

# A hook hands it over: unread goes, and kizuna names the delivery.
peers "[{$P,\"state\":\"busy\",\"delivered\":{\"from\":\"max/run-9\",\"sent\":\"2026-12-03T10:00:00Z\",\"at\":\"2026-12-03T10:00:05Z\"}}]"
screen_has "from max" "the delivery notice"
screen_lacks "blocked" "the blocked badge once read" 4
ok "a delivery names its sender"
screen_lacks "from max" "the notice after kizuna.mail_notice" 40
ok "the notice ends by itself"

# The same delivery seen again is not news.
sleep 3
T capture-pane -p -t s | grep -qF "from max" && fail "an old delivery was announced again"
ok "an old delivery is not announced twice"

# A kizuna without `delivered`: a drop in unread is the only sign.
P2='"id":"max/run-2","profile":"max","provider":"claude","pane":"1"'
peers "[{$P2,\"state\":\"busy\",\"unread\":1}]"
screen_has "1 unread" "unread mail from an older kizuna"
peers "[{$P2,\"state\":\"busy\"}]"
screen_has "mail read" "the fallback notice"
ok "without delivered, a drained inbox still shows"

# Past sessions: :kizuna-search asks kizuna search, lists the hits, and
# resumes one in a new pane in its folder, or focuses the agent running it.
mkdir -p "$WORK/proj"
cat > "$WORK/search.json" <<JSON
{"query":"caret","read_as":"caret","searched":3,"total":3,"hits":[
 {"profile":"pro2","provider":"claude","id":"s-old","title":"Caret in text fields","folder":"$WORK/proj",
  "updated":"2026-12-09T21:56:48-04:00","matches":4,"snippet":"the [caret] moves","resume":"$WORK/bin/kizuna pro2 resume s-old"},
 {"profile":"max","provider":"claude","id":"s-live","title":"Live one","folder":"$WORK",
  "updated":"2026-12-08T10:00:00-04:00","matches":1,"snippet":"[caret] here too","resume":"$WORK/bin/kizuna max resume s-live"}
]}
JSON
peers "[{$P2,\"state\":\"idle\",\"session\":\"s-live\"}]"
sleep 3
T send-keys -t s C-b ':'
sleep 0.5
T send-keys -t s -l 'kizuna-search -caret'
T send-keys -t s Enter
screen_has "Caret in text fields" "the search's hits"
screen_has "running" "a hit an agent is running"
grep -qx -- '--' "$WORK/search.args" && grep -qx -- '-caret' "$WORK/search.args" \
  || fail "the query did not go after --: $(tr '\n' ' ' < "$WORK/search.args")"
grep -qx -- '--limit' "$WORK/search.args" || fail "no --limit: $(tr '\n' ' ' < "$WORK/search.args")"
grep -qx -- '--repo' "$WORK/search.args" && fail "--repo without kizuna.search_here"
ok "a search lists the hits, the query after --"

# The live one (second row) offers its agent's pane, not a second copy.
T send-keys -t s Down Enter
screen_has "focus it: it is running" "the running session's actions"
T send-keys -t s Escape
screen_lacks "focus it: it is running" "the actions picker closing" 8
ok "a running session is focused, not resumed twice"

T send-keys -t s C-b ':'
sleep 0.5
T send-keys -t s -l 'kizuna-search caret'
T send-keys -t s Enter
screen_has "Caret in text fields" "the hits again"
T send-keys -t s Enter
screen_has "resume it in a new pane" "the old session's actions"
T send-keys -t s Enter
screen_has "RESUMED s-old in proj" "the resumed session, in its folder"
ok "a past session resumes in a new pane, in its folder"

# Open sessions: :kizuna-find lists only the agents running now, by what was
# said or by name, and enter goes to the pane. s-live runs in pane 1, and the
# focus is on the pane the resume above opened.
palette() { T send-keys -t s C-b ':'; sleep 0.5; T send-keys -t s -l "$1"; T send-keys -t s Enter; }
focused() { RL 'return ranma.pane().id'; }
peers "[{$P2,\"state\":\"idle\",\"session\":\"s-live\",\"title\":\"Live one\",\"repo\":\"tea\"},
 {\"id\":\"pro2/run-3\",\"profile\":\"pro2\",\"provider\":\"claude\",\"state\":\"busy\",\"session\":\"s-none\",\"title\":\"Paneless\",\"repo\":\"tea\"}]"
sleep 3
[ "$(focused)" != 1 ] || fail "pane 1 already has the focus"
palette 'kizuna-find caret'
screen_has "open sessions · caret · 1 of 2" "the open session that said it"
screen_has "[caret] here too" "what was said in it"
screen_lacks "the [caret] moves" "a past session among the open ones" 4
T send-keys -t s Enter
screen_lacks "open sessions" "the picker closing"
[ "$(focused)" = 1 ] || fail "enter did not go to the session's pane, but to $(focused)"
ok "an open session is found by what was said, and enter goes to its pane"

# By name, without a word of it said; and one with no pane says so.
echo '{"query":"paneless","read_as":"paneless","searched":3,"total":3,"hits":[]}' > "$WORK/search.json"
palette 'kizuna-find paneless'
screen_has "open sessions · paneless · 1 of 2" "a session found by its title"
T send-keys -t s Enter
screen_has "pro2/run-3 has no pane in this ranma" "a session without a pane"
ok "an open session is found by its title, and one without a pane says so"

# No words lists them all; no match says so; a failed search still has names.
palette 'kizuna-find'
screen_has "empty: all of them" "the prompt"
T send-keys -t s Enter
screen_has "open sessions · 2" "every open session"
T send-keys -t s Escape
screen_lacks "open sessions" "the list closing"
palette 'kizuna-find zzz'
screen_has 'no open session said "zzz"' "nothing open matches"
echo 'broken' > "$WORK/search.json"
palette 'kizuna-find tea'
screen_has "only names were searched" "a failed search"
screen_has "open sessions · tea · 2 of 2" "names after a failed search"
T send-keys -t s Escape
screen_lacks "open sessions" "the list closing"
ok "an empty find lists all, a miss says so, a failed search keeps the names"

# Nothing found says so, naming the words.
echo '{"query":"zzz","read_as":"zzz","searched":3,"total":3,"hits":[]}' > "$WORK/search.json"
T send-keys -t s C-b ':'
sleep 0.5
T send-keys -t s -l 'kizuna-search zzz'
T send-keys -t s Enter
screen_has 'nothing said "zzz"' "an empty search"
ok "an empty search says so"

echo all passed
