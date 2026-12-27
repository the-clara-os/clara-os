# ClaraOS: working notes for Claude

This file has the rules that hold in each session. Each part of the system has more rules in a file of its
own in `docs/rules/`. Read the file of a part before you change that part.

## The documents

| Document | What it has |
|---|---|
| `DESIGN.md` | One section for each part of the system, with the decisions that hold today. |
| `docs/rules/<part>.md` | The rules for work on one part. The table below lists the parts. |
| `ROADMAP.md` | One head for each finished piece of work: its title, its date and its version. |
| `docs/roadmap/` | The full text of each finished piece of work, and the open items from before the issues. |
| `docs/design/` | The design sections by date, as each pull request wrote them until 0.0.350. History only. |
| `site/manual.html` | The user manual. |

The open work is in the issues of the repository, not in a document.

## The parts

Read the section of a part in `DESIGN.md` and its rules file before you change the part.

| Part | What belongs to it | Rules |
|---|---|---|
| The substrate | The C kernel: the UEFI handoff, the build, physical and virtual memory, exceptions, interrupts, timers, the clock of the machine, threads and locks in C, power, panics | [`docs/rules/substrate.md`](docs/rules/substrate.md) |
| Objects and the heap | Tagged objects, object layouts, the heap, the collector, a full heap, images of the heap (save and restore) | [`docs/rules/heap.md`](docs/rules/heap.md) |
| The evaluator and the compiler | The evaluator, special forms, safe points, the compiler, the virtual machine, code for the processor, environments, macros, declarations, the self-test | [`docs/rules/evaluator.md`](docs/rules/evaluator.md) |
| The reader and the printer | The reader, readtables, macro characters, the printer and its variables, the pretty printer, FORMAT | [`docs/rules/reader-printer.md`](docs/rules/reader-printer.md) |
| Data | Lists, sequences, strings, characters, arrays, bit vectors, hash tables, symbols, Lisp packages (DEFPACKAGE, IMPORT), LOOP | [`docs/rules/data.md`](docs/rules/data.md) |
| Numbers | Fixnums, integers of any length, ratios, floats, complex numbers, random numbers, rounding, the math functions | [`docs/rules/numbers.md`](docs/rules/numbers.md) |
| Objects, types and conditions | CLOS (classes, generic functions, methods, method combinations, metaclasses), structures, types and SUBTYPEP, conditions, handlers, restarts, the debugger, TRACE | [`docs/rules/objects.md`](docs/rules/objects.md) |
| Streams and files | Streams, file streams, pathnames, FAT volumes, disks, LOAD, COMPILE-FILE, system construction, time functions, the work kept as text in /home | [`docs/rules/files.md`](docs/rules/files.md) |
| Devices | PCI, virtio devices, USB controllers, hubs and devices, keyboards and pointers, sound cards | [`docs/rules/devices.md`](docs/rules/devices.md) |
| The network | The card, IP, IPv6, TCP, a machine that listens, name look-up, TLS, certificates, HTTP and HTTPS fetches | [`docs/rules/network.md`](docs/rules/network.md) |
| The world and the system | The world, saved images of the world, upgrades, a world made again, shutting down, releases at claraos.org, Parker and its packages, ASDF, Quicklisp | [`docs/rules/world.md`](docs/rules/world.md) |
| Drawing and fonts | Surfaces and drawing, bitmap and outline fonts, emoji | [`docs/rules/graphics.md`](docs/rules/graphics.md) |
| Windows | The window manager, the bar and its clock, the menu, windows of text (the terminal), the REPL window, the cursor of a line, the history, highlighting and the clipboard, parentheses, Settings | [`docs/rules/windows.md`](docs/rules/windows.md) |
| Applications | Emma, Jaid, Ares, Sara, Violet, Galculator, the Console application, how an application is defined and launched | [`docs/rules/applications.md`](docs/rules/applications.md) |
| Tests and CI | `make test`, the sessions of tools/boottest.sh, the host tests, the sanitizers, the ANSI test suite, planted errors, CI workflows and their limits, timings, QEMU | [`docs/rules/testing.md`](docs/rules/testing.md) |
| The website and the documents | site/build.py, the manual, the milestones page, the published releases, README and the community files, how the documents are written | [`docs/rules/website.md`](docs/rules/website.md) |

- Read `docs/rules/testing.md` before you run the tests or change them.
- Read `docs/rules/website.md` before you change the manual, the website or a document.
- When a pull request makes a decision, write it in the section of its part in `DESIGN.md`. Change the
  bullet that the decision replaces. Do not add a section for the pull request.
- When a bullet of `DESIGN.md` differs from the code that you read, correct the bullet in the same pull
  request.
- When you learn a rule, add it to the file of its part. Add it to this file only if it holds in each
  session.
- A rule in `docs/rules/` is one bullet under the heading of its topic. It starts with the rule in a few
  bold words. Then it gives the reason and the numbers. Find the rules of a file or a function with `grep`.

## The work

Work comes from the issues of the repository (Julio, 2026-11-22: "I want to transition into issues based
work"). `gh issue list` shows the open issues.

One session is one slice. A slice is one issue, the issue that Julio names. When the issue is too large for
one session, the slice is a part of it.

1. Say which slice you take.
2. Build it.
3. Finish with `make test` green on both architectures.
4. Bump the patch version and add the work to `ROADMAP.md` (see "Versions" below).
5. Open the pull request. Julio reviews it and merges it.

## Pull requests

Julio, 2026-11-12: "feel free to create the PR straight away in github".

- Work on a `julio/<topic>` branch off main.
- Never run `git commit` here. Commits must be signed, and the local key needs Julio at the keyboard.
- `python3 tools/api-commit.py <message-file>` sends the working tree to GitHub as one commit that GitHub
  signs. It creates the branch there if necessary, and it moves the local branch onto the commit.
- Then run `gh pr create --base main`. Give the pull request a title in his style: `feat(m3): Virtual Memory`.
- The body says what changed, how you checked it, and each decision that departs from the roadmap. It has
  `Closes #N` for each issue that it settles, so that the merge closes the issue.
- Never merge. Never push to main.
- CI builds and boots the pull request one more time on Ubuntu (`.github/workflows/ci.yml`), in several jobs
  at the same time. Watch that run with `gh pr checks --watch`. The slice is not finished until the run
  passes.
- The ruleset on main requires one check before a merge: `build-and-boot`, the job that waits for all the
  others.

## Writing

Julio, 2026-12-10, after he read the website and the README: "EVERYTHING is written in this weird passive
voice. I want everything written in an active voice", and "Written material is supposed to be engaging to
the reader, in this case humans".

People read what you write here: the README, the website, the manual, commit messages, pull requests,
issues, the documents and the messages that the system prints. Write all of it for them.

- Use the active voice. Name who or what acts and let it act: "ClaraOS reports the fault", "Run `make
  test`", "You can save the world with `(clara:save-image)`". Say "you" to the reader.
- Call a thing by its usual name: "the GC stress boot", "USB hubs", "open issues". Do not describe it with a
  clause in its place ("the boot that collects at every safe point", "what hangs from a hub", "what it
  left").
- Keep one idea to a sentence. Split a sentence that grows a third "which" or "and what".
- Open with what the thing is and why a reader would care. Then use headings, short paragraphs, lists and
  code blocks. Never leave a screen of unbroken prose.
- Keep a commit or pull request title under 70 characters and make it name the change, in Title Case after
  the prefix: `feat(lisp): Add FORMATTER and WITH-STANDARD-IO-SYNTAX`. When one pull request settles several
  issues, name what they have in common, not every piece. The body says what changed, why, and how you
  tested it, in short paragraphs or bullets.
- A pull request with one commit lands on main under the headline of that commit. Write the first line of
  the message file for `tools/api-commit.py` the same way.
- This file, `DESIGN.md`, `ROADMAP.md`, the manual and the files in `docs/rules/` have the new voice. Keep
  it there: a sentence has 25 words at most, no semicolon and no contraction, and a heading names its topic.
  The `id` of a heading of the manual does not change.
- The files in `docs/roadmap/` and `docs/design/` still have the old voice. Do not imitate it. When you
  change a passage there, rewrite that passage in the new voice.
- The title of a `ROADMAP.md` head names the change (issue #481): "USB hubs", not "What hangs from a hub".
  The milestones page shows it.
- A message that the system prints (issue #482): when you change an area, rewrite the messages of that area
  in the new voice. Change the sessions (`tools/*.txt`), the transcripts of the manual and the host tests
  that show them in the same pull request. Do not rewrite the messages of an area that the change does not
  touch.

## Cost

- `tools/session-cost.py` adds up the cost of the day's Claude Code sessions in this repository, at list
  prices. Run it when a slice is finished and report the figure.
- The money goes to context, not to tool calls. Each message that you send after five idle minutes sends the
  whole conversation again at full price.
- Start each slice in a new session. Do not continue a long session.
- Before a large slice, say what it will probably cost.

## Build

- `make` builds the system. It uses Homebrew's llvm and lld under `/opt/homebrew/opt` when they are there.
  If they are not there, it uses clang and lld-link from the PATH. `LLVM=` and `LLD=` name other
  directories.
- `make test` runs the host tests of the Lisp files under SBCL first (`make host-test`). Then it boots both
  architectures headless under QEMU and types a session at each kernel.
- `make test` saves the screen of each boot to `build/screen-<name>.png`. Look at those pictures when a
  change touches the display.
- `make run-aarch64` and `make run-x86_64` open a QEMU window with serial on the terminal.
- `make image` makes the UTM disk.

## Code

Prefer small code that reads well to a framework. Make an abstraction after the second architecture works,
not before.

## Versions

- The version is `CLARA_VERSION` in `kernel/kernel.h`.
- Each finished piece of work that changes the system bumps the patch number in the same change.
- Work that leaves the system as it was bumps nothing. A page of the website or a document is such work.
- The reason: the number is the number of the system. Each new number becomes a release at the merge. A
  machine that upgrades must not take a system that differs from its own only in the number.
- Add a head for the work to `ROADMAP.md` and the full text to the file of its month in `docs/roadmap/`. The
  first lines of `ROADMAP.md` show the form. The head records the version, or the issue when the work bumps
  nothing.
- `make site` refuses a version with no head, a head with a wrong form, and a head with no text in
  `docs/roadmap/`.
- The picture on the website goes with a new version. Julio said it two times on 2026-11-17, about a caption
  with an older version than the page: "this text is still out-of-sync with the version we're on".
- After the last `make test` of the change, run `make screenshot`. It makes `site/boot.png` from
  `build/screen-aarch64-resumed.png` and writes the version into the picture.
- `make site` stops when the picture has another version than the kernel.
- When `tools/resumed.txt` ends in another way, or types something else into the REPL window, change the
  `alt` text of the picture in `site/index.html` by hand.

## Julio's computer

- `build/disk-<arch>.img` in the main clone is the disk that Julio runs from. `tools/run.sh` without `DISK=`
  works on that disk, and the system on the disk upgrades itself to the newer build.
- Give `tools/run.sh` a `DISK=` with a file of your session, or use `tools/boottest.sh`, which always does
  that. In another worktree, `build/` is another directory, and you touch nothing of his.
  `docs/rules/testing.md` has the details.
- Never play sound on his computer. It can be the middle of his night. `docs/rules/devices.md` says how a
  check by hand keeps the volume at 0.

## What a session leaves

Julio, 2026-11-22, about the calls at the end of the summary of M20: "Make them into GitHub issues".

- Each thing that a session leaves gets an issue before the session ends: a shortcut, a provisional
  decision, a limit, a call that Julio may want to change, a defect that you found and did not correct.
- A line in the summary or in the pull request is not sufficient. The next session starts from the issues.
- File one issue for each thing that can close by itself. Write it like the issues that are there.
- The title has the form `CLOS - CHANGE-CLASS`. The issue has one of his labels (`feature`, `bug`, `chore`)
  and Julio as the assignee.
- A few lines say what happens now, what SBCL answers when the subject is the language, why you left the
  work, where the change goes, and which documents describe the present behavior.
- Type each answer of a kernel at a kernel. Do not write it from memory. A session with the answers in it
  passes only when the kernel says exactly that: `NAME=probe SESSION=file tools/boottest.sh aarch64` takes
  five seconds.
- Look first if the issue is there already (`gh issue list --search`). File it with
  `gh issue create --body-file`.
- A record is not work and gets no issue. Write what you measured and what you checked by hand in the text
  of the work in `docs/roadmap/`.
- `docs/roadmap/loose-ends.md` and `docs/roadmap/ideas.md` have the open items from before 2026-11-22. An
  item stays there until it comes up, in a session or because Julio asks for it. Then it becomes an issue,
  and the item says the number. The pull request that closes the issue removes the item.
- Before you start an issue, read the group of its milestone in `docs/roadmap/loose-ends.md`.
