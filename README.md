# kizuna.ranma

A plugin for [ranma](https://github.com/masshirodev/ranma), the terminal tiling window manager: kizuna's directory of running AI agents as pane badges, a bar module and a picker to focus or message one, and a badge for the mail an agent has not read yet.

## Install

With [hako](https://github.com/masshirodev/hako.ranma), in `~/.config/ranma/lua/plugins/kizuna.lua`:

```lua
return { "masshirodev/kizuna.ranma" }
```

Or by hand, as ranma loads any package under `pack/*/start/`:

```sh
git clone https://github.com/masshirodev/kizuna.ranma ~/.config/ranma/pack/plugins/start/kizuna.ranma
```

Then put the module on the bar, in `init.lua`:

```lua
ranma.bar { right = { "kizuna", "clock" } }
```

Add the module to the bar only once the plugin is installed: a bar that names a module no installed plugin declares makes every config reload fail.

Needs: [kizuna](https://github.com/masshirodev/kizuna) (`kizuna peers`, `kizuna send`, and `kizuna search --json` for the search). Without it the plugin says so once and stays quiet.

## What it does

```text
Reads `kizuna peers --json` every few seconds (every agent kizuna launched:
its profile, repo, branch, busy or idle, who launched it, its ranma pane),
and:
  - badges each agent's pane with its profile: ● busy, ○ idle, ? waiting
    on you (a permission prompt), ◇ no state;
    "pro2 +2" for a lead of two workers, "pro⤷max" for a worker that
    a max agent launched;
  - marks a pane whose agent has mail it has not read yet with a second
    badge, ✉ "2 unread"; ✉! "2 blocked" in the urgent colour when the
    agent is also waiting on you, since no mail reaches it until you
    answer; and for a few seconds after a hook hands mail over (which
    the agent sees and you do not), ✉ "from pro2" names the sender.
    It only reads: nothing is ever typed into an agent's pane;
  - the `kizuna` bar module counts the agents, the idle ones and the ones
    waiting on you, and a click opens the picker (put it on the bar with
    ranma.bar { right = { "kizuna", ... } });
  - the picker (`:kizuna` in the palette, or a click on the module) lists
    every agent; pick one to focus its pane, message it (kizuna send, the
    text typed in a prompt), message its lead instead when it is a worker,
    or copy its id. `:kizuna-send <id>` messages one directly;
  - the open sessions, searched the same way (`:kizuna-find [words]`, or
    "find an open session…" in the picker): only the agents running now,
    matched by what was said in them or by title, repository and branch.
    Each match shows how many turns matched and where its pane is, the
    likeliest first, and enter goes straight to that pane. No words lists
    every open session. For the agent whose fullscreen screen keeps no
    scrollback to search;
  - past sessions, searched by what was said in them (`:kizuna-search
    [words]`, or "search past sessions…" at the end of the picker): kizuna
    search reads every account's conversations, and the hits list title,
    folder, profile and when. Pick one to resume it in a new pane in its
    folder, or, when an agent runs it now, to focus that agent's pane
    instead of opening a second copy; or copy what matched, its id or its
    resume command. kizuna.search_here keeps to the focused pane's repo.
To bind a key: ranma.bind("u", function() ranma.emit("kizuna_open") end,
{ desc = "kizuna", exit = true }), "kizuna_find" for the open sessions and
"kizuna_search" for the past ones.

With agents.ranma's badges on, busy and idle are left to it (its ● and ?)
and this badge keeps to who the agent is, plus ? for waiting, a state
agents.ranma does not know (kizuna.badge_state). The two badges sit side by
side, one per plugin. The mail badge is a third, owned by "kizuna.mail",
so it never hides who the agent is. The sender in the notice comes from
the `delivered` field of `kizuna peers --json`; a kizuna without it gives
"mail read" when the unread count drops instead. A pane number kizuna
reports from another ranma server is not badged here. Without a `kizuna` binary the plugin says so
once and stays quiet.

ranma's plugin API: https://github.com/masshirodev/ranma/blob/main/doc/CONFIG.md ("Pane
handles", "Pickers and prompts", "Timers and processes", "The bar").
```

It complements [agents.ranma](https://github.com/masshirodev/agents.ranma), which watches what an agent prints in its pane. This one shows who the agent is in kizuna's directory: its profile, its lead and its workers. Use either or both. With both, agents.ranma's badge says busy or idle and this one's says who.

## Where the badges go

The badges' owners are `kizuna` (who the agent is) and `kizuna.mail` (its
unread mail). ranma shows them with every other plugin's badge, wherever
`ranma.titlebar` lists `badges`. To put one somewhere of its own, name it:
`ranma.titlebar { left = { "title", "badge:kizuna" }, right = { "badge:kizuna.mail", "badges" } }`.
That needs a ranma with `ranma.has("badge_owner")`; on an older one the badges
stay with the others.

## Mail

kizuna's mail reaches a Claude Code agent through hooks, as context only the agent sees, so nothing on screen used to say that a message had arrived or was still waiting. The plugin shows it on the agent's pane, in a badge of its own (owner `kizuna.mail`) beside the one that says who the agent is:

| Badge | When |
| --- | --- |
| `✉ 2 unread` | The agent has mail it has not been handed yet. Gone once it is. |
| `✉! 2 blocked`, urgent | The agent has unread mail and is waiting on you (a permission prompt or a question): no hook runs until you answer, so the mail waits too. |
| `✉ from pro2` | For `kizuna.mail_notice` seconds after a hook (or the mod, or `kizuna inbox`) handed mail over: who it was from. |

The sender comes from the `delivered` field of `kizuna peers --json` ([kizuna#69](https://github.com/masshirodev/kizuna/pull/69)). With a kizuna that does not report it, the notice says `✉ mail read` when the unread count drops. A delivery that happened before ranma started, or before the plugin first saw the agent, is not announced.

It only reads. Nothing is ever typed into an agent's pane: waking an idle agent is kizuna's own business (its idle nudge), and a keystroke landing in a permission dialog would answer it.

## Commands and binds

| | |
| --- | --- |
| `:kizuna` | The picker over every agent: focus its pane, message it, message its lead, copy its id. |
| `:kizuna-send <id>` | Message one agent; completes the ids. A worker whose lead runs is refused: message the lead, or send from `:kizuna` with `--worker`. |
| click on the module | The picker. |
| `:kizuna-find [words]` | Find an open session by what was said in it, or by its title, repository or branch, and go to its pane with enter. Without words it asks for them; an empty answer lists every open session. Also a row of `:kizuna`. |
| `:kizuna-search [words]` | Search past sessions by what was said in them (`kizuna search`); without words it asks for them. Pick a hit to resume it in a new pane in its folder, focus the agent already running it, or copy what matched, its id or its resume command. Also the last row of `:kizuna`. |
| `user:kizuna_open` | The event that opens the picker, for a bind of your own. |
| `user:kizuna_find` | The event that asks for an open session to find. |
| `user:kizuna_search` | The event that opens the search prompt. |

It binds no key. To give it one, in `init.lua`:

```lua
ranma.bind("u", function() ranma.emit("kizuna_open") end, { desc = "kizuna", exit = true })
ranma.bind("ctrl+f", function() ranma.emit("kizuna_find") end, { desc = "find a session", exit = true })
```

A find reads every transcript that grew since the last search first, so it takes a second or two, and longer on a loaded machine.

A message is typed in ranma's prompt and handed to `kizuna send` on its standard input, so no text of it is read as a flag or by a shell.

## Options

In ranma's settings panel under `kizuna`, or with hako's `opts` (`{ "masshirodev/kizuna.ranma", opts = { ... } }`), or `ranma.set { kizuna = { ... } }`.

| Option | Default | |
| --- | --- | --- |
| `kizuna.poll` | `5` | Seconds between two looks at the agents. |
| `kizuna.badges` | `true` | Mark each agent's pane with its profile, its state and who launched it. |
| `kizuna.badge_state` | `"auto"` | Busy, idle or waiting in the badge's glyph: `auto` leaves busy and idle to agents.ranma when its badges are on; `always`; `never`. |
| `kizuna.mail` | `true` | The mail badge: unread mail, louder when the agent is waiting on you, and the delivery notice. |
| `kizuna.mail_notice` | `8` | Seconds the pane says who mail was from after its agent was handed it; `0` for never. |
| `kizuna.search_limit` | `40` | The most past sessions `:kizuna-search` lists, best first. |
| `kizuna.search_here` | `false` | Search only the sessions started in the focused pane's repository (`kizuna search --repo`). |
| `kizuna.command` | `"kizuna"` | The kizuna binary (`ai` is the same program under its older name). |

## Tests

`tests/e2e.sh` starts a private, headless ranma (its own runtime, state and config directories, its own tmux server) with a fake `kizuna` that prints a file, and checks the badges on screen. It never touches a real session or a real agent. CI runs it against the latest ranma release. Needs ranma and tmux.

## License

MIT or Apache-2.0, as ranma.
