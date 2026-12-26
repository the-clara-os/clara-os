# Rules: Windows

This file has the rules for work on this part of ClaraOS: the window manager, the bar and its clock, the menu, windows of text (the terminal), the REPL window, the cursor of a line, the history, highlighting and the clipboard, parentheses, Settings.

Read it before you change the part. `CLAUDE.md` has the rules that hold in each session, and the
section "Windows" of `DESIGN.md` has the decisions.

These rules were in one list in `CLAUDE.md` until 0.0.350, and most of them have the old voice. A rule
that says "above" or "below" names another rule of that list, which can be in the file of another part
now. When you change a rule, rewrite it in the new voice.

- The launcher's list has applications and, under a line, commands
  (`clara.windows:define-command`): a command is a function that is called
  in a thread of its own and that nothing waits for, where LAUNCH waits
  for an application's window. The tests' desk has the commands that a
  test gives it and no others (`new-desk :commands`), like its
  applications; `*defined-commands*` are the ones that the files defined.
- The order of that list (Julio's issue #42) is the order of
  `*applications*` and of `*commands*`, which `clara.windows:move-up` and
  `move-down` change a place at a time, each by making a new list
  (`exchanged`) and never by changing the one that is there: the tests
  hand in lists of their own. Nothing leans on where an application
  stands. START launches the one with the lowest `number`
  (`first-defined`), which is the REPL, and not the first of the list. A
  list that is open while its order changes is painted again where it is
  (`rearranged`); it is not shut, as it is by what makes it longer or
  shorter. `*arranged*` says that the order is the user's, which it is
  once a line has moved. `clara.windows::arrangement` gives such an order
  to lisp/system.lisp, which writes it into the account of a world that
  leaves, `(:applications "REPL" ...)` and `(:commands ...)`, and
  `clara.windows::arrange` puts it back in the world that is made again
  (`in-order`: the account's names in their order, and what it does not
  name behind the name that it was defined after). Those two are the
  system's, like the account, and are not exported. `new-desk` of the
  tests makes the order nobody's again. A session that moves a line does
  it where no later line of the session clicks on the list by its place:
  tools/upgrade.txt does, before and after its upgrade.
- The prompt's variables (lisp/listener.lisp, lisp/boot.lisp; Julio's
  issue #326). A listener sets `*`, `**`, `***`, `/`, `//`, `///`, `+`,
  `++`, `+++` and `-` for every form.
  - `evaluated` is a macro on purpose. A function there puts a call of
    the listener's into every list of calls that the debugger shows, and
    tools/session.txt and the manual count those calls.
  - `answer-lines` binds all ten, so each listener has its own. The
    debugger runs inside a listener and shares that listener's.
  - `(cl::%self-test)` can run at a prompt, where the ten are set. A
    text of the self-test that reads one binds it first.
- The kinds of a text (issue #106, 0.0.316). `scan` (lisp/syntax.lisp)
  is the one pass that finds the parentheses and the kinds. The host
  tests hold it against the reader of SBCL (`read-kinds`,
  `scanned-kinds`). A new kind gets its entry in `*tints*`, in `*kinds*`
  of the tests and in `editor-tints`, which every check of Emma's
  window uses.
- Presses and the wheel (issues #158, #149 and #134, 0.0.317 and
  0.0.318). The window manager counts the presses (`count-press`) with
  the time of `milliseconds`. The host tests give that time themselves
  (`*now*`, `*press-gap*`): two presses of one check are a double click
  only when the check wants one. A window gets `(:click x y count)`
  and `(:wheel steps)` when it asked with `:click` and `:wheel`. An
  application that has something to move takes the wheel. One step is
  three rows in a terminal and Emma, six lines in Ares, and one line
  of the selection in Jaid, Parker and Settings. In a session,
  `^M mouse_move 0 0 1` is one step of the wheel away from the hand.
- The list of applications has categories (issue #104, 0.0.319).
  `*menu*` is T, or the name of the category whose applications show.
  The desk of the host tests has no categories (`new-desk`,
  `:categories`), so the older checks see the flat list. A session
  that launches an application goes through its category: the pointer
  on the line of the category, then the press on the application.
- Windows (lisp/windows.lisp, the package CLARA.WINDOWS). Nothing there
  draws on the screen: what changes what the screen should show calls
  `damaged` with the rectangle, and `settle` puts the dirty rectangles
  together again on `*back*` and shows them (`compose`), all with `*lock*`
  held. A window's surface is its thread's to draw on; this file only
  copies from it. What a window is told (its KEY, POINTER, DRAG and CLOSE
  functions) and what a click launches are called after the lock is let
  go, in the thread of the keyboard or the mouse, which is where
  `key-typed` and `pointer-moved` run (`clara.input:send-keys-to`,
  `send-pointer-to`); `pointer-moved` is in one thread at a time since
  0.0.116, the thread of the mouse or the tablet that found nobody
  telling, and hears every change of the pointer in its order
  (`tell-pointer`, lisp/input.lisp). A new layer goes into `compose` and into
  `should-show` of the host tests, and a new part of a frame into
  `paint-window`, `part-at` (which `window-at` asks) and the tests' `window-rule`: the tests hold
  every pixel of the screen against that rule after each thing they do
  (`new-desk`, `wrong-pixels`), and a walk of random steps does it 160
  times. What is the same for every pixel of one look, the windows that
  there are, what the launcher's list has (`menu-facts`) and what the
  bar says (`bar-says`), where the titles of the windows stand and on
  which ground (`bar-places`) and which picture the pointer is (`pointer-picture`),
  `wrong-pixels` asks for once and hands to the
  rules: asked for each pixel, it was more than a second of every run. START is for a user and RESUME for the boot: `lisp_main` calls
  RESUME, having looked for the package, and RESUME starts the window
  manager when `*running*` was true in the world that was saved. A
  terminal (lisp/terminal.lisp) is a window with cells and a stream; the
  REPL, the listener in a window (`clara.terminal:repl`), is its
  application, the first that is defined, which START launches. That is
  the application's name, in the launcher's list, on its window and for
  its thread (Julio's issue #40; it was the Listener until 0.0.49). What
  reads, evaluates and prints there and at the serial port is still the
  listener (lisp/listener.lisp, the package CLARA.LISTENER), and the
  thread at the serial port is still named so. Ctrl-C there is
  `clara:interrupt-thread`. A terminal keeps what its rows say (issue
  #46): `line` is the row that is being written, `kept` a ring of the
  finished ones (`keep-row`, `kept-row`), and `back` how many rows before
  the last ones the window shows, which Page Up and Page Down change in
  the thread of the keyboard (`scroll`, with the terminal's lock). Whatever
  draws a character checks `back` first, and whatever changes what a row
  says changes `line` as well as the pixels: the tests hold the pixels
  against the rows after going back and forth (`rows-show-p`). What
  the bar, the list and the titles say goes through `label`, which writes
  halfway up a strip in the window manager's letters: the font that
  `clara.windows:*font*` names, which START makes and `redraw` makes again
  (`*letters*`), or the
  console's when that is NIL or the font cannot be had. The strips keep
  their heights, so a rule of the tests for a new piece of text takes its
  place from `label-rule`.
- Minimizing, maximizing and other sizes (Julio's issue #99; DESIGN.md has
  what was decided). A window that is minimized is in `*minimized*` and
  not in `*windows*`, and its `open` is NIL: whatever goes through the
  windows there are and means all of them goes through both (`unfinished`
  does, `close-window`, `rename-window`, `stop`), and `present` is the
  check for a function that takes either, where `on-screen` is for one
  that needs the window on the screen. The bar has the title of every
  window, on the screen or minimized (Julio's issue #419; DESIGN.md has
  what was decided): `bar-windows` reads them from `*made*`, in the order
  in which they were opened, and `slot-width`, `slot-at`, `paint-desk`
  and `press` go by that list, in the room that `bar-words` leaves. The
  title of the window that has the
  focus is lit there, so what changes a title, the list or the window
  on top says `bar-damaged` (`raise`, `unlink`, `open-window`, `minimize`,
  `come-back`, `rename-window`, `close-window`). The tests' `bar-places`
  gives each title its place and its ground, and `bar-rule` holds the
  bar's pixels against them. A session that clicks a title counts the
  places from the first window that was opened (tools/session.txt,
  `bar-is`). The boxes of a
  band are `window-boxes`, worked out by `boxes` when the window is opened
  and whenever it has another width, and `paint-window` and `part-at` go
  by that list alone, so a new box is a line of `boxes`, of `sign` and of
  `press`. The size of a window is its program's to give: nothing in
  lisp/windows.lisp makes a surface for a window that is open but
  `new-surface`, which the program calls; what the pointer, the box and
  `resize-window` do is `wish`, which keeps where the window is to lie
  (`window-wish`) and gives back a function that tells the program, to be
  called once the lock is free, like everything that a window is told.
  `new-surface` moves the window to the wish's place, notes what it was
  before it was maximized (`window-kept`) or forgets it, and lets go of an
  edge that the pointer has (`*sizing*`). The outline of an edge that is
  held is a layer in `compose`, and whatever ends `*sizing*` says
  `outline-damaged` while it still holds. The pointer's picture is
  `*shape*`, which `settle` sets from what is under the pointer (`shape`)
  before it puts anything together: nothing else sets it, and a new
  picture is a pair of bitmaps, a line of `picture` and a line of the
  tests' `pointer-picture`, whose `around` holds every edge against what
  lies around its fill. The tests' rule has each of these a second time:
  `box-signs`, `bar-places`, `edge-rule` and `pointer-shape`,
  `outline-rule`. `wrong-pixels` asks for the bar's places and the
  pointer's picture once for a look, as for the windows; `box-signs` is
  asked only for a pixel of a band, since it makes a list. A test that
  clicks in the bar where the titles are says what the bar's name is
  (`*bar-name*`), or the places are as wide as SBCL's version is long.
  A terminal takes any size (`resize` in lisp/terminal.lisp, which the
  window is opened with): it has the cells that there is room for, the
  rest is paper, and at another width `lay-out` puts the lines together
  from the rows (`any-row`, `joined`, `spare-p` for the cell that an emoji
  left to nobody) and lays each out again (`wrapped`). Whatever the
  terminal remembers as a row by its number and a column has to be in
  `remembered-rows` and be handed to `moved` at the end of `lay-out`: the
  cells of the line that is read, of the lines before it, `point`,
  `match`, `pressed`, `marked`; a new such place that is left out points
  into other text after the first resize. The terminal's surface, columns
  and rows are other ones afterwards, so nothing there keeps one of them
  outside the structure, and everything that draws has the lock. In the
  tests, a terminal that was given sizes at random is held against one
  that had the last size all along (`rows-of`, `size-of`, the pixels of
  both), `face-says-rows-p` holds every cell and the margins of a window
  against its rows, and `lines-of` says what the lines are, which no size
  changes. Emma, Jaid, Parker and Ares each have a `resize` that their
  `happened` calls for `(:resize width height)`: a new surface, columns
  and rows, `shown` made anew, the status row's ground down to the lower
  edge and across (`margins-wrong` in the tests), and the list or the
  text begun no further down than leaves the window full. Ares's `resize`
  lays the page out again for the new width (`laid-again`), of what was
  read of it, which a page keeps for that (`page-tree`, set by `lay-page`:
  a page that is made in another way has to have one), and `show-page`
  does the same for a page that the window goes back to; the tests hold
  such a window against one that was opened at that size (`surface-bytes`).
  An application that is given the ability opens its window with `:resize
  t` and answers every wish with `new-surface`, with the size that it
  takes.
  tools/session.txt opens a terminal of its own for it (`*wide*`), writes
  a line of 180 characters, and takes the window by its box, by its edge
  and by the box that minimizes with QEMU's mouse, and by its title in
  the bar; it leaves the REPL's window alone, whose lines the later
  sessions count. What a step expects there goes by the screen that the
  machine has (`wide`, `laid`): 800 by 600 pixels on AArch64 and 1280 by
  800 on x86_64, which the first x86_64 boot of this piece found out. And
  a move of QEMU's mouse and a button are each waited for (`pointer-at`)
  before the next is sent: the machines have a mouse and a tablet, each
  with a thread, and a move and a press that were sent in one step came
  in the other order on x86_64, where the press then landed before the
  move. A button that comes up may share a step with the move after it,
  where nothing is held that the move would take along. Until 0.0.116
  such a step could end in a press that nobody made, when the mouse's
  thread gave way to the tablet's between reading the buttons and
  telling the window manager (issue #431): `(BACK NEVER T)`, or a
  `pointer-at` of such a step that answered NEVER, in all three of
  them between 2026-12-05 and 2026-12-06. The buttons are read where
  they are written since, and the window manager hears the changes in
  their order (`move-pointer`, `tell-pointer`, lisp/input.lisp), so a
  session that fails there now is looked into and not run again. Until
  0.0.118 the size of a window could be read a moment before its place
  (issue #386), and a first session answered `(MAXIMIZED OK (60 300)
  OK)` by it, once on each of the three machines. `window-size` and
  `window-position` take `*lock*` since, which `new-surface` holds from
  the size to the place, so a session that fails there now is looked
  into as well. A function that reads what another thread writes under
  `*lock*` in more than one step takes the lock too, and is therefore
  never called with it held: a lock is not taken twice.
  Each step of a
  session costs the first boots about a third of a second, whatever it
  does: the twelve of this piece are seven seconds of the first x86_64
  boot. These tests look at whole screens, which is what costs
  there: their screens are small and their walks short, three seconds
  of the run on the Mac, where they took eight as they were first
  written. With them the host tests took 121.9 seconds on a slow runner
  of CI, of the two minutes that they had, and Julio gave them three
  (issue #122, below, under CI).
- Parentheses (lisp/syntax.lisp, the package CLARA.SYNTAX, Julio's issue
  #47; DESIGN.md has what was decided). `scan` goes through a text the way
  kernel/lisp/read.c reads one, so what the reader takes for a string, a
  comment or a name is changed in both, and the tests' second opinion is
  SBCL's reader behind a table of their own (`read-parentheses`): a new
  case goes into the list of texts there that were written to be hard. A
  state is never changed, since whoever keeps one keeps it for a text
  that has not changed: Emma's `states`, beside `known`, the lines that
  they are of, and a terminal's `start`. In a terminal a row's colours
  are `tints` and `tinted`, kept in step with `line` and `kept` wherever
  those change (`keep-row`, `old-row`, CLEAR, the rings as they grow);
  `put` with no ink takes the colours of the cells that it writes; and
  whatever draws a row from what it says draws its colours (`repaint`,
  `draw-cell`). The hint is drawn and taken away with the cursor,
  `show-cursor` and `hide-cursor`, around everything that draws. `echo`
  is how a line that is read there is echoed, called by
  `clara.console:read-edited-line`, and what it remembers of where a
  character was drawn is a row by its number (`count`), not by its place
  in the window. The listener binds `clara.listener:*begun*` around the
  line that it reads; a line that is read with the variable NIL is some
  program's, begins a text of its own and is not remembered. In Emma,
  `paint` works out the cells of the rows in sight that are not ink on
  paper, and `shown` holds a row's text with them, so a row whose colours
  alone have changed is drawn again. In the tests the colours are written
  out (`*levels*`, `+stray+`, `+hint+`), `row-tinted-p` and the fourth
  argument of `wrong-cells` name the cells that are in them, and
  `editor-tints` asks SBCL's reader about the editor's whole text: a text
  that a test types into an editor has to be Lisp as far as it goes, or
  the run fails with that. A session holds a row against letters that it
  draws beside it (`shows`, with the cells in other colours after the
  text), and sees the hint by typing with `^M sendkey` and no Enter.
- Where a line begins, and the guides (Julio's issue #324; DESIGN.md has
  what was decided). lisp/syntax.lisp says how far in a line begins that
  goes on inside a form (`indentation`), from the names in `*indents*`,
  and where the guides of a line are (`guides`). It reads nothing: it
  goes through the text as `scan` does (`things`, `thing-end`), so a
  change to what `scan` takes for a string, a comment or a name is made
  there too, and a new form with a body is a line in `*indents*` and a
  case in the tests' table (`begins-at`). In a terminal the blanks are
  the line's own: `begin` works them out with the guides
  (`first-blanks`, `under`), `clara.console:read-edited-line` begins the
  line with them (BEGIN), and they are counted as the form stands in the
  window, behind whatever prompt each line has. A guide there is a blank
  that has a colour, so everything that keeps and draws the colours
  keeps and draws the guides, and nothing else may give a blank a
  colour. `paste` puts `+pasted+` before a line that follows another,
  and that line loses the blanks it was given. In Emma `enter` is the
  key, `paint` adds the guides of each row (`guide-cells`), and `render`
  draws them after the row's cells. The serial console and the screen of
  the first prompt give no blanks. In the tests `+guide+` is the colour,
  a blank whose tint is `+guide+` is a guide to `row-tinted-p`, the
  fifth argument of `wrong-cells` names the guides, `editor-guides` asks
  SBCL's reader where they are, and `ref-plain-key` does Enter the slow
  way. A row of a terminal that has the cursor in one of its blanks is
  not looked at with `typed-p`: that cell has the cursor's bar. A
  session names a guide as a tint without a level, `(column nil)`.
- Highlighting, cutting, copying and pasting (Julio's issue #48; DESIGN.md
  has what was decided). What was cut or copied is
  `clara.windows:clipboard`, one string for all the windows, which a
  program sets with SETF. Nothing else of it is the window manager's but
  the moves of the pointer: a window that was opened with `:drag` is told
  where the pointer is while the left button is down that went down on
  its inside (`*held*`, and `+slack+` for a hand that is not still), in
  the thread of the mouse, and a window with `:events t :drag t` keeps
  `(:drag x y buttons)`, one for all the moves that nobody took
  (`post-last`). A window that did not ask is told nothing new. A program
  highlights for itself. In a terminal a place is `(row . column)`, the
  row by its number like the cells of a line that is read (`row-number`),
  `marked` is two places in the order of the text, and whatever draws a
  cell asks `ground` what the cell stands on: a new way of drawing there
  goes through `draw-cell` or `draw-row`, or does what `relight` does for
  `put`, or what is highlighted is drawn over on paper. `joined` is the
  third ring, kept in step with `kept` and `tinted` wherever those change
  (`keep-row`, `old-row`, CLEAR, the rings as they grow): it says that a
  row's line went on in the next, which `new-row` is told by whoever
  starts a row for a character that had no room, and what is copied goes
  by it. `pointed` and `dragged` run in the thread of the mouse and draw,
  with the terminal's lock, as `scroll` does in the keyboard's. What
  Ctrl-V types goes to `keys` whole, past `+keys-limit+`, without the
  characters that are no text. In Emma what is highlighted is the text
  from `mark` to the cursor (`marked`), `paint` adds its cells
  (`lit-cells`), and whatever changes the text, or moves the cursor by a
  key, sets `mark` to NIL, or the mark is a place that the text no longer
  has: `take-marked`, `read-in`, the keys of `moving-p`. `pressed` is where
  the button went down, and any key takes it away, for the same reason.
  In the tests `+highlight+` is the ground, `lit-p` a row of the terminal
  with cells on it, `editor-tints` says what is highlighted by counting
  characters through the whole text, and `ref-point`, `ref-drag` and
  `ref-key` are the pointer and the keys of the second editor: a key that
  has to do with what is highlighted is taught to `ref-key` and to the
  walk. An expectation there that names a row with the cursor in it ends
  before the cursor's cell, as for the colours. A session presses and
  moves QEMU's mouse a step at a time and holds a row against `lit`
  (tools/session.txt), which draws the same letters with some of them on
  the highlight's ground. It waits for every row that it looks at
  (`until`, with all the rows of one look in its test), also where the
  row should be as it was: the window's own thread may be drawing the
  row at that moment, text first and colours after, and a slower machine
  shows it. The first run of CI for #48 failed on a row that was read
  once, right after a button had come up.
- History (Julio's issue #49; DESIGN.md has what was decided). The lines
  that a listener read in a terminal are `clara.terminal::*history*`, the
  newest first, one list for all the windows, which a program reads and
  sets with `clara.terminal:history`, a copy both ways. Nothing changes
  that list in place. `remember` and `set-history` make a new list with
  `*history-lock*` held, because a window that goes through the lines
  keeps the list that it found. In `read-text-line`, `asked` is that
  list, taken at the first arrow. `at` is the place in it, and `left`
  holds the lines that the arrows left, as they were left. A line is remembered in `read-text-line` and
  nowhere else, and only a listener's, one that was read while
  `clara.listener:*begun*` was a string. `clara.console:read-edited-line`
  knows nothing of any of that: it asks RECALL about a key that types no
  character, and a line that RECALL gives stands in the place of the one
  that is there, through the one function that every change to a line
  goes through, `becomes` (below, under the cursor of a line). In the
  tests a listener's line
  that an earlier test typed is among the lines, so a test that looks at
  them sets them first, and the section ends with none; that an arrow
  did nothing is seen by typing a character after it, since a row that
  shows what it showed says nothing of whether the key was read; and the
  walk of keys holds the arrows against a row of slots, which is taught
  whatever the arrows learn. A session presses them with `^M sendkey up`
  and waits for a row that differs from what the row showed before. The
  lines of a session's world are the ones that it typed into a REPL's
  window, by `^T` or by `sendkey` and `ret`: tools/session.txt asks for
  them once and tools/resumed.txt again, in the world that came back, so
  a line that is typed into such a window before either changes both
  lists.
- The cursor of a line (Julio's issue #77; DESIGN.md has what was
  decided). `clara.console:read-edited-line` keeps the line and how many
  of its characters stand before the cursor (`point`), and whatever
  changes either goes through `becomes`, which tells ECHO the two, the
  line as it is and the place, and nothing of what changed. Without ECHO,
  the cursor is at the end of the line. The stream gets a rubout and a
  character at a time, as far as the two lines differ. Delete then does
  what Backspace does, because the Backspace key of a terminal on the
  serial port sends that code. With ECHO, Delete takes out the character
  at the cursor, and at the end of the line the character before it.
  `becomes` is told how many of the line's first
  characters are as they were, and a key at the end of a line calls
  nothing there that it did not call before a line had a cursor:
  `alike` is for a line that RECALL gives where nobody echoes. The boot
  that collects at every safe point types tools/stress.txt on that
  console, a thousand characters, and every call of a function in Lisp
  and every turn of a loop is a collection there. A look through the
  line at every key, which the first commit of 0.0.79 had, took that
  boot from 410 seconds to 723 on CI, and the same boot of the kernel
  that checks itself past its job's hour. After a change to what a key
  at the first prompt goes through, hold the time of aarch64-stress-code
  against main's on the Mac before CI does it (that session was in
  aarch64-stress before 0.0.243). RECALL is asked with the key, the
  line and the place, and gives a line and a place, two values; what it
  gives is typed (`typeable`) unless it is the line itself. The codes of
  the arrows are lisp/input.lisp's, which is loaded after
  lisp/console.lisp. So `read-text-line` in lisp/terminal.lisp says what
  an arrow means. Left, right, Home, End, Ctrl-A, Ctrl-E, Ctrl-K, Ctrl-W,
  Alt-Left and Alt-Right work in each line that a window reads. Up and
  down work in a listener's line only. In the terminal,
  `echoed` is the line as the rows show it, `cells` where each of its
  characters was drawn, the last one first, and `point` the cell of the
  character that the cursor stands before, or NIL at the line's end.
  `echo` takes back what stands behind the characters that the two lines
  begin with alike (`take-back`, from the line's end, with the window
  drawn once afterwards when rows came back into it: `later`) and draws
  what the new line has there (`gain`), each parenthesis in the colour
  that one `scan` of the whole line gives it. A new way of changing a
  line is another line handed to `becomes`: nothing draws a character of
  a line but `gain`, and nothing takes one back but `take-back`, or
  `cells` no longer say where the line is. `show-cursor` draws the bar
  at `point` when the window shows its row, the hint is for the
  character before the cursor, and CLEAR and `begin` forget `point` with
  `cells`. The arrows pass a character that takes no cell (`shows-p`,
  `leftwards`, `rightwards`). In the tests `echoed` tells the terminal a
  line and a place as the line editor would, after `begins`, with no
  thread and nothing to wait for; `line-shows-p` holds the rows against
  strings with the bar under the cursor's cell (`cell-barred-p`), which
  `row-shows-p` cannot, an expectation of whose row ends before the
  cursor; `work` counts what one call takes back, draws and draws again,
  which is how the tests know that a character at the end of a line is
  still one cell drawn; the walk of lines and places holds every step
  against a string and a number; and the walk of keys has the arrows
  left and right, Home, End and Delete among its keys. A key that the
  line editor learns is taught to both walks. tools/resumed.txt presses
  the arrows in the REPL's window of the world that came back, whose
  prompt is in its fourth row by then, and types into the middle of a
  line that the arrow up brought back: the line that it reads is one
  more for tools/upgrade.txt to count, and the picture on the website
  shows it, so its `alt` in site/index.html says so.
- Text in cells, and the letters of a window (Julio's issue #51; DESIGN.md
  has what was decided). `clara.draw:draw-cells`, `cell-width` and
  `cell-height` are text a character to the cell: in the console's letters
  without a font, and through lisp/type.lisp with one (`draw-cells` and
  `cell-width` there, which `provide-fonts` hands over with the other three
  functions). A cell of a font is as wide as the widest of the characters
  from the space to the tilde moves on, which is kept beside the font
  (`kept-wide`) and goes when the fonts let go of their glyphs. A character
  is cut at its cell: `draw-cells` draws a glyph whose picture lies within
  its cell as it is, and any other under `with-clip`, and the two ways have
  to come to the same pixels, since a window draws now a row and now one
  cell of it. The terminal, Emma, Jaid and Parker each keep `font`, `wide`
  and `high` in their structure from when the window opens, and draw every
  string with `clara.draw:draw-cells` and that font: none of the four names
  `clara.font:+width+` or `clara.draw:draw-text` any more, and a new piece
  of drawing there asks the structure how large a cell is. A cursor that is
  taken away in a terminal draws its cell again from what the row says
  (`hide-cursor`), because the bar lies over the foot of a letter that has
  one. How many columns and rows a window has is in the structure as well,
  and is another number after the window was given another size (above). Which font is `clara.windows:*text-font*`, which
  `clara.windows:text-font` reads as a window opens, in the thread that
  opens it, and `:font` for one window, where NIL is the console's letters;
  `font-said` is what makes a font of that variable and of `*font*`. As the
  system comes it is NIL, so every session and the picture on the website
  are in the console's letters.
- In the tests `*cell-font*` is the font that the windows of a test are
  written in, and whatever holds cells against what they should show goes by
  it (`cell-size`, `cell-pixel`, `cell-shows-p`, `bar-at-p`, `wrong-cells`,
  `pointer-in`): bind it with LET around the checks. `*terminal*`, `*out*`
  and `*face*` are set with SETQ there, and so is
  `clara.windows:*text-font*` where an application's thread is to read it,
  since a thread that SBCL starts sees nothing of a LET. `new-desk :fonts`
  puts files of fonts/ among the system's. The font of those tests is Mono
  at 15 pixels, bold, because some of its glyphs reach out of their cells
  (`reaches-out-p`): cells in a font whose glyphs all fit say nothing about
  the cut. An expectation that names the row with the cursor in it ends
  before the cursor's cell, as everywhere. tools/resumed.txt opens a
  terminal in two fonts and counts the pixels of its window, numbers that
  the same forms give under SBCL: that was the first session's until
  0.0.67, and cost the first x86_64 boot most of a second that it had not
  got then (issue #213). tools/session.txt launches the REPL, Emma and Jaid in
  a font; it unloads Emma again, since the session of the world that came back
  wants no package of hers there. The files of Serif say how far their
  letters reach below the baseline as a distance, 236, where a number below
  nought is meant, and `fit` takes either: `*font-facts*` has what FreeType
  reads, the number as it stands.
- The clock (lisp/windows.lisp, Julio's issue #57; DESIGN.md has what was
  decided). What the right-hand end of the bar says is `*time*`, the words
  that the function of `clara.windows:*clock*` made of a time, and before
  them `*name*`: `paint-desk` draws the two from the right, and `bar-says`
  of the tests is the same rule written a second time, so a change to
  where either stands is a change to both. Only `tell-time` changes the
  words, with the lock, and it calls the bar dirty from the button on. The
  function is called outside the lock and only in the clock's thread
  (`keep-time`, `*timekeeper*`), never by START: a world that was saved
  with a clock that does not come back has to start. The thread asks the
  function every second (`clara.windows::*beat*`, the seconds that it
  sleeps until, is 1), which costs a hundred thousandth of the second and
  is what lets a time zone that was set show at once. It is paid for by
  every boot that runs the window manager, and the boot that collects at
  every safe point runs none: should one ever, the clock is the first
  thing to be given a longer beat there. With NIL for the beat START
  makes no thread, and that is how lisp/host/tests.lisp runs. A thread
  that woke by SBCL's clock would draw on a test's screen in the middle of
  a check, so there the tests tell the time themselves, a time of their
  choosing, and say what the bar should be saying in `*bar-clock*`. No
  host test waits for a second to be over, since the host tests' seconds
  are counted (issue #122): that the thread wakes by itself is
  tools/resumed.txt's to show, on all three machines, in the world that
  came back, whose boots take seconds. It is not tools/session.txt's:
  that session is typed at three machines, and on a slow runner of CI the
  first x86_64 boot took 175 s of the 180 s that a first boot had (issue
  #626: a first boot has `TIMEOUT=300` in the Makefile's lines from 0.0.243),
  so nothing that waits, and no function that has to be compiled for it,
  goes into that session for a thing that another boot can show. A
  session never shows the time. It holds the bar against
  `clara.windows::*time*` (`bar-shows`, defined in tools/resumed.txt, inside
  a PROGN) and the words against `(clara.windows:day-and-time
  (get-universal-time))`, inside `until`, since a minute can end between
  two looks. And one more thread runs with the window manager: a count of
  threads in a session is one higher than it was before 0.0.63.
- A thread that is stopped while it reads the disk, by
  `clara:destroy-thread` or by a Ctrl-C, is stopped when the disk has
  answered (issue #174, since 0.0.114; before that it left the disk
  refusing every read after it). A session still closes an application by
  its own key, `(clara.windows:key-typed 17)`, and 4 for a REPL, and waits
  for the window to go before its next form: `clara.windows:launch` comes
  back when the window is open, and Jaid is reading its directory then.
- What several devices share, the pointer for one, is read and written
  with its lock held from the reading to the writing: every device has a
  thread of its own, and a thread can lose its turn at any call. The
  pointer's place was read, worked on and written back in three steps
  once, and a move of the mouse was undone by a button of the tablet in
  the same instant, one boot of CI in ten.
- What the pointer carries (lisp/windows.lisp, `carry`; the same issue).
  `*held*` has a fifth place for it, a text, which the program of the
  window says while the left button is down that went down there, and
  which goes with the press. When the button comes up, `pointer-moved`
  tells the window that it is on the inside of (`:drop`, `(:drop x y
  text)`), then the window that the text came from, through its DRAG with
  the buttons as they are, none, and then the button as ever (`let-go`,
  and `call` after it): a test holds the three to that order. `carry`
  gives NIL to a window that still has a `(:pointer ...)` to take
  (`behind-p`), so a program that is behind the pointer cannot give this
  press what an earlier one took hold of. A window that never calls
  `carry` is told nothing new.
- Settings (lisp/settings.lisp, the package CLARA.SETTINGS, Julio's issue
  #58; DESIGN.md has what was decided). The application holds nothing: a
  line of `*lines*` is a variable of the system's with its words, a
  function that reads it, the values that the window can give it, in
  their order, and a function that sets it. A new line goes into
  `*lines*`, its variable into `clara.system::*settings*`
  (lisp/system.lisp), which is what takes it across an upgrade, and both
  into the tables of the tests (`*setting-names*`, `*setting-rows*`,
  `*setting-notes*`): a test holds the two lists against each other, and
  a check at the top of lisp/host/tests.lisp writes the six variables out
  with the values that the system comes with. The tests are then run by
  a system that came with the console's letters for its bar, which is
  what their desks have, so that an account there says nothing of the
  bar until a test has set it. A variable of that list is one whose
  value a text can say, or the account says only that it was set. What a
  line sets has to hold at once, or the line's note says when it will:
  `clara.windows:redraw` is what makes the window manager read `*font*`
  again, and whatever else START comes to read of a variable is read
  again there. A line makes a font before it sets a variable to it
  (`to-be-had`), so that what cannot be had is said in the window and not
  on the serial port. The window is in the console's letters when the
  screen has no room for it in the windows' own (`letters-for`): whatever
  is set in it, it has to be legible afterwards, so a new line whose
  values make a window larger is tried at its largest. The layout is
  `+name+`, `+back+` and `+value+`, with the `>` three cells before the
  end of a row, and `setting-row` of the tests is the same rule written a
  second time. The window looks at
  its variables every `*look*` milliseconds, a thousand, which the tests
  make five: no host test waits for a second to be over. The desk of
  those tests is narrower than the window, which lies over its left
  edge, and they look at the picked row, at the rows that a key changed
  and at the status, and at every row only where a test asks for that
  (`panel-all-wrong`): as they were first written they looked at every
  cell, on a desk of 520 pixels, after every key, and took 2.6 seconds
  of the two that CI had to spare there then (issue #122); they take half a
  second. tools/upgrade.txt is where a kernel runs the file: it launches
  the window, presses its keys and its `>`, and finds what was set in
  the world that the newer system makes.
