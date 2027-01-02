# Rules: Windows

This part of ClaraOS has the window manager, the bar and its clock, and the menu. It also has windows of text
(the terminal), the REPL window, the line cursor, the history, highlighting and the clipboard, parentheses,
and Settings.

Read this file before you change the part. `CLAUDE.md` has the rules that hold in each session, and the
section "Windows" of `DESIGN.md` has the decisions.

## The launcher list

- **The list has applications and, under a line, commands.** A command (`clara.windows:define-command`) is a
  function that runs in a thread of its own, and nothing waits for it. LAUNCH, by contrast, waits for the
  window of an application.
- **The test desk has only the commands that a test gives it.** This is `new-desk :commands`, as for its
  applications. `*defined-commands*` are the ones that the files defined.
- **The order of the list is `*applications*` and `*commands*` (Julio's issue #42).**
  `clara.windows:move-up` and `move-down` change it one place at a time. Each makes a new list (`exchanged`)
  and never changes the list in place, because the tests give lists of their own.
- **Nothing depends on the place of an application in the list.** START launches what
  `clara.windows:*opens*` names, in its order (`open-first`, Julio's issue #107). When none of its names is
  an application, it launches the REPL, or the one with the lowest `number` (`first-defined`).
- **`move-up` and `move-down` take an optional kind, `:application` or `:command` (Julio's issue #109).**
  With no kind they move the application of that name, as before. Any other kind is an error.
- **A move writes `/home/settings.lisp` through `keep` (Julio's issues #218 and #108).** `move` calls
  `keep` after the lock is free. `keep` calls `*keeper*`, which lisp/system.lisp sets to `keep-settings`.
- **An open list whose order changes is painted again in place (`rearranged`).** It does not close, as it
  does when the list gets longer or shorter.
- **`*arranged*` says that the order belongs to the user.** It is true after the first line moves.
- **The order goes across a saved world.** `clara.windows::arrangement` gives the order to lisp/system.lisp.
  That file writes it into the account of a world that leaves: `(:applications "REPL" ...)` and
  `(:commands ...)`. `clara.windows::arrange` puts it back in the new world (`in-order`). The account names
  come in their order, and each name that it does not have goes behind the name defined before it.
- **`arrangement` and `arrange` are internal.** They belong to the system, like the account, and are not
  exported. `new-desk` of the tests makes the order belong to nobody again.
- **A session moves a line only where no later line clicks on the list by place.** tools/upgrade.txt moves
  lines, before and after its upgrade.
- **The list has categories (issue #104, 0.0.319).** `*menu*` is T, or the name of the category whose
  applications show. The host test desk has no categories (`new-desk`,
  `:categories`), so the older checks see the flat list.
- **A session launches an application through its category.** It puts the pointer on the line of the
  category, then presses on the application.
- **While `*menu*` is not NIL, `key-typed` gives each key to `menu-key` and to no window (issue #355).** A
  test that leaves the list open makes the keys after it go nowhere. `*picked*` and `*picked-sub*` are the
  picked lines.

## The prompt variables (lisp/repl.lisp, lisp/boot.lisp, Julio's issue #326)

A REPL sets `*`, `**`, `***`, `/`, `//`, `///`, `+`,
`++`, `+++` and `-` for each form.

- **`evaluated` is a macro on purpose.** A function there puts a REPL call into each list of calls that
  the debugger shows. tools/session.txt and the manual count those calls.
- **`answer-lines` binds all ten, so each REPL has its own.** The debugger runs inside a REPL and
  shares the ten of that REPL.
- **`(cl::%self-test)` can run at a prompt, where the ten are set.** A self-test text that reads one of them
  binds it first.

## Text kinds, presses and the wheel

- **`scan` (lisp/syntax.lisp) is the one pass that finds the parentheses and the kinds (issue #106,
  0.0.316).** The host tests hold it against the reader of SBCL (`read-kinds`, `scanned-kinds`). A new kind
  gets its entry in `*tints*`, in `*kinds*` of the tests, and in `editor-tints`. Each check of the Emma window
  uses `editor-tints`.
- **The window manager counts presses with `count-press` (issues #158, #149 and #134, 0.0.317 and
  0.0.318).** It uses the time of `milliseconds`. The host tests give that time themselves (`*now*`,
  `*press-gap*`). Thus two presses of one check are a double click only when the check wants one.
- **A window gets `(:click x y count)` and `(:wheel steps)` when it asked with `:click` and `:wheel`.** An
  application that has something to move takes the wheel.
- **One wheel step is three rows in a terminal and in Emma.** It is six lines in Ares. It is one line of
  the selection in Jaid, Parker and Settings.
- **In a session, `^M mouse_move 0 0 1` is one wheel step away from the hand.**

## The window manager (lisp/windows.lisp, CLARA.WINDOWS)

- **Nothing in lisp/windows.lisp draws on the screen.** Code that changes what the screen must show calls
  `damaged` with the rectangle. `settle` puts the dirty rectangles together again on `*back*` and shows them
  (`compose`). All of this holds `*lock*`.
- **The surface of a window belongs to its thread.** Only that thread draws on it. lisp/windows.lisp only
  copies from it.
- **Window callbacks run after the lock is free.** These are the KEY, POINTER, DRAG and CLOSE functions,
  and what a click launches. They run in the thread of the keyboard or the mouse. `key-typed` and
  `pointer-moved` run there too (`clara.input:send-keys-to`, `send-pointer-to`).
- **`pointer-moved` runs in one thread at a time since 0.0.116.** That thread is the thread of the mouse or
  the tablet that found no other thread busy with it. It hears each change of the pointer in order
  (`tell-pointer`, lisp/input.lisp).
- **A new layer goes into `compose` and into `should-show` of the host tests.**
- **A new part of a frame goes into three places.** These are `paint-window`, `part-at` (which `window-at`
  asks), and `window-rule` of the tests.
- **The tests check each pixel after each step.** They hold each pixel of the screen against
  `window-rule` (`new-desk`, `wrong-pixels`). A walk of random steps does this 160 times.
- **`wrong-pixels` computes the facts of one look once.** These facts are the same for each pixel: the
  windows, the launcher list (`menu-facts`) and the words of the bar (`bar-says`). Also the places and the
  ground of the window titles (`bar-places`), and the pointer picture (`pointer-picture`). It gives them to the rules. Asked for each
  pixel, they took more than a second of each run.
- **A test rule that runs for each pixel never measures a text or asks a font.** Keep the value with the
  font, as `line-high` and `button-wide` do (`*line-high-of*`, `*button-wide-of*`). They ask again only when
  `clara.windows::*letters*` changes. When they asked for each pixel, the groups of issue #177 cost seconds.
- **`*button-of*` keeps the width of the button with the letters that it was measured in.** `redraw`
  changes `*letters*`, and that is sufficient to measure again (`button-width`).
- **Alt with the arrow up and Alt with the arrow down belong to the window manager (issue #365).** An
  application must not use them. Alt with the arrows left and right stay the terminal's and Ares's.
- **START is for a user and RESUME is for the boot.** `lisp_main` looks for the package and calls RESUME.
  RESUME starts the window manager when `*running*` was true in the saved world.
- **A thread that tells a held window again waits on an event at rest (issue #161).** The follow thread
  blocks on `*follow*` and does nothing until `pointer-moved` signals it while the pointer is held past
  an edge. It is gated on `*beat*`, as the clock is, so it exists only at a real kernel and not in the
  host tests. It sleeps `follow-wait` seconds between tellings, 25 to 149 ms, less the further out.
- **One telling is one row or one line (issue #161).** The terminal's `dragged` and Emma's `drag` move
  the cursor one step past the edge at each call, and the window follows. The thread goes faster the
  further out by a shorter sleep, not a larger step. The step stays one.

## The terminal and the REPL (lisp/terminal.lisp)

- **A terminal is a window with cells and a stream.** Its application is the REPL, the REPL in a window
  (`clara.terminal:repl`). The REPL is the first application defined, and START launches it while
  `clara.windows:*opens*` names it, as it does at first.
- **The REPL is the name of the application (Julio's issue #40).** It was the Listener until 0.0.49. REPL is
  the name in the launcher list, on its window and for its thread.
- **The REPL's name now matches the application's (issue #100).** The code that reads, evaluates and prints
  in the REPL and at the serial port is the package `CLARA.REPL` (lisp/repl.lisp), with `CLARA.LISTENER` as
  a nickname. The thread at the serial port has the name "REPL" too, the name every REPL window's thread
  already had. Ctrl-C there is `clara:interrupt-thread`.
- **A terminal keeps what its rows say (issue #46).** `line` is the row in progress, and `kept` a ring of
  the finished rows (`keep-row`, `kept-row`). `back` is how many rows before the last ones the window shows.
  Page Up and Page Down change `back` in the keyboard thread (`scroll`, with the terminal lock).
- **Each code that draws a character checks `back` first.** Each code that changes what a row says changes
  `line` as well as the pixels. The tests hold the pixels against the rows after scrolls back and forth
  (`rows-show-p`).
- **The bar, the list and the titles write through `label`.** It writes halfway up a strip in the letters of
  the window manager. These are the font that `clara.windows:*font*` names, which START makes and `redraw`
  makes again (`*letters*`). When that is NIL or the font is not available, they are the console letters.
- **`*rows-kept*` NIL means the heap is the limit.** The default is NIL. The terminal asks
  `(cl::%heap-room)` once for each 256 rows (`keep-row`, `+room-check+`) and caps the kept rows while a
  megabyte no longer fits, so a loop that prints without end cannot fill the heap (issue #144). Numbers:
  3000 rows written, fewer than 1000 kept, heap never full (`tools/memory.txt`).
- **The window title tells how far back it looks.** `retitle` renames the window to `<title> - N rows
  back`, or `<title> - first row` at the oldest kept row, and back to the title the window opened with in
  the last rows (issue #146). It renames the window only when the words must change, so a line you type
  does not relight the title bar.
- **The strips are as high as the letters need (issue #177).** `bar-height`, `item-height` and
  `band-height` give the heights from `label-height`, and `button-width` gives the width of the button.
  Never write 20, 21 or 112 for them. The tests have `bar-high`, `item-high`, `band-high` and `button-wide`.
  A test rule for a new piece of text takes its place from `label-rule`.
- **`redraw` moves each window by the change of the bar and the band.** It moves a pending wish and the
  kept place of a maximized window by as much. It wishes a maximized window the new screen under the bar.
- **Ctrl with `+` and Ctrl with `-` step an open window's letters.** They take the window to the next
  larger or the next smaller of the sizes that Settings offers, 9 to 24 pixels. `step-font` does the step
  and calls `set-font`, keeping the family, the bold, the italic and the lines. A size that leaves no room
  on the screen is refused in words, and the window keeps its font. Ctrl with `=` does what Ctrl with `+`
  does. A window of the console's letters, which have no sizes, does not step. `clara.terminal:next-size`
  is the one step through the sizes. Emma, Jaid and Parker share it. (Alt with `+` and `-`, which changed
  a window's size since #744, stays as it was.)
- **A program sets a style for what it writes with `clara.terminal:with-style`.** `(with-style (terminal
  :bold t :italic t :underline t :strike t) ...)` sets the style of the cells that the body writes. Each
  cell keeps its style as it keeps its colour, through scrollback and a resize. A styled cell is drawn in
  a variant of the window's one font, which `clara.type:font` caches. In a font of one width a bold or
  italic letter moves on as far as the upright. A nested `with-style` sets its own style, not added to the
  one around it. The console's letters have no variants, so they take no style. A line that a user types
  is plain.

## Minimize, maximize and other sizes (Julio's issue #99)

`DESIGN.md` has the decisions.

- **A minimized window is in `*minimized*`, not in `*windows*`, and its `open` is NIL.** Code that means all
  windows goes through both lists: `unfinished`, `close-window`, `rename-window`, `stop`.
- **`present` checks a window in either list.** `on-screen` is for a function that needs the window on the
  screen.
- **The bar has the title of each window, on the screen or minimized (Julio's issue #419).** `DESIGN.md` has
  the decisions. `bar-windows` reads them from `*made*`, in the order in which they opened. `bar-places`,
  `slot-at`, `paint-desk` and `press` use that list, in the space that `bar-words` leaves.
- **`bar-places` gives `(values wide windows more)` (issue #368).** These are the width of a place, the
  windows with a place of their own, and the windows that the last place stands for. `slot-width` is gone.
  `slot-at` can give `:more`, and `next-of-more` picks the window for a click on it.
- **`+fair+` (72) decides when the name and the clock go.** `bar-words` keeps both while each place can be
  72 pixels wide. `+slot+` (144) is only the widest place, and `+narrow+` (48) the narrowest.
- **Call `bar-damaged` when a title, the list or the top window changes.** The bar lights the title of the
  window with the focus. Thus `raise`, `unlink`, `open-window`, `minimize`,
  `come-back`, `rename-window` and `close-window` call it.
- **Bar test helpers.** `bar-places` of the tests gives each title its place and its ground. `bar-rule` holds
  the bar pixels against them.
- **A session that clicks a title counts places from the first window opened.** See tools/session.txt,
  `bar-is`.
- **The boxes of a band are `window-boxes`.** `boxes` computes them when the window opens and at each new
  width. `paint-window` and `part-at` use only that list. Thus a new box is a line of `boxes`, of `sign` and
  of `press`.
- **The program of a window gives its size.** Nothing in lisp/windows.lisp makes a surface for an open
  window except `new-surface`, which the program calls.
- **A window-sizing key delegates the snap to the program.** `size-step` passes pixels to `wish`, so a
  text window takes the nearest whole columns and rows, as a pointer drag does (issue #744). The key
  belongs to the window manager, like Alt+Up and Alt+Down. A window that `window-resize` refuses does not
  see it.
- **The pointer, the box and `resize-window` make a `wish`.** `wish` keeps where the window must go
  (`window-wish`). It returns a function that tells the program. Call it after the lock is free, as for all
  that a window is told.
- **`wish` takes an optional `fixed`, `(right lower)` (issue #366).** It says whether the right edge and the
  lower edge stay, when the pointer moved the left or the upper edge. `new-surface` keeps such an edge where
  it is, also when the program takes another size than the wished one.
- **`new-surface` moves the window to the place of the wish.** It notes what the window was before a
  maximize (`window-kept`), or forgets it. It does not end `*sizing*`: the release of the button ends it.
- **`*sizing*` has 9 elements: `(window part width height dx dy x y told)` (issue #367).** `x` and `y` are
  the place of the outline, and `outline-damaged` and `paint-outline` use them.
- **`part-at` gives 8 edge parts (`edge-part`).** The boxes of the band win over the edges. A new part goes
  into `part-at`, `picture`, `pointer-picture` and `edge-rule` of the tests.
- **`clara.input::pointer-waiting-p` says that the mouse thread has a newer place waiting.** It is internal,
  and it reads without the lock. `pointer-moved` tells no size to the program while it is true.
- **The outline of a held edge is a layer in `compose`.** Each code that ends `*sizing*` calls
  `outline-damaged` while `*sizing*` still holds.
- **Only `settle` sets the pointer picture `*shape*`.** It sets it from what is under the pointer (`shape`)
  before it composes. A new picture is a pair of bitmaps, a line of `picture`, and a line of
  `pointer-picture` of the tests. `around` there holds each edge against what is around its fill.
- **The test rule has each of these a second time.** These are `box-signs`, `bar-places`, `edge-rule`,
  `pointer-shape` and `outline-rule`.
- **`wrong-pixels` asks for the bar places and the pointer picture once for each look.** It does the same
  for the windows. It asks `box-signs` only for a pixel of a band, because `box-signs` makes a list.
- **A test that clicks on the titles in the bar sets `*bar-name*`.** If not, the places are as wide as the
  version string of SBCL.

### Terminal sizes (`resize` in lisp/terminal.lisp)

- **A terminal takes any size.** The window opens with `resize`. The terminal has the cells that fit, and
  the rest is paper.
- **At a new width, `lay-out` joins the lines from the rows and wraps each again.** It uses `any-row`,
  `joined`, `spare-p` (for the cell that an emoji left to nobody) and `wrapped`.
- **Each row-and-column place that the terminal keeps goes into `remembered-rows`.** It must also go to
  `moved` at the end of `lay-out`. These are the cells of the line in progress and of the lines before it,
  `point`,
  `match`, `pressed` and `marked`. A new such place that you leave out points into other text after the
  first resize.
- **After a resize the surface, the columns and the rows are new.** Thus nothing keeps one of them outside
  the structure, and each code that draws holds the lock.
- **Resize test helpers.** A terminal given random sizes is held against one that had the last size from
  the start (`rows-of`, `size-of`, the pixels of both). `face-says-rows-p` holds each cell and the margins
  of a window against its rows. `lines-of` says what the lines are, which no size changes.

### Application sizes

- **Emma, Jaid, Parker and Ares each have a `resize`.** Their `happened` calls it for `(:resize width
  height)`. It makes a new surface, columns and rows, and makes `shown` anew. It takes the ground of the
  status row down to the lower edge and across (`margins-wrong` in the tests). It starts the list or the
  text no lower than a full window needs.
- **The `resize` of Ares lays the page out again for the new width (`laid-again`).** It uses the read tree
  that a page keeps for this (`page-tree`, set by `lay-page`). A page made in another way must have one too.
  `show-page` does the same for a page that the window goes back to. The tests hold a resized Ares window
  against one opened at that size (`surface-bytes`).
- **An application that can resize opens its window with `:resize
  t`.** It answers each wish with `new-surface`, with the size that it takes.

### The resize session (tools/session.txt)

- **tools/session.txt opens a terminal of its own for resizes (`*wide*`).** It writes a line of 180
  characters. It takes the window with QEMU's mouse by its box, its edge and the minimize box, and by its
  title in the bar. It leaves the REPL window alone, because the later sessions count its lines.
- **Expected values follow the screen of the machine (`wide`, `laid`).** The screen is 800 by 600 pixels on
  AArch64 and 1280 by
  800 on x86_64.
- **Wait for each mouse move and each button (`pointer-at`) before you send the next.** The machines have a
  mouse and a tablet, each with a thread. A move and a press sent in one step came in the other order on
  x86_64. Then the press landed before the move.
- **A button that comes up can share a step with the next move.** This holds when nothing is held that the
  move takes along.
- **A failure of a press step is a real bug now (issue #431, 0.0.116).** Before 0.0.116, a step could end
  in a press that nobody made, when the mouse thread gave way to the tablet thread. The signs were `(BACK
  NEVER T)`, or a `pointer-at` that answered NEVER, on all three machines
  between 2026-12-05 and 2026-12-06. Now the buttons are read where
  they are written, and the window manager hears the changes in order (`move-pointer`, `tell-pointer`,
  lisp/input.lisp). Look into such a failure. Do not run the session again.
- **A failure of a size step is a real bug now (issue #386, 0.0.118).** Before 0.0.118 a thread could read
  the size of a window just before its place. A first session answered `(MAXIMIZED OK (60 300)
  OK)` by it, once on each of the three machines. Now `window-size` and `window-position` take `*lock*`,
  which `new-surface` holds from the size to the place. Look into such a failure too.
- **A function that reads in more than one step what another thread writes under `*lock*` takes the lock.**
  Thus never call it with the lock held, because a lock is not taken two times.
- **Each session step costs the first boots about a third of a second, whatever it does.** The twelve steps
  of the resize work are seven seconds of the first x86_64 boot.
- **The resize host tests look at whole screens, and that is what costs.** Their screens are small and
  their walks short: three seconds of the run on the Mac, in place of eight as first written. With them the
  host tests took 121.9 seconds on a slow CI runner, of the two minutes they had. Julio gave them three
  (issue #122, see the rule on the host test watchdog in testing.md).

## Parentheses (lisp/syntax.lisp, CLARA.SYNTAX, Julio's issue #47)

`DESIGN.md` has the decisions.

- **`scan` goes through a text as kernel/lisp/read.c reads it.** Thus a change to what the reader takes for
  a string, a comment or a name goes into both.
- **The test second opinion is the reader of SBCL behind a table of the tests (`read-parentheses`).** A new
  case goes into its list of texts that were written to be hard.
- **Never change a state.** Each holder keeps a state for a text that did not change. The holders are the `states` of
  Emma, beside `known`, the lines that they are of, and the `start` of a terminal.
- **Terminal row colours are `tints` and `tinted`.** Keep them in step with `line` and `kept` wherever those
  change (`keep-row`, `old-row`, CLEAR, the rings as they grow).
- **`put` with no ink takes the colours of the cells that it writes.**
- **Each code that draws a row from its text draws its colours (`repaint`, `draw-cell`).**
- **The hint is drawn and removed with the cursor.** `show-cursor` and `hide-cursor` do this around each
  drawing.
- **`echo` echoes a line read in a terminal.** `clara.console:read-edited-line` calls it. It remembers where
  it drew a character as a row by its number (`count`), not by its place in the window.
- **Colour an appended character by going on, not by re-scanning.** `echo` keeps `clara.syntax:scan`'s
  end-state (`terminal-scanned`, `terminal-scanned-at`) and scans only a character added at the end of the
  line from there. It scans from the start for any other change. Reason: a full re-scan at every character
  is quadratic. Numbers: 72.6 ms fell to 3.3 ms for 4000 characters (issue #164).
- **The REPL binds `clara.repl:*begun*` around the line that it reads.** A line read with the
  variable NIL belongs to a program. It begins a text of its own and is not remembered.
- **In Emma, `paint` finds the cells of the visible rows that are not ink on paper.** `shown` holds the text
  of a row with them. Thus a row whose colours alone changed is drawn again.
- **Colour test helpers.** The tests write the colours out (`*levels*`, `+stray+`, `+hint+`).
  `row-tinted-p` and the fourth argument of `wrong-cells` name the cells that have them.
- **A text that a test types into an editor must be Lisp as far as it goes.** `editor-tints` asks the
  reader of SBCL about the whole text of the editor. Other text makes the run fail.
- **A session holds a row against letters that it draws beside it.** This is `shows`, with the cells in
  other colours after the text. It sees the hint when it types with `^M sendkey` and no Enter.
- **The hint of Emma has three cases, in this order.** A closing parenthesis behind the cursor, an opening
  one at the cursor, an opening one behind it (issue #152). `paint` and `editor-tints` of the tests have the
  same order. A change to one goes into the other.
- **In Emma, `paint` sets `pair`, and `status` reads it.** So `status` is right only after `render`. A test
  that reads the status row renders first (issue #151).
- **`closing-below` goes through at most `+pair-lines+` lines below the window at each drawing.** Measure its
  time at a kernel before you raise the limit. 2,000 lines took 13 ms at an aarch64 kernel with HVF, and
  247 ms with `NO_HVF=1`.

## Indentation and guides (Julio's issue #324)

`DESIGN.md` has the decisions.

- **lisp/syntax.lisp gives the indentation of a line inside a form (`indentation`).** It uses the names in
  `*indents*`, and says where the guides of a line are (`guides`).
- **It reads nothing.** It goes through the text as `scan` does (`things`, `thing-end`). Thus a change to
  what `scan` takes for a string, a comment or a name goes there too.
- **A new form with a body is a line in `*indents*` and a case in the test table (`begins-at`).**
- **In a terminal the blanks belong to the line.** `begin` computes them with the guides (`first-blanks`,
  `under`). `clara.console:read-edited-line` begins the line with them (BEGIN). They are counted as the form
  stands in the window, after the prompt of each line.
- **A guide is a blank with a colour.** Thus each code that keeps and draws the colours keeps and draws the
  guides. Nothing else may give a blank a colour.
- **`paste` puts `+pasted+` before a line that follows another.** That line loses the blanks it got.
- **In Emma, `enter` and `tab` are the keys.** `paint` adds the guides of each row (`guide-cells`), and
  `render` draws them after the cells of the row.
- **Tab and Enter of Emma lay out a line with the same call of `clara.syntax:indentation`.** A change to one
  goes into the other, into `ref-lay-out` and into the Enter of `ref-plain-key` (issue #530).
- **The serial port gives no blanks; the first prompt screen gives them to a keyboard line (issue #531).**
  A line that goes on inside a form gets the blanks of its indentation when the keyboard began the form
  (`*form-from-keyboard*`, set in `next-code`), by the indentation in columns, since every line there sits
  behind a two-column prompt. `read-text-line` passes them as BEGIN. lisp/terminal.lisp hands the console a
  function (`provide-indent`) that reads `clara.repl:*begun*` and asks `clara.syntax:indentation`,
  because both load after the console. A line that the serial port sends keeps its own blanks, so none are
  added. A line that wraps is not adjusted for.
- **Guide test helpers.** `+guide+` is the colour, and a blank with the tint `+guide+` is a guide to
  `row-tinted-p`. The fifth argument of `wrong-cells` names the guides. `editor-guides` asks the reader of
  SBCL where they are. `ref-plain-key` does Enter the slow way.
- **Do not check a terminal row with the cursor in a blank with `typed-p`.** That cell has the cursor bar.
- **A session names a guide as a tint without a level, `(column nil)`.**

## Highlight, cut, copy and paste (Julio's issue #48)

`DESIGN.md` has the decisions.

- **The clipboard is `clara.windows:clipboard`.** It is one string for all windows, and a program sets it
  with SETF.
- **The window manager gives only the pointer moves.** A window opened with `:drag` hears where the pointer
  is while the left button is down. The button must go down inside the window (`*held*`). `+slack+` is for
  a hand that is not still. This happens in the mouse thread.
- **A window with `:events t :drag t` keeps `(:drag x y buttons)`.** It keeps one for all the moves that
  nobody took (`post-last`). A window that did not ask hears nothing new.
- **A program does its own highlight.**
- **In a terminal a place is `(row . column)`.** The row is by its number, like the cells of a line in
  progress (`row-number`). `marked` is two places in text order.
- **Each code that draws a terminal cell asks `ground` for its ground.** A new way of drawing goes through
  `draw-cell` or `draw-row`, or does what `relight` does for `put`. If not, it draws over the highlight on
  paper.
- **`joined` is the third ring.** Keep it in step with `kept` and `tinted` wherever those change
  (`keep-row`, `old-row`, CLEAR, the rings as they grow). It says that the line of a row goes on in the next
  row. Copy follows it.
- **Tell `new-row` when a row starts for a character that had no space.**
- **`pointed` and `dragged` run in the mouse thread and draw with the terminal lock.** `scroll` does the
  same in the keyboard thread.
- **Ctrl-V sends its text to `keys` whole, past `+keys-limit+`.** It leaves out the characters that are not
  text.
- **A line is held to 4096 and says so once.** `read-edited-line` tells the reader once, when the line is
  read, that it dropped what passed `+line-limit+` (4096 characters), instead of dropping it without a
  word (issue #164).
- **In Emma the highlight is the text from `mark` to the cursor (`marked`).** `paint` adds its cells
  (`lit-cells`).
- **Set `mark` to NIL at each change of the text and each cursor move by a key.** If not, the mark is a
  place that the text does not have now: `take-marked`, `read-in`, the keys of `moving-p`.
- **`pressed` is where the button went down, and each key removes it.** The reason is the same as for
  `mark`.
- **Highlight test helpers.** `+highlight+` is the ground, and `lit-p` a terminal row with highlighted
  cells. `editor-tints` finds the highlight when it counts characters through the whole text.
- **`ref-point`, `ref-drag` and `ref-key` are the pointer and the keys of the second editor.** Teach each
  key about the highlight to `ref-key` and to the walk.
- **The walk of Emma's keys picks a Ctrl arrow by the step number, not by a new random number.** Keep it so:
  a new random draw changes each step after it (issue #705).
- **A session presses and moves QEMU's mouse one step at a time.** It holds a row against `lit`
  (tools/session.txt), which draws the same letters with some on the highlight ground.
- **A session waits for each row that it looks at.** It uses `until`, with all the rows of one look in its
  test. It waits also when the row must stay as it was. The reason: the thread of the window can be in the middle
  of a row, text first and colours after. A slower machine shows it. The first CI run for #48 failed on
  a row read once, just after a button came up.

## History (Julio's issue #49)

`DESIGN.md` has the decisions.

- **The history is `clara.terminal::*history*`.** It has the lines that a REPL read in a terminal, the
  newest first, one list for all windows. A program reads and sets it with `clara.terminal:history`, a copy
  both ways.
- **Never change the history list in place.** `remember` and `set-history` make a new list with
  `*history-lock*` held. The reason: a window that goes through the lines keeps the list that it found.
- **In `read-text-line`, `asked` is that list, taken at the first arrow.** `at` is the place in it. `left`
  holds the lines that the arrows left, as they were left.
- **Only `read-text-line` remembers a line.** It remembers only the line of a REPL: a line read while
  `clara.repl:*begun*` was a string.
- **`clara.console:read-edited-line` knows nothing of the history.** It asks RECALL about a key that types
  no character. A line that RECALL gives takes the place of the current line through `becomes`. Each change
  to a line goes through `becomes` (see "The line cursor").
- **A history test sets the lines first, and the section ends with none.** The reason: a REPL line that
  an earlier test typed is among the lines.
- **To see that an arrow did nothing, type a character after it.** A row that shows what it showed says
  nothing about whether the key was read.
- **The walk of keys holds the arrows against a row of slots.** Teach the slots each new thing that the
  arrows learn.
- **A session presses the arrows with `^M sendkey up`.** It waits for a row that differs from what the row
  showed before.
- **The history of a session world is the lines it typed into a REPL window.** It types them by `^T` or by
  `sendkey` and `ret`. tools/session.txt asks for them once, and tools/resumed.txt again in the world that came back. Thus
  a line typed into such a window before either changes both lists.

## The line cursor (Julio's issue #77)

`DESIGN.md` has the decisions.

- **Each change to the line or to `point` goes through `becomes`.** `clara.console:read-edited-line` keeps
  the line and how many of its characters are before the cursor (`point`). `becomes` tells ECHO the line
  and the place, and nothing of what changed.
- **Without ECHO, the cursor is at the end of the line.** The stream gets a rubout and a character at a
  time, as far as the two lines differ.
- **Without ECHO, Delete does what Backspace does.** The reason: the Backspace key of a terminal on the
  serial port sends that code.
- **With ECHO, Delete removes the character at the cursor.** At the end of the line it removes the character
  before the cursor.
- **`becomes` gets how many first characters of the line did not change.** A key at the end of a line calls
  nothing there that it did not call before lines had a cursor. `alike` is for a line that RECALL gives
  when nobody echoes.
- **Keep keys at the end of a line cheap for the GC stress boot.** It types tools/stress.txt on that
  console, a thousand characters. In it each Lisp call and each turn of a loop is a collection. A look
  through the line at each key, in the first commit of 0.0.79, took that boot from 410 seconds to 723 on CI.
  It took the same boot of the self-checking kernel past the hour of its job.
- **After a change to the path of a key at the first prompt, time aarch64-stress-code.** Compare it with
  main on the Mac before CI does. That session was in aarch64-stress before 0.0.243.
- **RECALL gets the key, the line and the place, and returns a line and a place, two values.** Its result
  goes through `typeable` unless it is the line itself.
- **`read-text-line` in lisp/terminal.lisp says what an arrow means.** The arrow codes are in
  lisp/input.lisp, which loads after lisp/console.lisp.
- **Left, right, Home, End, Ctrl-A, Ctrl-E, Ctrl-K, Ctrl-W, Alt-Left and Alt-Right work in each line that a
  window reads.** Ctrl-Left and Ctrl-Right move by a word there, as Alt-Left and Alt-Right do (issue #705).
  Up and down, and Ctrl with them, work only in a REPL line.
- **The terminal side.** `echoed` is the line as the rows show it, and `cells` is where each of its
  characters was drawn, the last one first. `point` is the cell of the character after the cursor, or NIL at
  the end of the line.
- **`echo` takes back what follows the common start of the two lines, then draws the new rest.**
  `take-back` works from the end of the line. When rows came back into the window, it draws the window once
  after (`later`). `gain` draws what the new line has there. It draws each parenthesis in the colour from
  one `scan` of the whole line.
- **A new way to change a line gives another line to `becomes`.** Only `gain` draws a character of a line,
  and only `take-back` takes one back. If not, `cells` no longer say where the line is.
- **`show-cursor` draws the bar at `point` when the window shows its row.** The hint is for the character
  before the cursor. CLEAR and `begin` forget `point` with
  `cells`.
- **The arrows pass a character that takes no cell (`shows-p`, `leftwards`, `rightwards`).**
- **Cursor test helpers.** `echoed` tells the terminal a line and a place as the line editor does, after
  `begins`, with no thread and no wait. `line-shows-p` holds the rows against strings with the bar under the
  cell of the cursor (`cell-barred-p`). `row-shows-p` cannot do that, and its expectation for the row ends
  before the cursor.
- **`work` counts what one call takes back, draws and draws again.** That is how the tests know that a
  character at the end of a line is still one cell drawn.
- **Two walks.** The walk of lines and places holds each step against a string and a number. The walk of
  keys has the arrows left and right, Home, End and Delete among its keys. Teach each new key of the line
  editor to both walks.
- **tools/resumed.txt presses the arrows in the REPL window of the world that came back.** Its prompt is in
  its fourth row by then. It types into the middle of a line that the up arrow brought back. That line is one
  more line for tools/upgrade.txt to count. The website picture
  shows it, so its `alt` in site/index.html says so.
- **The first prompt echoes for itself on the screen (issue #318).** `clara.console:console-echo` drives
  both. `serial-edit` rubs the line out from where it changed and types the new end, exactly as before, so
  the serial port stays byte for byte. `screen-edit` redraws the screen from the first changed cell and
  `place-cursor` steps back from the pen to the cursor's cell. The guard is that each `make test` session
  gives the same serial answers.
- **An emoji is two cells in `screen-edit` and `place-cursor` (issue #253, `line-cells`).** They count cells,
  not characters, so an edit or a cut takes an emoji back by both of its cells, and the cursor counts them.
  Backspace, Delete, Ctrl-K and Ctrl-W over an emoji at the end of a line would take the plain path, which
  rubs out one cell for each character; they go to the screen path (`force` in `becomes`, `wide-emoji-p` and
  `tail-wide-emoji-p`), where the serial port gets the same one rubout, so its bytes do not change. Only the
  removal paths ask about an emoji; a character typed at the end of a line asks nothing, so the GC stress
  boot is as it was.
- **An emoji that wraps from the last column leaves a blank cell above it (issue #147).** After a key takes
  such an emoji back, the cursor stays on the wrapped row: the console keeps no rows, so it cannot step back
  across that blank cell. Both of its cells still go. At the first prompt a line rarely reaches the last
  column.
- **A key that moves the cursor to the end of a line draws the bar there, on the screen alone (issue #318).**
  Such a move changes no text, so it takes the plain path of `becomes`, which writes nothing to the stream
  and so would not draw the bar: the arrow right, End, Ctrl-E, a word move that ends at the end. `becomes`
  draws it with `hide-cursor` and `show-cursor` when it wrote nothing; that touches no serial byte. A
  character typed at the end wrote its own bar through `write-text`, so `wrote` is true and nothing new runs
  for it, and the GC stress boot is as it was. Backspace, Delete and the cuts write a rubout, so their bar
  follows already.
- **lisp/input.lisp and lisp/windows.lisp hand the console what they have.** They load after it, so they
  call `clara.console::provide-keys` and `clara.console::provide-clipboard`, as lisp/draw.lisp calls
  `clara.console::provide-emoji` (issue #253). The three names are not exported: they are hooks of the
  system, and `make site` asks for a word in the manual about each exported name. Without a hook the
  console does what it did: the cursor at the end, Ctrl-V nothing. So a world saved by a system without
  the hooks goes on unchanged.
- **The first prompt colours its line from a scan of the keyboard's line only (issue #150).** Colouring
  every key's line would add a Lisp call at each key, and the GC stress boot types tools/stress.txt through
  this console with a collection at every call there. An earlier commit that scanned at each key took
  aarch64-stress-code from 462 s to 730 s on this Mac under NO_HVF (58 % more), far over the 2 % limit. The
  scan now runs only when `*screen*`, `*form-from-keyboard*` and the `provide-syntax` hook are all there, so
  a serial character still takes the plain path and the stress boot stays within the limit.
- **`console-echo` does not go through the line (issue #318).** `read-edited-line` tells it how many first
  characters did not change (`*echo-same*`), so a character typed at the end is one cell drawn, not a look
  through the line. `alike` there would be the same trap as the scan of #150: a call at each key, and a
  collection at each call in the GC stress boot.
- **Ctrl-V at the first prompt types the clipboard (issue #163).** `key-typed` turns code 22 into the
  clipboard's characters among the keys (`paste`), for a world that had the window manager. A tab is one, the
  ends of lines end lines, and no other control character is kept.
- **The first prompt keeps the rows that leave the top, in page frames, not the Lisp heap (issue #147).**
  `*grid*` holds the code of every cell on the screen, `*rows*` by `*columns*`, and a row that scrolls off
  goes into `*kept*`, a ring of `*kept-rows*` (256) rows. `use-screen` gets both from
  `clara.unsafe:allocate-memory`, so they do not grow the saved world. `show` writes a cell with one store,
  and `scroll` keeps the row that leaves with one `copy-memory`, so no Lisp call is added on the path that
  the serial port and the printer take, and the GC stress boot does not feel it. `key-typed` turns Page Up
  and Page Down into `scroll-view`, which moves `*view*` and `repaint`s from the ring and the grid, in the
  thread of the keyboard under `*lock*`. A key that types brings the live screen back (`to-live`). A cell
  that Lisp never wrote is `+unknown+` and shows as a blank once it leaves, so the boot report is not kept.
- **The first prompt keeps history now, with the lines of the REPL windows (issue #167).** `line-recall`
  has an up and a down branch over `*history-get*`'s lines, kept in `*asked*`, `*asked-at*` and
  `*asked-left*` while a line is read. `read-text-line` remembers a keyboard line through `*history-put*`.
  Only a line the keyboard types is kept. A serial line and a line some program reads are not, since the
  gate is `*form-from-keyboard*` and `clara.repl:*begun*` being a string. The serial port is unchanged.
- **The console line editor at the first prompt gives Shift no meaning (issue #157).** `line-recall`
  matches the plain arrow codes, so a `+shift+` code is dropped, as Page Up and the function keys are.
  Shift with an arrow there does nothing. The window manager and Emma are where Shift highlights.
- **Reset `*grid*`, `*kept*` and their counters in `start` and the test `new-machine` (issue #147).** The
  page frames were another machine's. `start` sets them NIL so `use-screen` gets fresh ones, and the ring
  empties for a machine that is new.
- **A session shows the first-prompt editor by what the boot wired.** tools/session.txt checks that
  `clara.console::*key-left*` is `clara.input:+left+` and that `*clipboard*` is set, then drives
  `line-recall` and `paste`. Only the kernel runs the registration at boot, so the host tests cannot show it.
- **The console holds the one copy of the pure line helpers, and the terminal calls them (issue #756).**
  `alike`, `word-character-p`, `word-start` and `word-end` are identical in both, and the console loads
  first, so lisp/terminal.lisp calls `clara.console::` for them. `leftwards`, `rightwards` and `cut-out`
  differ (a cell that nothing shows, the window's clipboard), so each file keeps its own. The world holds one
  of each shared helper, which gives the first-prompt heap a little back.

## Text in cells and the letters of a window (Julio's issue #51)

`DESIGN.md` has the decisions.

- **`clara.draw:draw-cells`, `cell-width` and `cell-height` draw text one character to a cell.** Without a
  font they use the console letters. With a font they go through lisp/type.lisp (`draw-cells` and
  `cell-width` there, which `provide-fonts` gives over with the other three functions).
- **A font cell is as wide as the widest advance from the space to the tilde.** It is kept beside the font
  (`kept-wide`), and goes when the fonts release their glyphs.
- **A character is cut at its cell.** `draw-cells` draws a glyph whose picture is inside its cell as it is,
  and each other glyph under `with-clip`. The two ways must give the same pixels. The reason: a window draws
  at one time a row and at another time one cell of it.
- **The terminal, Emma, Jaid and Parker keep `font`, `wide` and `high` in their structure.** They set them
  when the window opens, or `set-font` sets them again later (issue #176). The terminal and Emma draw each
  string with `clara.draw:draw-cells` and that font. Jaid and Parker draw that way only for a font of one
  width. For a font of many widths they draw with `clara.draw:draw-text` instead (issue #179).
- **None of the four names `clara.font:+width+` now.** New drawing code there asks the structure for the
  cell size.
- **`set-font` changes an open window's font, keeping its columns and rows.** `clara.terminal:set-font`,
  `clara.emma:set-font`, `clara.jaid:set-font` and `clara.parker:set-font` grow or shrink the cells to the
  font and wish the window the size it needs, through `clara.windows:new-surface`. A font whose window has
  no room on the screen is refused in words, and the window keeps its font (issue #176).
- **Ctrl with `+`, `=` or `-` steps an open window's letters.** `key-typed` in each of the four calls
  `step-font`, which goes by `clara.terminal::next-size`. `next-size` is the one step through the Settings
  sizes, 9 to 24, that the four windows share. A window of the console's letters has no such sizes and does
  not step (issue #176).
- **`hide-cursor` in a terminal draws the cell again from the row text.** The reason: the bar lies over the
  foot of a letter that has one.
- **The counts of columns and rows are in the structure too.** They change after a resize (see "Terminal
  sizes").
- **The font is `clara.windows:*text-font*`.** `clara.windows:text-font` reads it when a window opens, in
  the thread that opens it. `:font` sets it for one window, and NIL there means the console letters.
  `font-said` makes a font of that variable and of `*font*`.
- **As the system comes, `*text-font*` is NIL.** Thus each session and the website picture are in the
  console letters.

### The font of the tests

- **`*cell-font*` is the font of the test windows.** Each check of cells against what they must show uses
  it (`cell-size`, `cell-pixel`, `cell-shows-p`, `bar-at-p`, `wrong-cells`,
  `pointer-in`). Bind it with LET around the checks.
- **Set `*terminal*`, `*out*` and `*face*` with SETQ there.** Also `clara.windows:*text-font*` where an
  application thread must read it. The reason: a thread that SBCL starts sees nothing of a LET.
- **`new-desk :fonts` puts files of fonts/ among the system files.**
- **The test font is Mono at 15 pixels, bold.** Some of its glyphs reach out of their cells
  (`reaches-out-p`). Cells in a font whose glyphs all fit say nothing about the cut.
- **An expectation that names the row with the cursor in it ends before the cell of the cursor.** This holds
  in all places, as for the colours and the highlight.
- **tools/resumed.txt opens a terminal in two fonts and counts the pixels of its window.** The same forms
  give the same numbers under SBCL. That was in the first session until 0.0.67. It cost the first x86_64
  boot most of a second that it did not have then (issue #213).
- **tools/session.txt launches the REPL, Emma and Jaid in a font.** It unloads Emma again, because the
  session of the world that came back wants no package of Emma there.
- **The Serif files give their descent as a distance, 236, where a negative number is meant.** `fit` takes
  either. `*font-facts*` has what FreeType reads, the number as it stands.

## The clock (lisp/windows.lisp, Julio's issue #57)

`DESIGN.md` has the decisions.

- **The right end of the bar shows `*name*` and then `*time*`.** `*time*` is the words that the function of
  `clara.windows:*clock*` made of a time. `paint-desk` draws the two from the right. `bar-says` of the tests
  is the same rule a second time. Thus a change to the place of either is a change to both.
- **Only `tell-time` changes the words, with the lock.** It marks the bar dirty from the button on.
- **Only the clock thread calls the clock function, outside the lock.** See `keep-time` and `*timekeeper*`.
  START never calls it, because a saved world with a clock that does not come back must start.
- **The thread asks the function each second.** `clara.windows::*beat*`, the seconds that it sleeps until
  the next call, is 1. This costs a hundred thousandth of the second. It lets a time zone that you set show
  at once.
- **Each boot that runs the window manager pays for the clock.** The GC stress boot runs none. If it ever
  does, give the clock a longer beat there first.
- **With NIL for the beat, START makes no thread.** lisp/host/tests.lisp runs that way.
- **The host tests tell the time themselves.** A thread woken by the clock of SBCL draws on the test
  screen in the middle of a check. Thus the tests tell a time of their choice, and say in `*bar-clock*` what
  the bar must say.
- **No host test waits for a second to pass.** The seconds of the host tests count (issue #122).
  The file tools/resumed.txt shows that the thread wakes by itself, on all three machines, in the world that came
  back, whose boots take seconds.
- **Keep waits out of tools/session.txt.** CI types that session at three machines. On a slow CI runner the
  first x86_64 boot took 175 s of the 180 s that a first boot had (issue #626). From 0.0.243 a first boot has
  `TIMEOUT=300` in the lines of the Makefile. Put no wait, and no function compiled for one, into that
  session for a thing that another boot can show.
- **A session never shows the time.** It holds the bar against
  `clara.windows::*time*` (`bar-shows`, defined in tools/resumed.txt, inside a PROGN). It holds the words
  against `(clara.windows:day-and-time
  (get-universal-time))`, inside `until`, because a minute can end between two looks.
- **The clock is one more thread.** A count of threads in a session is one higher than before 0.0.63.

## Threads and devices

- **A thread stopped while it reads the disk stops when the disk answers (issue #174, since 0.0.114).** This
  holds for `clara:destroy-thread` and for Ctrl-C. Before 0.0.114 it left the disk to refuse each later
  read.
- **A session closes an application by its own key.** This is `(clara.windows:key-typed 17)`, and 4 for a REPL. It
  waits for the window to go before its next form. The reason: `clara.windows:launch` returns when the window
  is open, and Jaid then reads its directory.
- **Hold the lock from the read to the write of shared device state, such as the pointer.** Each device has
  a thread of its own, and a thread can lose its turn at any call. When the place of the pointer was read,
  changed and written back in three steps, a tablet button undid a mouse move. That happened in one CI boot
  of ten.

## What the pointer carries (lisp/windows.lisp, `carry`, issue #52)

- **`*held*` has a fifth place for a carried text.** The window program says it while the left button is
  down, when it went down there. The text goes with the press.
- **When the button comes up, three calls come in a fixed order.** `pointer-moved` tells the window under
  the pointer (`:drop`, `(:drop x y
  text)`). Then it tells the window that the text came from, through its DRAG with no buttons. Then it
  sends the button as usual (`let-go`, and `call` after it). A test holds the three to that order.
- **`carry` gives NIL to a window that still has a `(:pointer ...)` to take (`behind-p`).** Thus a program
  behind the pointer cannot give this press what an earlier press took hold of.
- **A window that never calls `carry` hears nothing new.**
- **The carried text is a layer of `paint-pointer`, under the arrow (issue #190).** `carried-box` gives its
  box, and `pointer-damaged` covers it. The tests have `carried-facts` and `carried-rule`, between
  `pointer-rule` and `menu-rule` in `should-show`.

## Settings (lisp/settings.lisp, CLARA.SETTINGS, Julio's issue #58)

`DESIGN.md` has the decisions.

- **Settings holds nothing.** A line is a `setting` that `clara.windows:define-setting` makes (issue #217).
  The lines are in the world (`*setting-lines*`, lisp/windows.lisp), and the lines of the system are
  `define-setting` forms in lisp/system.lisp.
- **A setting that you add has a `define-setting` line or an entry in `clara.system::*settings*`.** Then
  `/home/settings.lisp` and an upgrade keep it (`kept-settings`). Put a new line into the test tables too
  (`*setting-names*`, `*setting-rows*`, `*setting-notes*`).
- **A new line under System moves the lines below it.** Change the down keys in tools/upgrade.txt and the
  row numbers in the host tests (`*setting-headings*`).
- **A new Settings entry goes under its own heading, so the panel indices do not move (issue #617).**
  `lisp/settings.lisp` loads after `lisp/system.lisp`, and `listed` groups lines by the heading's first
  appearance. A line under a new heading lands after the core ones. Putting three new lines under "System"
  once shifted indices 5 to 20 and broke 46 host checks. A new heading, "This machine", fixed it.
- **The tests check the two lists against each other.** A check at the top of lisp/host/tests.lisp writes
  the 11 variables of `*settings*` out with the values that the system comes with.
- **A host test that calls `new-desk` with applications gets a REPL thread.** Bind
  `clara.windows::*holding*` to T when the test does not want one.
- **The tests run on a system with the console letters for its bar.** Their desks have these too. Thus
  an account there says nothing of the bar until a test sets it.
- **A variable of that list has a value that a text can say.** If not, the account says only that it was
  set.
- **A setting must take effect at once, or its note says when it will.** `clara.windows:redraw` makes the
  window manager read `*font*` again. Read again there each other variable that START comes to read.
- **A line makes a font before it sets a variable to it (`to-be-had`).** Thus the window, not the serial
  port, says what is not available.
- **The window uses the console letters when the screen has no space for it in the window letters.** See
  `letters-for`. It must stay legible after each setting. Thus try a new line whose values make the window
  larger at its largest.
- **The layout is `+name+`, `+back+` and `+value+`, with the `>` three cells before the end of a row.**
  `setting-row` of the tests is the same rule a second time.
- **The window looks at its variables each `*look*` milliseconds, a thousand.** The tests make it five,
  because no host test waits for a second to pass.
- **The Settings tests check only part of the window.** Their desk is narrower than the window, which lies
  over its left edge. They look at the picked row, the rows that a key changed, and the status. They look at
  each row only where a test asks (`panel-all-wrong`). A look at each cell after each key, on a desk of 520
  pixels, took 2.6 seconds. CI had two to spare there then (issue #122). Now they take half a second.
- **tools/upgrade.txt runs the file on a kernel.** It launches the window, and presses its keys and its `>`.
  It finds what was set in the world that the newer system makes.
- **The sources of packages have a line each, built in `listed`, not by `define-setting` (issue #746).** A
  source line is `(:source . number)` and the add line is `(:add-source)`, both cons cells like the names of
  the launcher's list. They go under the heading `*sources-heading*` at the end of the window, after the
  launcher's list, so the count follows `clara.parker:*sources*` and the lines of the settings above do not
  move. `text-p`, `text-of`, `ask` and `answer-key` edit them as a line of a text: Enter opens the last row
  with the address and the key as one text, and Enter there calls `set-source`. Delete calls `remove-source`.
  Both call `keep` through `attempt`, so /home/settings.lisp is written. `source-of` holds a text to Parker's
  rules. In the tests `clara.parker:*sources*` is nil, so the window shows only the heading and the add line.
