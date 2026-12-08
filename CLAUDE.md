# CLAUDE.md

Helmy: dream it, do it. A control room for getting things done: your coding
agents side by side, across your machines and your phone, through to a green
build.

In the Mittolabs workspace its product page is `docs/products/helmy.md` and its
working notes `docs/notes/helmy.md`. Decision `0008` is why it is Dart and
Flutter, `0012` why its UI is Ashlar UI, and `0017` why it is a control room
and not an assistant. The plan, phase by phase: `docs/notes/helmy-t3-parity-plan.md`.

## The rule everything follows (decision 0017)

**The person is in charge, and can see everything.** Claude Code, Codex,
OpenCode and the model on this computer show as themselves: their names, their
models, their effort, their sessions. Helmy is the app around them, used the way
people use T3 Code.

- Helmy may suggest and set defaults; the person can always see what it did and
  change it. Nothing is hidden.
- The model picker is always under the message box. **Auto** is one choice in
  it: Helmy routes each message by capability, then measured headroom, then the
  model on this computer, and each answer says on hover what it chose and why.
- Approvals come from the person or the project's rules; Helmy judging them is
  one choice among them.
- Helmy sends nothing into a chat that the person did not start (`/goal` and
  schedules are theirs). What Helmy would do on its own, it offers instead.
  A long chat offers compacting; the next part of long work (`HELMY_NEXT`)
  is offered, and goes on by itself only while the person is Away or has set
  a goal; a chat at work when Helmy closed offers to carry on, unless the
  person turned on resuming by themselves.
- Developers only. No setting, wording or flow exists for a hypothetical
  non-developer.

## Two principles every change is judged by

**A setting earns its place when people genuinely differ in what they want.**
Defaults are chosen well so most people never touch them; every default can be
seen and changed where it acts (under the message box, on the answer), not only
in Settings.

**When something goes wrong, Helmy shows the cause and the fix.** Never a
vague failure, never "go to Settings to find out". Every problem says what
happened and why in plain words, where it happened, with one action that
fixes it there: sign in, allow a permission (opening the exact system pane),
start what stopped, try again. An error Helmy cannot explain still says what
happened, with the details a press away and a way to report it. (Nielsen's
ninth heuristic: recognize, diagnose, recover.) Explaining a problem in
Helmy's words is not hiding it.

## When Helmy gets a tool of its own

Helmy's own tools (served to every connection over its MCP server) are only
for what a connection's agent cannot do itself, because it needs something
only Helmy has:

- **Helmy's permissions**: Accessibility, Screen Recording, the Photos
  library, anything the agent's sandbox is kept from.
- **Helmy's links**: the paired phone, the Preview panel's browser, the
  Device panel.
- **Helmy's native reach**: Apple frameworks that are impractical from a
  shell (Vision, Core Audio, ScreenCaptureKit).

What the agent can already do with a command (convert a file, resize a
picture, read the battery) is not a tool. When doing it is painful, fix the
pain where it is instead: harmless commands that ask for approval, a
connection's quirk showing through, a result left in a connection's folder,
an agent asking for what it could have looked up. Decide from the turn log
(how often chats hit it), not from one chat.

## Every desktop, not just the Mac

Helmy ships on macOS, Windows and Linux (x64 and arm64), and every design,
proposal and plan covers all three from the start. Name how each one does
it (on Windows and Linux too, not only the Mac), and when one cannot yet,
say what it lacks and the fix, rather than leaving it for later. Copy says
"this computer", never "this Mac", unless the thing really is Mac-only.

## Layout

One repository, per the workspace's `docs/engineering/repos.md`:

- `apps/app/`: the Flutter app, on macOS, Windows and Linux alike, in the house architecture
  (`docs/engineering/flutter.md`): view models with `Command` and `Result`,
  repositories over services, `provider` and `go_router`. Its
  `lib/ui/core/ashlar/` is Ashlar UI, copied in by the `ashlar` command: a fix
  that is Ashlar's goes to `ashlar-ui/registry/` and is copied again; a look
  that is Helmy's own stays in Helmy's copy.
- `apps/relay/`: Helmy Connect's relay at connect.helmy.ke (decision `0016`), plain
  Dart, which passes sealed messages between a computer and its phones and serves the
  phone page. Its `protocol.dart` is shared with the app; `infra/` deploys it.
- `apps/cli/`: the `helmy` command (`helmy run`), plain Dart, compiled for each
  system by the build and shipped inside the app, which puts it on the PATH.
  Its `run_protocol.dart` is shared with the app.
- `Makefile`: every command, run from the root.

Only create a folder the product actually has.

## Toolchain

- Flutter through fvm on stable (`apps/app/.fvmrc`): `fvm flutter`, `fvm dart`.
  Never a global SDK.
- `make setup` installs the commit hook and dependencies.
- Live tests (`make live`) drive the real CLIs and cost real usage; unit tests
  (`make test`) never do.

## Commits

Conventional Commits, per `docs/engineering/commits.md`; the hook in
`.githooks/` refuses a malformed subject. No co-author or "generated with"
lines.

`main` is protected (a ruleset, since 2026-11-11): no pushing to it, no force
push, no deleting it. Every change goes through a pull request, and merges once
the app check (`test`) passes. Work on a branch, `gh pr create`, and merge
when it is green. Rewriting history (as when the repository went public) means
lifting the ruleset for that moment, on purpose.
