# Contributing to ClaraOS

ClaraOS is a small operating system that you can read from the first
instruction up. You can help with a report or with a change, and the two
are equally welcome. This page tells you how to do each.

## Report a problem

[Open an issue](https://github.com/the-clara-os/clara-os/issues/new/choose)
and include:

- The version. The boot report names it in its first line.
- The machine: QEMU or UTM, x86_64 or AArch64.
- What you typed, and what came back.

Give the issue a title in the form of the other titles: the place, then
the topic, as in `Emma - Find`.

Do not open an issue for a vulnerability. [SECURITY.md](SECURITY.md) tells
you where to report it. A barrier that keeps you from ClaraOS or its
website is a bug like the others. [ACCESSIBILITY.md](ACCESSIBILITY.md)
lists the barriers that the project knows.

## Make a change

The work comes from the issues. For a change that is larger than a
correction, open an issue first. If the issue exists, say there that you
want to take it. Do this before you write much code.
[DESIGN.md](DESIGN.md) records the decisions that hold for each part of
the system. It is easier
to discuss a different direction before you build it.

[README.md](README.md) lists what a build needs on macOS and on Ubuntu.
Then run:

    make          # both kernels, without a warning
    make test     # the Lisp files under SBCL, then both architectures booted under QEMU

A pull request is ready when:

- `make test` passes. CI runs it again on Ubuntu, in several jobs at the
  same time. The check `build-and-boot` passes when all the jobs pass, and
  no pull request merges without it.
- You ran `make sanitize` and `make test SANITIZE=undefined` for a change
  to the C code.
- You ran `make ansi` for a change to the language, and no test of the
  ANSI test suite that passes on main fails with the change. The workflow
  `ANSI Tests` compares the pull request with the last run on main. Its
  summary names the tests that the change gained.
- The user manual, site/manual.html, shows what a user can now type or
  see, in the same pull request. `make site` stops when the system defines
  a name that the manual does not list.
- Each new part has a check. A Lisp file has its checks in
  lisp/host/tests.lisp. The rest has them in the self-tests of the kernel
  or in a session of the boot test.
- The description says what changes and how you checked it. It has
  `Closes #N` for the issue that it settles.

A change to the system also takes the next patch version (`CLARA_VERSION`
in kernel/kernel.h) and an entry in [ROADMAP.md](ROADMAP.md), which says
how to add one. Two open
pull requests cannot have the same next number. Thus, leave that step
until the review asks for it.

A merge squashes the commits of a pull request, so you do not have to tidy
your branch. [CLAUDE.md](CLAUDE.md) is the long version of this page. It
has the working notes that the project's own sessions follow.
[docs/rules/](docs/rules/) has the rules for each part of the system, with
the cause of each rule. You do not have to read all of it. Look there when
a test or a convention seems odd.

## Conduct and license

The [code of conduct](CODE_OF_CONDUCT.md) applies to everything here.
ClaraOS is under the GPL-3.0 ([LICENSE](LICENSE)), and your contributions
are under it too.
