# Security policy

## Which version is looked after

The newest one, and no other. ClaraOS fixes forward: what is put right goes
into the next version, which is published at <https://claraos.org/releases/>
when the change is merged, and no earlier version is changed. A machine
takes the newest version with `(clara.system:upgrade)`.

## Reporting a vulnerability

In private, with GitHub's form, "Report a vulnerability":
<https://github.com/the-clara-os/clara-os/security/advisories/new>.
Please do not open an issue for it, since an issue is public from the
moment it is written.

It helps to say which version it is (the boot report names it at its top,
in the line that ends `the machine is ours`), which machine (QEMU or UTM,
x86_64 or AArch64), and what to type, or what to send the machine, to see
it happen.

ClaraOS is one person's project, so nobody is on call and no time is
promised. The report is read and answered where it was made. The fix is
published as the next version, with an advisory that names you for the
find unless you would rather it did not.

## What counts

Whatever lets something from outside the machine make it do what it should
not: a packet, a page that Ares opens, a certificate, a release or a
package that no key the machine trusts has signed, a disk or a USB device
that is plugged in, a file of a font or of sound. So does anything wrong
with the way the releases and the packages at claraos.org are built and
signed.

What a form at the prompt can do does not count. ClaraOS has one address
space and no user mode, so whatever runs has the whole machine, and so has
whoever types. That is the design, and [DESIGN.md](DESIGN.md) says why.
