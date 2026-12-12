# The switch from harness

Until the switch, keel runs only through `keel claude`, on its own config dir beside harness, and a plain `claude` stays harness's.
`install.sh --global` makes keel the setup every session runs in, one step at a time, each undone by the commands it prints.

```sh
~/.keel/current/install.sh --global                    # say what each step would do; runs nothing
~/.keel/current/install.sh --global --check            # report whether each step is done
~/.keel/current/install.sh --global --step <n>         # run step n, then print how to undo it
~/.keel/current/install.sh --global --step <n> --check # report step n alone
```

A bare `--global` runs nothing, rather than every step in order: step 1 changes where every `claude` session and the desktop app look, so it is proved on its own before steps 2 to 4.
`--check` exits 0 only when every step it reports is done.

## Before step 1

Check that no tree is still held by a harness session:

```sh
treehouse status          # in each repository with a pool
```

A tree held as `claude:<branch>` is harness's, and keel never returns it.
Return each one with harness, or by hand with `treehouse return`, before step 1.

Stop every harness session and background job, and close the desktop app's Code tab.
Sessions started with `keel claude` can keep running: nothing under `~/.keel/claude` is moved or rewritten.

## Step 1: Claude Code

- Moves `~/.claude` to `~/.claude-harness` and `~/.claude.json` to `~/.claude-harness.json`, so harness's transcripts and config are kept, not deleted.
- Links `~/.claude` to `~/.keel/claude`, so a plain `claude` runs on keel with keel's login, chats, memory and background jobs, none of them copied.
- Copies `~/.keel/claude/.claude.json` to `~/.claude.json`.
  It is copied, not linked: Claude Code saves that file by renaming a temp file over it, which would turn a link back into a plain file.
  What a `keel claude` session still running from before the switch saves to its own copy is lost, which is minor: project trust and onboarding.
- Links keel's `rails/bin/devproxy` into `~/.local/bin`, in place of harness's; [devproxy.md](devproxy.md) says how to use it.
- Replaces `~/.local/bin/harness` with keel's `rails/bin/harness-shim`, described under "The week on keel" below.
- Removes harness's `agent-fanout` and `handoff` links from `~/.local/bin`; treetop's `N` and its handoffs cover both, so keel has no copy of them.
- Drops `claudeMdExcludes` from your settings.
  Before the switch it keeps harness's `~/.claude/CLAUDE.md` out of keel sessions, which Claude Code would otherwise read as a project file in every directory under the home directory.
  After it, that path is keel's own rules.
  `install.sh` leaves the exclusion out for as long as `~/.claude` is `~/.keel/claude`, so a later `keel update` or re-run does not put it back, and puts it back once step 1 is undone.

The step refuses, naming each process, while any process has a file open or its working directory under `~/.claude`, or any Claude Code process runs on `~/.claude` as its config dir, since a session sitting idle holds no file open there.
Sessions on `~/.keel/claude` are not counted.
On Linux it reads `/proc`, which needs nothing installed and is quick on a large `~/.claude`; elsewhere it runs `lsof +D`, which misses an idle session, so stopping every harness session first is on you there.
It also refuses while `~/.claude-harness` or `~/.claude-harness.json` exists, rather than overwrite them.
Run again once switched, it only repairs the links and the settings.

After step 1, `keel claude` sets no config dir and is a plain `claude`, on `~/.claude.json` like any other session.

**Check:** with no session running, a plain `claude` in a repository routes through `/keel` with the repository's rules, `/status` shows `~/.claude`, treetop lists the session, and `claude --resume` lists the sessions started under `keel claude`.
Prove this before steps 2 to 4.

**Undo:** the step prints one command to paste, with no session running, which stops at the first part that fails:

```sh
rm ~/.claude &&
if [ -e ~/.claude.json ]; then mv ~/.claude.json ~/.keel/claude/.claude.json; fi &&    # keeps what a plain claude saved while switched
mv ~/.claude-harness ~/.claude &&
mv ~/.claude-harness.json ~/.claude.json &&
ln -sfn ~/harness/bin/harness ~/.local/bin/harness &&    # and devproxy, agent-fanout, handoff
~/.keel/current/install.sh                               # puts the exclusion back
```

If `~/.claude` is no longer the link, such as a real folder made again since, `rm` fails and nothing is moved, rather than harness's folder landing inside it.
Whether `~/.claude.json` is kept is decided when the undo runs, so one a plain `claude` made after the switch is kept too.

Step 1 can then run again.

While a step's links point through `~/.keel/current`, `keel rollback`, `keel update` and `keel use` refuse a keel copy that lacks their files, such as a release from before the switch, naming the link: its install.sh would leave them dangling, and would put back the exclusion of `~/.claude/CLAUDE.md`, by then keel's own rules.
Undo the step first to go back to such a copy.

## Step 2: treehouse

Links `~/.config/treehouse/config.toml` to keel's `rails/treehouse/config.toml`, whose `post_create` runs `keel provision`, keeping a displaced regular file as `config.toml.bak`.

**Check:** a newly leased tree is provisioned by `keel provision`.

**Undo:** `ln -sfn ~/harness/treehouse/config.toml ~/.config/treehouse/config.toml`.
`~/harness/install.sh` relinks it too, but only once step 1 is undone: while `~/.claude` is `~/.keel/claude`, it would link harness's rules and settings into keel's config dir.

## Step 3: shell

Prints the line of `~/.zshrc` to change, and never edits the file:

```sh
[[ -f ~/harness/shell/harness.zsh ]] && source ~/harness/shell/harness.zsh            # from
[[ -f ~/.keel/current/rails/shell/keel.zsh ]] && source ~/.keel/current/rails/shell/keel.zsh   # to
```

**Check:** in a new shell, `th`, `thr`, `tt` and `ttr` call `keel`, as `which thr` shows.

**Undo:** change the line back.

## Step 4: treetop

Prints the lines of `~/.config/treetop/config.toml` to change, and never edits the file:

- every `on_return` and `on_catch_up` that runs `harness` runs `keel`, such as `on_catch_up = ["keel", "provision"]` and `on_return = ["keel", "stack", "down"]`;
- `config_dirs = ["~/.claude"]`, since `~/.keel/claude` and `~/.claude` are now the same folder and listing both would show every session twice.

**Check:** treetop's return and catch-up run `keel`, and each session is listed once.

**Undo:** put back the lines the step printed as they were.

## The week on keel

From step 1, `~/.local/bin/harness` is a shim that appends one tab-separated line per call to `~/.local/state/keel/harness-calls.log`: the time, the caller's pid and command line, the directory it ran in, and the arguments.
It then runs the real `~/harness/bin/harness`, so nothing that still calls harness breaks.

The week ends once the log has had nothing new for 7 days.
Archiving `~/harness`, `anthonyb8/harness-pack`, `~/.claude-harness` and `~/.claude-harness.json` follows in its own issue, on the user's ask; until then every undo above still works.
