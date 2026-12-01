# Accessibility

ClaraOS is text first, and the aim is that it can be used by someone who
does not see its screen or does not use a pointer: what the system says
should be there as text, and what it does should be within reach of the
keyboard. The website and the user manual should read well with a screen
reader, on a small screen, and without their colours. That aim is not met
everywhere, and this page says where things stand.

## What works

- **The prompt is text.** What the system says at its first prompt goes to
  the serial port as well as to the screen, and a form can be typed at
  either. A terminal on the host is a whole way into the machine, with
  whatever screen reader, magnifier and colours that terminal has, and it
  stays one while the window manager runs.
- **The keyboard reaches the windows.** Alt and Tab brings each window to
  the top in its turn, Ctrl-D closes a REPL window, and the functions of
  `clara.windows` do from a prompt what the pointer does:
  `(clara.windows:launch "Emma" "/notes.txt")` opens an application.
- **The letters can be made larger.** The windows of text are written in
  any of the system's fonts at 9 to 24 pixels, picked in Settings or with
  `clara.windows:*text-font*`.
- **The website asks little of a browser.** It runs no scripts. Its
  pictures have their words, the headings that are drawn in the console's
  font carry their text for a screen reader, its one animation stays still
  for whoever has asked for less motion, and it is light or dark as the
  reader's system is.

## What does not, yet

- The system has no screen reader and no speech. What a window shows is a
  picture, and only the prompt on the serial port is text that the host
  can read out ([#356][356]).
- The window manager is made for a pointer. Its list of applications opens
  with a click and is not walked with the keys ([#355][355]), a window is
  taken hold of by its title with the pointer, and text is highlighted
  with the pointer alone ([#157][157]). A window is minimized, maximized
  and given another size with the pointer, or by a function at a prompt,
  and no key does it or brings a minimized window back ([#365][365]).
- There is no magnifier, and Settings has nothing for colours or contrast
  ([#214][214]). The letters of the bar and of the titles are cut off
  above 16 pixels ([#177][177]).

## Reporting a barrier

[Open an issue](https://github.com/the-clara-os/clara-os/issues/new/choose)
and say what you were trying to do, on which machine, and with which
assistive technology if one was involved. It is filed and worked like any
other bug.

[157]: https://github.com/the-clara-os/clara-os/issues/157
[177]: https://github.com/the-clara-os/clara-os/issues/177
[214]: https://github.com/the-clara-os/clara-os/issues/214
[355]: https://github.com/the-clara-os/clara-os/issues/355
[356]: https://github.com/the-clara-os/clara-os/issues/356
[365]: https://github.com/the-clara-os/clara-os/issues/365
