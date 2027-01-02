# Testing Crater Bowl without opening the game

**Never launch a windowed game (`godot --path .`, `godot -e`) to check your work.** In WSL it opens a
real window on the user's desktop, and several sessions doing it at once is disruptive. Use the tools
below instead. Every check here runs offscreen and in parallel with other sessions.

**The one command:** `./scripts/check.sh` (full, about 5–6 min) or `./scripts/check.sh --fast` (about 2–3 min).
Where `xvfb-run` exists, the full run also renders `tests/visual` last (about 40 min more). Without it, it prints
`VISUAL SKIPPED (no Xvfb)` and ends `CHECK PASS (…, visual skipped: no Xvfb)`: CI's visual jobs are then the only run (#232).
Run the full one before every commit that touches code. The pre-commit hook runs `--fast`.
Measured numbers and when to call a run hung: "Gate runtimes" below. This is the one home for them.

| What you want to know | Command | Time |
|---|---|---|
| Everything below in order, fail-fast | `./scripts/check.sh [--fast]` | 5–6 min / 2–3 min |
| Every script compiles + perf/purity lint rules | `./scripts/lint.sh` | ~15s |
| Rules/sim logic is right | `./scripts/test.sh` (all), `./scripts/test.sh test_bot_reach.gd test_bots.gd` (just these `tests/test_*.gd` files, same log checks; an unknown name fails, #900) | ~1.5 min all |
| Nothing got slower (render budget + CPU medians) | `./scripts/perf.sh` | ~15s |
| Scene boots clean + scripted play works | `./scripts/smoke.sh` (also runs net + mm) | ~3.5–4 min |
| Rendered cases' `check()`s and captures (copy, layout, HUD) | `./scripts/visual_test.sh [case ...]` (full `check.sh` only, where Xvfb exists) | ~40 min all, ~10 s a case |
| Networked behavior | `./scripts/net_test.sh` (host + client flow, with a spectator game, `net_client.gd --watch`, in the lobby first that watches the start and leaves through the Esc menu, #868, then host-loss phases that SIGKILL a host with the client in the match, #56, and in a quiet lobby, #175, then a client forced to `--protocol-version=0` that must be refused with the version reason, #165, then `tests/net_late_join.gd`: one process, a bare client joins after the host called a custom play and defense and must resolve both, #513, then `tests/net_delta.gd`: one process, a bare client on a lossy link (100 ms late, every 5th snapshot lost, every 7th late) must rebuild every delta snapshot to the host's exact frame, #793, then `tests/net_text_chat.gd`: one process, three bare clients seated, team / all text chat routing, spoofed, oversize and over-rate lines, host and local mute, #863, then `tests/net_lobby_seats.gd`: one process, the host and five bare clients pick private seats and two ask for the last open one in the same lobby step, #856, then `tests/net_hurry_up_host.gd` + `net_hurry_up_client.gd`: a private 3v3 lobby with the host's hurry-up preset, whose joiner must see the preset and the same short lineup and `PLAY :12` after an in-bounds tackle and the normal ones after an out-of-bounds whistle, #152), `./scripts/mm_test.sh`, `./scripts/mm_coop_test.sh` (co-op vs bots host + matched client, #263, who then elect their QB and re-vote at halftime through `tests/qb_vote_client.gd`, #857); lobby seat cap: `godot --headless --path . -s res://tests/net_capacity.gd` (one process, host + 8 joiners; run by smoke.sh) | ~15s each |
| Exported release builds run clean (the LTO release templates log engine errors the editor never does, #913) | `./scripts/export.sh Linux Windows`, whose boot check is `./scripts/export_boot.sh` (drill + whole bot match on the exported binaries, `menu_flow.gd` + `game_flow.gd`, then `net_test.sh` + `mm_test.sh` with every process, on the release template, #933, #949). Needs the 4.3 export templates; not part of `check.sh`. CI's `export-boot` job runs the template part on every PR (#948). Details: `docs/features/out-of-game.md` Distribution | 2–4 min export + ~12 min check |
| **What it looks like** (visuals, HUD, camera, art) | `./scripts/shot.sh ...` then view the PNGs | ~30s |
| **What changed visually** (PR evidence) | `./scripts/before_after.sh ...` then `./scripts/pr_evidence.sh <PR#> <out>` | ~1–4 min |

### Gate runtimes (#758)

The Time column above and the numbers in `AGENTS.md` come from this table. The suite has grown (891
unit tests passed in `test.sh` on 2026-12-06, 97 `tests/test_*.gd` files), so re-measure and update it when a run
is clearly off, not on every PR. Wall clock; the stages are fail-fast, so a red stage hides the later ones.

| Where / when | Full `check.sh` | lint / unit / perf / smoke | `--fast` |
|---|---|---|---|
| GitHub CI, `ubuntu-24.04`, `main` @ `0113b31`, 2026-12-06 | 371 s | 15 / 99 / 15 / 239 s | about 129 s |
| GitHub CI, `ubuntu-24.04`, `main` @ `da59d38`, 2026-12-05 | 303 s | 11 / 73 / 11 / 204 s | about 95 s |
| Windows 11, native Godot console exe, `main` @ `a1a3506`, 2026-12-06 (lint + unit 103 s with 1 known failure, #757; stages then run by hand) | about 450 s | about 103 (lint + unit) / 15 / 326 s | about 120 s |
| Linux checkout on the owner's machine, 2026-12-05 (from #758, #752, #753) | 473–506 s | not split out | 187 s |

CI numbers are the `==`/`ok` timestamps in the `Run full check` log of the `check` job
(`gh run view <id> --log`). The owner's Linux runs were slower than CI, probably because several
sessions share that machine. So **a full run under about 10 min and a fast run under about 4 min is
normal. Well past that, look for a hang.** `tests/smoke_flow_timeout_test.sh` guards the hang case.

Those numbers leave out the `visual` stage, which runs only where `xvfb-run` exists (CI's check job skips it
with `CHECK_VISUAL=0`). On main @ `201b203`, 2026-12-24, CI's `visual (1/2)` and `visual (2/2)` jobs took 17 and
24 min for 203 cases (shard 2: p50 7.7 s, p90 24 s, max 113 s a case), so the stage adds about 40 min at CI speed.

**Windows checkouts and WSL.** `.gitattributes` pins LF for every text file (`* text=auto eol=lf`;
images, audio, fonts and models are `binary`), so a checkout or worktree made on Windows with Git's
default `core.autocrlf=true` still gets LF. The scripts run from WSL (no `bash\r` errors), and a Godot
`--import` rewrites `.import` files byte for byte, so `git status` stays clean (#511, #545). `lint.sh` fails
if a tracked text file lacks `eol=lf` or is stored with CRLF. Before that
rule, `.import` files checked out as CRLF and showed as modified after every import: Godot writes them
with LF, and `git status` flags a size change without comparing content, while `git diff` showed nothing.
A checkout from before the rule keeps CRLF on disk for files git hasn't rewritten since. `git checkout --
'assets/*.import'` clears the stale `.import` entries. To convert every file, commit your work first, then
`git rm -rq --cached . && git reset -q --hard`.

**Git rules in a Windows-made worktree under WSL (#960).** A worktree made by Git for Windows has a `.git`
file saying `gitdir: D:/...`, which git in WSL can't follow. `lint.sh` rules 3–5 (size ratchet merge base,
untracked `.import`, LF) used to swallow that error and pass without checking anything, and
`before_after.sh` blamed the ref: `unknown base ref: origin/main` (#990). Every script that reads git
(`lint.sh`, `size_check.sh`, `before_after.sh`, `pr_evidence.sh`, `protocol_check.sh`) now sources
`scripts/git_env.sh`: when git can't read the checkout and `.git` names a drive-letter path, it sets
`GIT_DIR`/`GIT_WORK_TREE` to the `wslpath -u` translation for that run. The shared `.git` file is never
edited, so Windows git keeps working. `before_after.sh` unsets both before the base side runs, so the
base worktree's scripts see their own checkout. If git still can't read the checkout, the script fails
with `<LINT|SIZE|BEFORE/AFTER|EVIDENCE|PROTOCOL CHECK> FAIL: git can't read this checkout (#960): <git's error>`.
A plain checkout (CI, Linux, Git Bash) is left alone. `tests/lint_git_test.sh` (the gate's `lint-git` step) covers it.

## The gate tiers (`scripts/check.sh`)

The gate checks that Godot is available before running lint. Set `GODOT=/path/to/godot` when using
a binary outside `PATH`. The Ubuntu 24.04 PR workflow installs renderer packages from the Ubuntu
archives (`scripts/install_ci_renderer.sh`). It skips apt when the runner image already has them, and
otherwise runs each apt step under a 150 s deadline (`APT_STEP_TIMEOUT`) with apt network timeouts
and one retry, so a stalled mirror fails in minutes, not at the 30-minute job limit (#692).
The check and both visual shards install the pinned Godot 4.3 Linux archive with
`scripts/install_ci_godot.sh`. The download retries up to three times, including on HTTP 403,
under a 150 s deadline. A final rejection retains curl's diagnostic and fails before the
installer adds the executable to the job's path (#864). The workflow also runs
`bash tests/ci_setup_test.sh` to check setup and headless boot failure reporting without changing
system APT state. Its local HTTP fixture checks recovery from a single 403 and bounded failure
when the release asset keeps returning 403. Smoke reports a boot timeout, nonzero exit or
logged engine error before starting gameplay flow (#444).
CI (`.github/workflows/pr-tests.yml`) runs four jobs side by side, each with a 30-minute limit or less (#430, #533):
`visual (1/2)` and `visual (2/2)` split `scripts/visual_test.sh` with `VISUAL_SHARD=k/n` (every n-th case from the
k-th), and `check` runs the setup, case-filter, gate-visual, export-boot (`tests/export_boot_test.sh`, #933) and before/after script tests, then `./scripts/check.sh` with
`CHECK_VISUAL=0`, because the shards already render `tests/visual` (#232). `export-boot` runs `scripts/export_boot.sh` on the official Linux release template (cached by `actions/cache`), so `menu_flow.gd`, `game_flow.gd`, `net_test.sh` and `mm_test.sh` (casual) must log no engine `ERROR:` line, in any host, client or matchmaker log, beyond the known engine popup ones on an LTO release build either (#948, #949); its run logs upload as the `export-boot-logs` artifact. A final `test` job merges
their captures into the one `visual-test-evidence` artifact and fails unless all of them passed. Before the split the
rendered suite alone took 15-26 min, so one shared job got cancelled on slow runners. The workflow uses
`actions/checkout@v7` and `actions/upload-artifact@v7` (plus its `merge` sub-action), which run on node24 (#408). If a job's
annotations say "Node.js 20 is deprecated", one of them has fallen behind; check with
`gh api repos/bpenwell/CraterBowl/check-runs/<job-id>/annotations`.
A separate small workflow, `Protocol version` (`.github/workflows/protocol-check.yml`, #223), fails a PR that
changes `src/sim` or the wire without bumping `Protocol.VERSION` past main's, and re-runs on open PRs that edit
`protocol.gd` after every push to main (#886); `bash tests/protocol_check_test.sh` checks it on fixture diffs in a temp git repo. Rule and opt-out: `docs/design/netcode.md` "When to bump `Protocol.VERSION`".

| Tier | Steps | Catches |
|---|---|---|
| `lint` | `tools/lint.gd` compiles every `.gd` (src, tests, tools); grep rules: no default-tessellation primitive meshes in `player.gd` or `art/athlete_dress.gd`, no engine/time/random calls in `src/sim` | parse errors in files no test loads; perf anti-patterns; sim purity breaks (determinism, server safety) |
| `lint-git` | `bash tests/lint_git_test.sh`, the real `lint.sh`, `before_after.sh`, `pr_evidence.sh` and `protocol_check.sh` (Godot and `xvfb-run` stubbed, a local bare remote) in a temp repo whose worktrees get a Windows-style `gitdir: Z:/...` pointer and a stub `wslpath` | lint's git rules (size ratchet, untracked `.import`, LF) passing without running in a Git for Windows worktree under WSL (#960); `before_after.sh` saying `unknown base ref`, `pr_evidence.sh` saying `no git remote` or any of them not failing when git can't read the checkout, the base side inheriting this tree's `GIT_DIR`, or a leftover base worktree (#990) |
| `unit` | `tests/test_*.gd` via `tests/run_tests.gd` | rule/sim regressions. Includes `test_determinism.gd` (two 7v7 and Chaosball bot games stay bit-identical) and `test_render_perf.gd` (view interpolation, cache sharing, low-poly primitives) |
| `perf-context` | `bash tests/perf_failure_context_test.sh`, a stub benchmark below and above the scene budget | failed timing reports include workload and host context (#879) |
| `perf` | `tests/render_budget.gd` (triangles, instances, shadow casters, materials, skinned meshes in the real scene: counts, so they never flake) plus `tools/bench.gd` (median per-tick CPU, object growth) | order-of-magnitude slowdowns, per-frame allocation leaks. Budgets: `docs/optimization/README.md` §4 |
| `unit-filter` | `bash tests/unit_filter_test.sh`, real Godot runs of `test.sh` with two file names and with an unknown one | `test.sh` file names ignored (the whole suite runs) or an unknown name silently running nothing (#900) |
| `smoke-timeout` | `bash tests/smoke_flow_timeout_test.sh`, a disposable gameplay process that hangs, fails an assertion, or passes but logs an engine `ERROR:` | timeout diagnostics; the engine-error check (#280) |
| `smoke-cleanup` | `bash tests/smoke_cleanup_test.sh`, stub Godot runs of `smoke.sh` that fail at boot, fail in the net test, or get SIGTERM mid-flow | scratch saves left in the user dir (#258) |
| `smoke-ports` | `bash tests/listen_port_test.sh`, a stub listener on a held port that keeps running or exits, every port held, a listener that never answers | a matchmaker or host on a port a parallel run holds failing the gate instead of moving to another port (#925, #941) |
| `smoke` | boot 300 frames, `tests/game_flow.gd`, `tests/menu_flow.gd`, net, matchmaking (casual and competitive), user-data guard | anything player-facing end to end |
| `visual` | `scripts/visual_test.sh`, every `tests/visual` case under Xvfb. Full run only, and only where `xvfb-run` exists; otherwise, or with `CHECK_VISUAL=0`, it prints `VISUAL SKIPPED (<why>)` and the last line says `visual skipped: <why>` | a visual case's `check()` going red while everything above passes: #139 changed the taunt copy and `pause_controls_test.gd` still asserted the old text (#232) |

`bash tests/check_visual_test.sh` (CI's check job) runs the real `check.sh` and `visual_test.sh` in a temp tree with
stub Godot, `xvfb-run` and steps: no Xvfb passes with the skip line, Xvfb runs every case, a case with a stale copy
assertion fails the gate, and `--fast` and `CHECK_VISUAL=0` never render.

Gameplay flow has a 420-second hang guard to give the complete suite time on slower machines
(#406, #878). A timeout prints the last 20 lines of `.flow-output.log` and its own failure message.
Set `GAME_FLOW_TIMEOUT` in seconds to override the deadline. The smoke timeout fixture checks the
default passed to the runner and uses a short override to exercise a real timeout.

`lint.sh` and `test.sh` have hang guards too (#780): `LINT_TIMEOUT` (default 300 s, measured about 16 s) and
`UNIT_TIMEOUT` (default 900 s, measured about 141 s for the suite), each applied per Godot process (`--import`,
`tools/lint.gd`, `tests/run_tests.gd`). A timeout prints `LINT FAIL:` or `UNIT FAIL:` naming the step, with the
log (`.lint-output.log`, `.test-output.log`), and `check.sh` fails that step instead of hanging. To exercise it,
plant a test that never returns and run `UNIT_TIMEOUT=20 ./scripts/test.sh`.

**User data is isolated.** `check.sh` points `XDG_DATA_HOME` (Linux) and `APPDATA` (Windows, where
Godot's `user://` is `%APPDATA%\crater-bowl`) at a fresh temp dir, so `user://` for every test
process is throwaway (#580; `tests/test_harness.gd` fails if it isn't). Running a single Godot test
by hand on Windows, set `APPDATA` to a temp dir yourself. Tests can't touch the player's saves or settings, and the user
(or another session) changing settings mid-run can't fail the guard. Running `smoke.sh` alone still
uses the real dir plus its before/after guard, so prefer `check.sh`. There, smoke deletes its own
scratch saves (`user://test_{flow,menu,net,mm,mmc,coop}_*`: json, cfg and replay dirs) before it
starts and from an `EXIT` trap, so a failed, timed-out or Ctrl-C'd run leaves none behind and the next run
doesn't start from its state (#258). We picked the trap over a temp `XDG_DATA_HOME` per scenario
(what `visual_test.sh` does, #236) because a temp dir would hide from the guard exactly the bug it
exists for: a test writing `profile.json` or `settings.cfg` instead of its `test_` file. The
scenarios already use distinct file prefixes, so they don't need separate dirs. `net_test.sh`'s
host saves replays to `user://test_net_replays`, not game_flow's `test_flow_replays`.
Under Git Bash, `smoke.sh` guards and cleans `$APPDATA/crater-bowl`, because Windows Godot ignores XDG (#497).

`scripts/net_test.sh` gives its host and client fresh profile files on every run, including
standalone runs on Windows. This keeps achievements from previous runs out of the match XP
assertion (#419).
The carrier-disconnect case (#842) uses a real ENet joiner and a host in one process. It queues a
movement command, closes the connection while that player holds the live ball, and checks that
the host clears the peer input and the bot finishes the down.
Its host-loss case SIGKILLs the host godot under `timeout` with `kill_tree` (`scripts/wait_lib.sh`): `pkill -9 -P` on
Linux/WSL/CI, and `taskkill //F //T` on timeout's Windows pid (`/proc/<pid>/winpid`) under Git Bash,
which ships no `pkill`. The old bare `pkill` failed there with "command not found", hidden by
`2>/dev/null`, so the host never died and the case failed (#248). When these scripts stop a
background godot themselves, they use `kill_tree`, not a plain `kill`: every `net_test.sh` host, and
the matchmaker and both clients in `mm_test.sh` and `mm_coop_test.sh`. Under Git Bash
a plain `kill` makes the native godot call `ExitProcess` from an injected thread, so C++ statics
tear down under a live engine and the log fills with bogus `BUG: Unreferenced static string` /
`Pages in use exist at exit` errors (#622). A godot that quits normally logs none of them.
`net_test.sh`'s clients and its one-process late-join and carrier-drop cases exit on their own (the
host-loss clients run in the background, but quit once their host dies). `net_client.gd`,
`net_duel_client.gd` and `net_carrier_drop.gd` stop their sounds first (`tests/audio_drain.gd`):
one still playing at exit leaks in Godot 4.3's teardown and logs an `ERROR:` (#659). A killed godot
runs no engine teardown and a clean exit logs no errors, so `net_test.sh`, `mm_test.sh` and
`mm_coop_test.sh` fail on any `ERROR:` line in any of their logs, host, client and matchmaker
(#659). `net_test.sh` also fails on Godot's `Sending N bytes unreliably which is
above the MTU` warning in a host log (#645): a snapshot that big is split into ENet fragments. That
warning only fires past 1392 bytes; the real limit (1364) is asserted by
`test_protocol.gd::test_worst_case_snapshot_fits_one_enet_packet` (see netcode.md "Snapshot size").

`scripts/mm_coop_test.sh` uses a test matchmaker that accepts enqueues immediately and runs the
production matchmaking tick after both independent clients arrive (#810). This gives both Godot
processes time to boot and keeps the seating and invite relay under test. `tests/coop_queue_flow.gd`
uses the normal server to verify the five-second solo fallback through the menu.

**Pre-commit hook (opt-in).** Nothing enables it on clone. `./scripts/install-hooks.sh` sets
`core.hooksPath=scripts/githooks` in the clone's git config, so it applies to every worktree at once,
including other sessions' (a branch without `scripts/githooks` simply has no hook). Once installed,
`scripts/githooks/pre-commit` exits immediately unless the staged files include a `.gd`, `.tscn`, `.tres`,
`.sh` or `.godot` path (docs-only commits stay instant). Otherwise it runs `./scripts/check.sh --fast`
against the worktree as it sits on disk, unstaged edits included, and blocks the commit if that fails.
Bypass with `git commit --no-verify` and say why in the commit message. To turn it off again:
`git config --unset core.hooksPath`. Hook or not, **run `./scripts/check.sh` yourself before committing
your change**, and stage only your own paths (`AGENTS.md` "Shipping").

**Writing tests that catch real bugs:**
- Step scripted simulations with `Tick.DT`. Unit cases inherit `Tick` from `tests/test_case.gd`.
  A SceneTree fixture can preload `src/sim/tick.gd`. The unit guard scans merged fixtures for literal tick rates.
  When an arithmetic literal represents a physical quantity, prefer a named value such as the field length
  in `MatchConfig`. A fixture that needs the literal can add `# tick-rate: non-time <unit or reason>` on that
  line (#764). The guard still checks literal `--fixed-fps` values on every line.
- Test through the real entry point the player uses (`_key()` / `--press`), not internals.
- Assert the property, not the implementation. Example: "views show replay frames" asserts the view's
  *target* equals the replay sample exactly, plus that the drawn position is within one interpolation step.
- When an end-to-end check covers several rules (e.g. the net flow's rejected seat requests), also assert each
  rule in a unit test, so a failure names the rule that changed.
- A new gate must fail when you plant the bug it's meant to catch. Plant it once, see it go red, then revert.
- Never put a side effect inside `assert()` (`assert(w.throw(...))`): release builds strip the whole call, so the
  fixture silently does less on the release template (`export_boot.sh`'s net run, #985). Call first, assert the result.
- Never weaken or delete an older test to go green. If a test encodes old behavior on purpose,
  change it in the same commit as the behavior and say so in the message.
- Anything that binds a port picks a random one per run (`net_test.sh`, `mm_test.sh`, `menu_flow.gd`):
  several sessions run `smoke.sh` at once, and a fixed port made `menu_flow` fail whenever two overlapped.
  A random port can still be one a parallel run holds (#925, #941), so a script that starts a Godot listener
  uses `listen LOG LINE CMD...` (`scripts/wait_lib.sh`), with `@PORT@` in CMD where the port goes. It picks a port in
  20000-31999 and waits for the listener's `LINE PORT: OK` (`MM server on`, `NET host on`). On
  `LINE PORT: Can't create` it kills the listener and starts it again on another port, up to `LISTEN_TRIES` (5).
  `mm_test.sh`, `mm_coop_test.sh`, every `net_test.sh` host (one-process cases too) and smoke's `net_capacity.gd`
  use it. To watch it move off a taken port, hold one (say, a `--matchmaker` on it) and pass it as the first try:
  `LISTEN_FIRST=<port>` (every `listen`), or `MMPORT=<port>` for the two matchmaking scripts.
  `bash tests/listen_port_test.sh` (check.sh `smoke-ports`) covers the retry with a stub listener. Tests that bind
  inside GDScript (`menu_flow.gd`, `coop_queue_flow.gd`, `tests/visual` net cases, game_flow segments that host)
  take their port from `PortPick.free_port(lo, hi, span)` (`tests/port_pick.gd`, #947): a random port whose `span`
  ports all bind as UDP right now, up to 20 tries, else `PORT PICK FAIL` and -1. It probes with `PacketPeerUDP`
  because a failed ENet bind logs an engine `ERROR:` that fails the run even if a retry then binds. Visual cases
  and segments inherit the const; `test_port_pick.gd` covers it. `MENU_MM_PORT=<held port>` shows menu_flow move off one.
- Never wait for a process to start with a fixed `sleep` or a fixed-count poll: on a loaded machine (load
  average 20-60 on WSL) Godot boots many times slower, and the old 50 x 0.1 s invite-code poll gave up and
  cascaded into a dozen unrelated NET failures (#283). Use `scripts/wait_lib.sh`: `wait_for` polls until a
  generous deadline (`WAIT_SECS`, default 90 s) and stops early when the awaited process exits; on failure
  name the step that never happened and `show_logs` the relevant logs. `timeout` caps are hang guards and
  get the same headroom. This never loosens an assertion: a passing run waits only as long as it needs.
  The same goes for a flow's end: `tests/net_client.gd` runs its final checks when the host's summary arrives
  (it follows the awards), not at a fixed frame. Frame 1500 lost its margin as `net_host.gd` grew fixtures, and a
  late one failed the rematch checks too (#934). `FINAL_DEADLINE` (90 s after launch) only ends a host that
  never gets there: one `NET FAIL` line says so, the fixtures it never reached fail their own checks, and the
  awards and rematch checks are skipped. The client prints `NET final checks at frame N, S s after launch` for
  the margin (about 1110 and 31 s idle). To try it, `NET_FIXTURE_DELAY=30 ./scripts/net_test.sh` holds a host
  fixture 30 s longer, well past frame 1500, and still passes; `NET_FIXTURE_DELAY=999` fails at the deadline.
- Timing checks use medians and generous budgets. Count-based checks (triangles, nodes, events) are preferred
  because they're identical on every machine.
- A wall-clock bound on a frame-driven timer must discount time the code under test deliberately doesn't
  count. The net_test.sh host-loss check subtracts the client's own frame gaps beyond
  `SILENCE_STEP_MAX`, because the watchdog caps each frame at that. Without it, a starved test
  process failed the bound under load while the watchdog fired on time (#279).

## Two ways to run Godot offscreen

1. **`--headless`** (test.sh, smoke.sh, net/mm tests). Dummy renderer and dummy audio, no display.
   Fast, but **it draws no pixels**: `get_viewport().get_texture().get_image()` comes back empty.
   Use it for logic, scene flow and anything you can assert in code. Godot 4.3's dummy renderer
   prints `Parameter "m" is null` (`mesh_storage.h`) when a freed MeshInstance3D held the last
   reference to its mesh. `src/game/headless_mesh_guard.gd` (added by Launch only under
   `--headless`) holds such meshes until the node is gone, so headless runs are clean (#92). Freeing a mesh node
   outside the tree skips the guard: keep its mesh referenced until after `free()`
   (see `CharacterArt.instance()`). A Label3D frees its own mesh, so a test that builds and
   frees Label3Ds outside the tree frees them with `HeadlessMeshGuard.free_node()` (#179); in-tree
   Label3Ds are covered by the guard, which flushes when one leaves the tree (#217).
   test.sh fails on any `ERROR:` line in the unit run and names the test that printed it.
   smoke.sh fails its boot and every single-process run (game_flow, menu_flow, net_capacity,
   coop_queue_flow) on any `ERROR:` line, mesh spam included, and prints it with its `at:` line
   (`scripts/engine_errors.sh`, #280). net_test.sh, mm_test.sh and mm_coop_test.sh use the same
   matcher on every log they write, hosts and clients (#622, #659). A sound still playing
   when a run quits leaks its playback in Godot 4.3's audio teardown (`resources still in use at
   exit`, #650). So the menu music and the crowd bed (#875) stay silent under `--headless` (and in visual cases, `VISUAL_FREEZE`), and game_flow, every visual
   case (`harness.finish()`, #657) and `tests/net_client.gd` (#659) end through
   `tests/audio_drain.gd`, which stops every player and waits until the audio server has dropped
   each playback. A new runner that quits mid-match should do the same. A runner that frees its
   scene before quitting (as `replay_fall_test`'s `_end()` does, mid touchdown cue) also calls
   `audio_drain.watch(tree)` at startup (`harness.gd` does): freeing a player only stops its
   playback, and `quiet()` then waits for every player that left the tree still holding one (#964).
   `tests/test_audio_drain.gd` runs `tests/audio_drain_freed.gd` headless and fails on the leak.
2. **Xvfb + Mesa software GL** (`scripts/shot.sh`). Real Compatibility (OpenGL 3) renderer on
   `llvmpipe` (CPU) inside a private virtual X display. You get real lighting, shadows, materials
   and HUD, and nothing appears on screen. It is slower (~6–7 fps), so capture a few frames rather
   than playing whole drives. Needs `xvfb-run` (`sudo apt install xvfb`; already installed here).

`--write-movie` and other in-engine capture need a real renderer too, so they also need mode 2.
3. **Native Windows (Git Bash)**: `shot.sh` detects MINGW/MSYS and skips Xvfb. It renders on the real
   GPU (OpenGL 3) in a window parked at `-20000,-20000`, so nothing shows except a brief taskbar button.
   Set `GODOT` to the Windows `*_console.exe` so stdout reaches the log. Display scaling enlarges
   PNGs (1280x720 comes out about 2558x1438 at 200%).

   Use **100% display scaling** for manual native-Windows runs of visual cases that send mouse
   clicks through `Viewport.push_input()` (#591). At higher scaling, the UI can render correctly
   while a click lands away from its target. In `play_call_menu_test.gd`, this can show up as a
   click on the RUN tab leaving the play list unfiltered. To keep your desktop scale, run the
   case with `./scripts/visual_test.sh play_call_menu` under WSL or use the CI capture and log
   in the `visual-test-evidence` artifact.

## Automated screenshots for pull requests

Run `./scripts/visual_test.sh` to execute rendered integration tests on a private Xvfb display. The full
`check.sh` runs it last wherever `xvfb-run` exists (#232).
It prints the output directory, and `VISUAL_OUTPUT=/absolute/path` lets you choose the directory.
With no arguments it runs every `tests/visual/*_test.gd` (what CI runs). Name
cases to run only those, in the order given: `./scripts/visual_test.sh kick_meter scorebug`. A case
can be written `kick_meter`, `kick_meter_test` or `tests/visual/kick_meter_test.gd`. An unknown name
fails before anything runs and lists the available cases (#290). `VISUAL_SHARD=k/n` keeps every n-th
case from the k-th, which is how CI splits the suite (#533). `tests/visual_test_filter_test.sh`
covers the filter, the shards and the engine-error check with stub Godot and `xvfb-run`.
Each case gets `VISUAL_CASE_TIMEOUT` seconds (default 180); a case that runs out prints
`VISUAL FAIL: <case> timed out after Ns` and stops the run (#281).
A case also fails when it produces no PNG or logs an engine `ERROR:` line, even if every `check()`
passed; the error is printed again, with its `at:` line, above `VISUAL FAIL` (#280). The
only exception is the bind failure `host_port_in_use_test` provokes. The exit-time leaks once
allowlisted are fixed (#657, #658); never allow an error without an open issue.
Each test gets its own output subdirectory and its own fresh, empty Godot user data
(`XDG_DATA_HOME` and `XDG_CONFIG_HOME`; only the `XDG_CACHE_HOME` shader cache is shared), so a case
that saves settings, a profile or replays to the default `user://` paths can't leak them into a later
case, whatever the order (#236).
`harness.gd` allows Godot's `logs`, `shader_cache`, and `vulkan` directories in a fresh `user://`.
Every file and every other directory fails the guard. `menu_boot_test.gd` checks that the first-run
prompt still appears with a Vulkan cache present (#402). `cross_case_save_test.gd` deliberately saves
a name to the default `settings.cfg` early in the run so later first-run cases (`menu_boot_test`,
`lobby_real_render_test`) exercise isolation between cases. Per-test
`launch.settings_path = "user://test_<case>_settings.cfg"` lines are optional now; existing ones can stay.

Add a `tests/visual/<scenario>_test.gd` script extending `tests/visual/harness.gd`. Exercise the
production scene, assert the relevant behavior with `check()`, then `await capture("state-name")`
while that state is visible. Finish with `finish()` so failed checks fail the run. Inspect the PNG
before opening the PR. A pixel assertion on a root capture maps the Control rectangle from
`root.get_visible_rect()` to the image size. The logical viewport can be smaller than the
captured image on a scaled display (see `knockback_cull_test.gd`, #428).
The PR tests workflow uploads the captures and test logs as
`visual-test-evidence`; link that Actions artifact in the PR for the full set of captures and logs.
The images you embed in the PR are **before/after pairs** (next section).

## Before/after screenshots (required for visual PRs)

A reviewer can't judge a visual change from an "after" picture alone. Every PR that changes what
the player sees embeds **matched pairs**: the same screen, frame and arguments on `origin/main`
and on your branch, side by side. Two commands produce and publish them:

```bash
# 1. Capture: runs the same capture on origin/main (temp worktree) and on your working tree.
./scripts/before_after.sh menu                                    # all main-menu screens
./scripts/before_after.sh potg                                    # post-game flow
./scripts/before_after.sh shot presnap --no-kickoff --frames=60,260 --snap=120   # any shot.sh args
./scripts/before_after.sh visual scorebug                         # tests/visual/scorebug_test.gd
#    --base=REF picks another base, --out=DIR the output dir. Runs into one --out accumulate.

# 2. Look at OUT/compare/*.png (before left with a grey bar, after right with a green bar).
#    Write OUT/captions.txt, one "name: what the reviewer should notice" per pair you'll publish.

# 3. Publish after opening the PR (pushes orphan branch pr-evidence/<PR#>, prints the table):
./scripts/pr_evidence.sh 123 "$OUT" menu_online presnap_0060      # names or globs; default all
#    From a fork without push access to bpenwell/CraterBowl, push to your fork instead:
EVIDENCE_REMOTE=myfork ./scripts/pr_evidence.sh 123 "$OUT"         # links point at your fork's repo
```

`pr_evidence.sh` pushes to `EVIDENCE_REMOTE` (default `origin`) and builds the image links from
that remote's GitHub URL (`REPO=owner/name` overrides). If the push is rejected it exits 1 and
prints `EVIDENCE FAIL` with no table: before #256 it swallowed a fork's 403 and printed
`EVIDENCE OK` with links that 404. `bash tests/pr_evidence_test.sh` exercises a rejected push, a
fork push and a re-run against local bare repos (offline, no Godot).

Paste the printed `| What changed | Before | After |` table under `### Testing` (the PR already
exists by now, so edit its body: `gh pr edit <PR#> --body-file body.md`, or
`gh api -X PATCH repos/bpenwell/CraterBowl/pulls/<PR#> -F body=@body.md` if `gh pr edit` fails).
Then check that GitHub renders every image:

```bash
gh api repos/bpenwell/CraterBowl/pulls/<PR#> -H 'Accept: application/vnd.github.html+json' \
  -q .body_html | grep -o '<img' | wc -l   # must equal the images in your table; 0 = not done
```

A visual PR isn't finished at `BEFORE/AFTER OK`. On 2026-12-11, #812–#814 ran `before_after.sh`, opened
the PR and stopped, so their bodies had no images until they were backfilled (#816). On Windows or macOS
without WSL, follow AGENTS.md "Opening pull requests" (pair same-named CI captures). Never
publish an After with no Before.

**Rules**
- **Visual cases freeze rendering by default.** `before_after.sh visual` gives both captures the same
  `VISUAL_FREEZE=1` default as `visual_test.sh`, so animated scenery is stable for comparison (#835).
  Use `VISUAL_FREEZE=0 ./scripts/before_after.sh visual CASE` to capture live effects on both sides.
  `bash tests/before_after_test.sh` verifies the default and the override in both rendering processes.
- **Same capture on both sides.** Never pair a fresh "after" with an old screenshot from a
  different run, frame or resolution. `before_after.sh` guarantees this; hand-made pairs don't.
- **Show the change, not everything.** Publish the pairs that show the change (usually 2–6). Also include
  one screen your change should *not* affect, to show nothing else broke.
- **Captions say what to look at, in plain words** ("panel is opaque: no lobby player or INVITE pin
  behind the text"), not the file name or jargon. They become the alt text and the first column.
- **New screen or new test?** `before_after.sh` copies a capture script or `tests/visual` case that
  only exists on your branch into the base tree, so the base is photographed with the same test.
  Its `check()`s may fail on the base. The script reports that failure and compares any captures it
  produced. A failed branch run exits nonzero even if it saved PNGs. Its raw captures stay in
  `OUT/after` for inspection. A screen that exists on only one side shows as `_(new screen)_` /
  `_(removed)_` in the table. `bash tests/before_after_test.sh` exercises both exit paths (#324).
  A new case that preloads a new shared fixture (a driver in `tests/flow/`, say) names it with
  `--carry=<path>` (repeatable, files under `tests/` only, so the base's game files stay at the base
  ref): `./scripts/before_after.sh --carry=tests/flow/x_driver.gd visual x` (#619).
- **Read `changed=` as a hint.** A pair reports `0.0%` and `UNCHANGED` when no sampled pixel
  differs beyond the comparison tolerance. A positive difference that rounds to zero displays
  as `<0.1%` (#357). Menu animation can move a few percent of pixels. Look at the paired images
  to verify what changed. `bash tests/before_after_test.sh` exercises an identical pair and a
  single-pixel change.
- **Sides run one after the other** (about 3–4 min for `menu`). `PARALLEL=1` halves that, but two
  llvmpipe renders at once load the CPU enough that time-driven motion drifts: an untouched
  `scorebug` frame measured 39% changed in parallel and 0.4% serial (2026-11-25, WSL, 1280x720).
- **Comparison write errors fail the command.** The error names the output directory or PNG that failed, and the
  raw captures stay in `OUT/before` and `OUT/after`. Run `bash tests/before_after_compare_test.sh` to exercise a
  blocked comparison destination with real offscreen captures (#329).
- User data is throwaway on both sides, and the base worktree is removed when the script exits.
- **Linux/WSL only** (needs Xvfb, like `shot.sh`). It works from WSL in a worktree made by Git for Windows
  (#990, see "Git rules in a Windows-made worktree under WSL"); a bad `--base` still says `unknown base ref`,
  and the Xvfb check comes after the ref check. On macOS or Windows, use the CI
  `visual-test-evidence` artifact as described in AGENTS.md "Regressions" until `remote_shots.sh` (#121) lands.
- Re-running `pr_evidence.sh` adds a commit on top of the branch, so earlier image links keep working.

**Captures are regression baselines.** CI will diff every capture against the same capture rendered
from main (`docs/design/regression-baselines.md`, #121), so:

- Set exact state, and settle camera easing and animations before `capture()`. A capture must not
  depend on wall-clock time or on how many frames have run. On 2026-11-25 (WSL, llvmpipe), 20 of 23
  captures differed on more than 0.1 % of pixels between two identical runs, mostly from the camera
  still easing (#124).
- `visual_test.sh` exports `VISUAL_FREEZE=1` (set `VISUAL_FREEZE=0` to render live), and
  `harness.gd` applies `src/game/visual_freeze.gd` before the case builds anything (#319). It seeds
  `randf()`/`randi()` and the engine's particle seeds (idle-animation phase, camera shake, tackle dust,
  fireworks, confetti, coin toss, lobby codes) and keeps shader `TIME` under 0.1 ms (crowd, ribbon
  boards, rings). The menu music stays silent (its clock is wall time) and the home lobby's camera
  drift holds still. It doesn't stop easing that depends on frame count: wait a fixed number of
  frames, not until a condition. Net cases take ports from `PortPick.free_port` (own unseeded RNG,
  skips held ports, #947) so parallel runs don't collide.
- Capture names are the comparison keys. Don't rename or delete one to hide a diff.
- Every player-visible state a PR adds or changes gets a capture. A bug fix for something visible
  adds the capture that would have shown it.
- On macOS or Windows (no Xvfb), push a draft PR and read the captures from the run's
  `visual-test-evidence` artifact: `gh run download <run-id> -n visual-test-evidence`.

## Screenshots: `scripts/shot.sh`

```bash
./scripts/shot.sh --frames=60,200 --snap=100            # pre-snap and mid-play
./scripts/shot.sh --frames=160 --press=40:Tab --snap=100  # switch position, then snap
./scripts/shot.sh --every=30 --snap=60 --frames=300     # strip of frames: 30, 60, ... 300
./scripts/shot.sh --frames=30 --size=5 --practice=routes  # any other arg goes to main.gd
./scripts/shot.sh --out=/tmp/hud/before --frames=30     # choose the output prefix
```

It prints `SHOT <absolute path> (OK)` per image. **Open the PNGs with your Read/image tool and
look at them.** A file existing is not a visual check. Compare before/after shots for visual changes.

Flags (all optional; implemented in `tools/capture.gd`):

| Flag | Effect |
|---|---|
| `--frames=F1,F2` | capture at these physics frames (60 = 1s). Default 120 |
| `--every=N` | also capture every N frames |
| `--snap=F` | snap the ball at frame F |
| `--do=F:ACTION,...` | `main.do_action({"a": ACTION})`, e.g. `snap`, `tackle`, `throw`, `cycle`, `team` |
| `--press=F:KEY[:HOLD],...` | real key event through `Input.parse_input_event` (so `_unhandled_key_input` and `Input.is_key_pressed` both see it), held HOLD frames (default 1). Key names: `Space`, `Tab`, `V`, `W`, `Shift`, `Enter`... |
| `--call=F:METHOD,...` | `main.call(METHOD)`, e.g. `next_play` |
| `--out=PREFIX` | writes `PREFIX_0060.png`. Default `$CLAUDE_JOB_DIR/tmp/shots/shot`, else `/tmp/crater-bowl-shots/shot` |

Env: `RES=1920x1080` (default 1280x720), `TIMEOUT=240`, `GODOT=/path/to/godot`.

Notes:
- Frames run at `--fixed-fps` the sim tick rate (`scripts/tick_rate.sh`, 60), so frame N is the same game moment as frame N in
  `tests/game_flow.gd`. Shots are deterministic up to AI randomness.
- shot.sh passes `test_shot_*` profile/leaderboard/ranked/replay paths unless you override them,
  so screenshots never touch the player's real save data.
- `xvfb-run -a` picks a free display, so parallel sessions don't collide.
- llvmpipe is a software rasterizer. Use it to check *what is drawn*, not frame rate or GPU-only
  effects. Perf numbers have to come from the user's real GPU, so ask them.
- Don't put screenshots in the repo. Write them to the job tmp dir; if one belongs in a doc,
  describe it in words.

## Driving gameplay from scripts

When a fixture manually updates the scene after a play call, use `main._render()` to refresh
the route art and other render components through the normal hooks.

For anything you can assert (positions, phase, HUD text, whistle reason), add a game_flow segment
(`tests/flow/segments/<name>.gd`, contract in `tests/flow/segment.gd`) rather than eyeballing screenshots.
Each segment starts from a fresh match with main's test knobs reset and relative frames, so parallel PRs
don't edit the same lines of `tests/game_flow.gd`. `godot --headless --path . --fixed-fps 60 -s
res://tests/game_flow.gd -- --segment=<name>` runs one segment on its own in seconds. A segment that fails to load prints a failed check with its
path and gives the command a nonzero exit (#852). The complete suite runs headless in smoke.sh.
Use shot.sh when the question is visual: does it look right, is it visible, is the camera framing it, is the HUD
legible, does the new art read.

Input rule (from LOOP.md): player-facing input must be exercised through the real key handler.
In game_flow that's `_key()`; in shot.sh that's `--press`. Mouse motion goes through `_mouse(rel)`
(`main._unhandled_input`). Headless can't capture the mouse, so a step that needs mouse-look sets
`main.mouse_captured_override = true` and clears it after (the #139 taunt-wheel step does).
Mouse clicks on GUI controls go through the real hit test headless too (#251): use
`root.push_input(ev, true)` (second arg `in_local_coords`), as `game_flow._click(ctrl)` does for the
#129 toss cards. Plain `root.push_input(ev)` and `Input.parse_input_event` never reach a Control in
a headless run (`gui_get_hovered_control()` stays null, even after warping the mouse or a
`WM_MOUSE_ENTER`); the local-coords form does, so z-order and `mouse_filter` apply and a covering
Control eats the click (asserted in game_flow's toss step). Needs no motion event first. `tests/visual`
tests under Xvfb can keep the plain `push_input`.

Holding bots still: `main.ai.offense_enabled = false` / `defense_enabled = false` stop that side's
off-ball bots, including breaking on a pass in the air (#353), so placed athletes stay put while the
real frame loop flies a pass (`tests/flow/segments/contested_catch.gd`). A bot ball carrier, its
escorts and a loose-ball scramble still run; the contract is the comment on the switches in `src/sim/ai.gd`.

Scripted contact: to make one body push another, place the pusher at a fixed overlap each frame
(e.g. 0.75 yd). Moving it a fixed step per frame lets it pass through the other body on the software-GL
path, so the push never happens (`tests/visual/forward_progress_test.gd`).

## When the user has to look

Only for things software rendering can't show: real-GPU frame rate, feel and timing, audio. In
that case say exactly what to run (`godot --path .`) and what to look for. Don't launch it yourself.
