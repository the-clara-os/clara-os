# Contributing to ClaraOS

ClaraOS is a small operating system that is written to be read. A report
of something that does not work is as welcome as a change, and this page
says how each of them goes.

## Reporting something

[Open an issue](https://github.com/the-clara-os/clara-os/issues/new/choose)
and say which version it is (the boot report names it at its top), which
machine (QEMU or UTM, x86_64 or AArch64), what you typed and what came
back. A title in the form of the others helps: where it is, then what, as
in `Emma - Find`.

A vulnerability does not go into an issue. [SECURITY.md](SECURITY.md) says
where it goes. Something that keeps you from using ClaraOS or its website
is a bug like any other, and [ACCESSIBILITY.md](ACCESSIBILITY.md) has what
is known of those.

## Changing something

The work comes from the issues. For anything larger than a correction,
open an issue first, or say in the one that is there that you would like
to take it, before you write much: [DESIGN.md](DESIGN.md) has what was
decided and why, and a change that goes another way is easier to talk
about before it is built.

[README.md](README.md) has what a build needs, on macOS and on Ubuntu.
Then:

    make          # both kernels, without a warning
    make test     # the Lisp files under SBCL, then both architectures booted under QEMU

A pull request is ready when:

- `make test` passes. CI runs it once more on Ubuntu, in several jobs at
  once, and nothing is merged without the check `build-and-boot`, which
  passes when all of them have.
- A change to the C has also been through `make sanitize` and
  `make test SANITIZE=undefined`.
- A change to the language has been through `make ansi`, and no test of
  the ANSI test suite that passes on main fails with it. The workflow
  `ANSI Tests` holds a pull request against main's last run, and its
  summary names the tests that the change gained.
- What it gives a user to type or to see is in the user manual,
  site/manual.html, in the same pull request. `make site` stops when the
  system defines a name that the manual does not list.
- What is new comes with a check of it: in lisp/host/tests.lisp for a file
  of Lisp, in the kernel's self-tests or in a session of the boot test for
  the rest.
- It says what changes and how that was checked, and has `Closes #N` for
  the issue that it settles.

A change to the system also takes the next patch version (`CLARA_VERSION`
in kernel/kernel.h) and an entry in [ROADMAP.md](ROADMAP.md). Two open pull
requests cannot both have the next number, so leave that step until the
review asks for it.

Pull requests are merged by squashing, so the commits of a branch need no
tidying. [CLAUDE.md](CLAUDE.md) is the long version of all this: the
working notes that the project's own sessions follow, with the reason for
each rule. Nobody has to read it whole, and it is the place to look when a
test or a convention seems odd.

## Conduct and license

The [code of conduct](CODE_OF_CONDUCT.md) holds for everything here.
ClaraOS is under the GPL-3.0 ([LICENSE](LICENSE)), and what you contribute
is under it as well.
