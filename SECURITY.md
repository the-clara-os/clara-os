# Security policy

## Supported versions

Only the newest version gets fixes. ClaraOS fixes forward: a fix goes into
the next version, and no earlier version changes. The project publishes
each version at <https://claraos.org/releases/> when its change merges. A
machine takes the newest version with `(clara.system:upgrade)`.

## Report a vulnerability

Report it in private with GitHub's form, "Report a vulnerability":
<https://github.com/the-clara-os/clara-os/security/advisories/new>.
Do not open an issue for it, because an issue is public from the moment
you write it.

It helps when the report has:

- The version. The boot report names it in its first line, which ends
  `the machine is ours`.
- The machine: QEMU or UTM, x86_64 or AArch64.
- What to type, or what to send to the machine, to see the problem.

ClaraOS is one person's project. Nobody is on call, and the project
promises no time for an answer. The maintainer reads the report and
answers it where you made it. The fix comes out as the next version, with
an advisory that names you as the finder unless you prefer that it does
not.

## What counts

A vulnerability lets something from outside the machine make the machine
do what it must not do. These come from outside:

- A packet.
- A page that Ares opens.
- A certificate.
- A release or a package that no key that the machine trusts signed.
- A disk or a USB device that someone plugs in.
- A font file or a sound file.

A fault in how the project builds and signs the releases and the packages
at claraos.org counts too.

What a form at the prompt can do does not count. ClaraOS has one address
space and no user mode. Thus, each program has the whole machine, and so
does the person who types. That is the design, and [DESIGN.md](DESIGN.md)
gives the cause.
