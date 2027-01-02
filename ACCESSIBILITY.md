# Accessibility

ClaraOS is text first. The aim is that a person who does not see the
screen, or who does not use a pointer, can use it:

- The system says what it has to say as text.
- The keyboard reaches what the system does.
- The website and the user manual read well with a screen reader, on a
  small screen and without their colours.

ClaraOS does not meet that aim everywhere. This page tells you where it
stands.

## What works

- **The prompt is text.** ClaraOS sends what it says at its first prompt
  to the serial port and to the screen, and you can type a form at either.
  A terminal on the host is a complete way into the machine, with the
  screen reader, the magnifier and the colours of that terminal. It stays
  one while the window manager runs.
- **The keyboard reaches the windows.** Alt and Tab bring each window to
  the top in its turn. With no window on the screen, they bring back the
  window that you minimized last. Alt and Space open the list of
  applications. The arrows move through it, Enter starts the lit line and
  Escape closes it. Alt and the arrow up maximize a window. Alt and the
  arrow down give it its size again, or minimize it. Alt and `+` make the
  window larger by a step, and Alt and `-` make it smaller. Alt and Shift
  with an arrow move the window by a step, and it stays on the screen.
  Ctrl-D closes a REPL window. The functions of
  `clara.windows` do from a prompt what the pointer does:
  `(clara.windows:launch "Emma" "/notes.txt")` opens an application.
- **You can make the letters larger.** The text windows use each of the
  system's fonts at 9 to 24 pixels. Select the font in Settings or with
  `clara.windows:*text-font*`. The bar and the titles of the windows grow
  with the font of `clara.windows:*font*`.
- **The website asks little of a browser.** It runs no scripts. Its
  pictures have their words. The headings that it draws in the console's
  font carry their text for a screen reader. Its one animation stays still
  for a reader who asked for less motion. It is light or dark as the
  reader's system is.

## What does not work yet

- The system has no screen reader and no speech. A window shows a picture.
  The host can read out only the prompt on the serial port ([#356][356]).
- The window manager is made for a pointer:
  - You take hold of a window by its title with the pointer.
  - You highlight text with the pointer only ([#157][157]).
  - Alt with `+` and Alt with `-` change the size of the focused window by
    a step, and Alt and Shift with an arrow move it by a step ([#762][762]).
    For any other size or place you use the pointer or a function at a
    prompt.
- There is no magnifier, and Settings has nothing for colours or contrast
  ([#214][214]).

## Report a barrier

[Open an issue](https://github.com/the-clara-os/clara-os/issues/new/choose)
and say what you tried to do, on which machine, and with which assistive
technology if you used one. The project files it and works on it like each
other bug.

[157]: https://github.com/the-clara-os/clara-os/issues/157
[214]: https://github.com/the-clara-os/clara-os/issues/214
[762]: https://github.com/the-clara-os/clara-os/issues/762
[356]: https://github.com/the-clara-os/clara-os/issues/356
