# Rules: Applications

This part of ClaraOS has emma, Jaid, Ares, Sara, Violet, Galculator and the Console application. It also has
how you define and launch an application.

Read this file before you change the part. `CLAUDE.md` has the rules that hold in each session, and the
section "Applications" of `DESIGN.md` has the decisions.

## The Console (issue #245, 0.0.320)

- **Each new path to the serial port must tell the ring `g_log` too.** The ring of the kernel (console.c)
  has each byte that `put_char` sends. lisp/console.lisp tells it the text that the Lisp side sends by itself
  (`clara.unsafe:note-console`). A path that does not tell the ring does not show its text in the window.

## How an application works

- **Events come through `clara.windows:next-event`.** A window opened with `:events t` keeps what it is
  told. Its program takes the events in its own thread: `(:key code)`, `(:pointer x y buttons)`, `(:close)`,
  and `(:drag x y
  buttons)` when it asked for the moves. An application is a loop that waits, changes its state, and draws.
  The close box sends its event once until the program takes it.
- **Write an application so that the tests can drive it without its thread.** In lisp/emma.lisp,
  `open-editor` makes the window and the state. `key`, `point` and `happened` change the state, and `render`
  draws. `run` is the loop of the launcher thread. lisp/jaid.lisp has the same form.
- **A window of cells draws a row only when its string in `shown` changes.** `shown` has the strings that
  were drawn last. Code that changes what a row shows must make the string another, or set the place of the
  row to NIL. Code that moves pixels moves `shown` with them (`scroll`).
- **Test helpers for windows of cells.** `wrong-cells` holds each cell of such a window against the rows it
  must show. `editor-wrong` and `browser-wrong` say which rows those are.
- **`ref-key` is a second editor, a plain list of lines.** When the editor learns a key, teach it to
  `ref-key` in the same change, and to the walk of random keys.
- **Files under SBCL are host files.** They are in a directory that the tests make under /tmp and delete
  (`scratch`, `write-scratch`). `host-names` (`clara.jaid::*names*`) replaces the one function that lists a
  directory, because the DIRECTORY of SBCL gives pathnames.

## Applications in files (lisp/emma.lisp, lisp/jaid.lisp, lisp/ares.lisp, lisp/settings.lisp, lisp/sara.lisp)

- **They are on the boot volume, not in `world` of lisp.c.** The build puts lisp/ on the boot volume. The
  last lines of lisp/terminal.lisp install them (`clara.windows:install-application`). The launcher loads the
  file when you launch an application that has no function.
- **The last form of the file is its `define-application`, under the same name.**
- **Exports and tests work as for other files.** The exports of the package go into a list of the manual.
  lisp/host/tests.lisp loads the file itself, next to the others. That is why an application has a function
  there without the launcher.
- **An application whose package exports nothing needs no names list in the manual.** `make site`'s
  `check_names` compares only exported names. CLARA.EMOJI exports nothing, so site/manual.html needs no
  `<p class="names" data-package="CLARA.EMOJI">`.
- **`unload-application` removes only the new packages.** It stops the threads and deletes the packages
  that are new after the load. A file that puts its definitions in another package leaves them behind.
- **Launch another application by name, never by symbol.** Use `(clara.windows:launch "Emma" name)` and hold
  none of its symbols. The reason: its package can be absent when the file is read.
- **A new application has its name in many places.** These are:
  - the line of lisp/terminal.lisp that installs it.
  - in lisp/host/tests.lisp, the files that load at the top and the checks of the launcher list.
  - the lists of applications in tools/session.txt, network.txt, upgrade.txt and resumed.txt.
  - In the manual: its six lists of applications and the listing of the system files. Also the sentences
    that count the applications, a section of its own and the names of its package.
  - README.md, which lists the applications in a table.
- **A new application installs in lisp/system.lisp, not lisp/terminal.lisp.** terminal.lisp installs the
  six that came before. The system loads system.lisp after terminal.lisp and before parker.lisp, so an
  install there puts the application after Console and before Parker in the launcher list. The Makefile
  copies `lisp/*.lisp` onto the boot volume by a wildcard, so a new application file needs no Makefile
  change.
- **A new application moves every launcher-list fixture at once.** The list is in five host-test fixtures,
  the manual's byte-checked session blocks and the directory listing, and tools/session.txt, resumed.txt,
  network.txt and upgrade.txt. Each must show the new name in boot order, after Console and before Parker.
  This also holds for the lists that already carry a later app, Sun, Hello or Greeting, after Parker.

## Names of applications

- **The editor is Emma (Julio's issue #41).** It was the Editor until 0.0.50. Emma is the name in the
  launcher list and for its threads. Its file is lisp/emma.lisp and its package CLARA.EMMA, in place of
  lisp/editor.lisp and CLARA.EDITOR. The names inside the file and in the tests stay: the struct `editor`,
  `open-editor`, `editor-wrong`.
- **Only `title` makes the title of the Emma window.** It is `Emma` for a text with no file, and `Emma - `
  with the file name when there is a file. Julio, the same day: "in the window title, i would like it to say `Emma -
  <name of open file>`". The host tests and the sessions write such a title out. None of them calls `title`
  to get what it expects.
- **The file browser is Jaid (Julio's issue #45).** It was Files until 0.0.54. Its file is lisp/jaid.lisp
  and its package CLARA.JAID, in place of lisp/files.lisp and CLARA.FILES. The names inside the file and in
  the tests stay (the struct `browser`, `open-browser`, `browser-wrong`). Its own `title` makes the window
  title: `Jaid - ` and the directory that it lists.
- **A renamed system application gets a line in `clara.windows::*former-names*`.** The line has the old
  name and the new one. A world from an older system keeps the order of the launcher list in the names of
  that system, and `arrange` reads them through `present-name`. Without the line, the application goes back
  behind the application before it in the definitions, and loses the place that its user gave it.
- **An old name is kept only for that order.** Nothing launches by an old name. A session or a test that
  asks for the old name must get the answer that there is no such application.

## Jaid: the keys for a file (issues #247 and #105)

`DESIGN.md` has the decisions.

- **Ctrl-L loads the picked file when its name ends in `.lisp`.** It uses LOAD in a thread named "loading"
  (`load-file`), as Ctrl-E of Emma has "evaluating".
- **Ctrl-N asks for the new name.** Then RENAME-FILE renames the file or the directory (`rename-picked`,
  `answer-key`, `rename`).
- **A question with words is `browser-asking` with `browser-answer`.** It is beside `browser-asked`, which
  wants a y. `status` shows it first. Each thing that leaves `asked` also leaves `asking`: a button that goes
  down on a name, or a file that you let go.
- **The Ctrl-L tests are in the first browser of lisp/host/tests.lisp.** They remove their three files at
  the end. The LOAD of SBCL writes the place of an error in a file to the global `*error-output*`. Thus the
  test puts another stream there for that time (`*errors-of-threads*`).
- **The Ctrl-N tests have a browser of their own.** In it, `clara.jaid::*found*` is `host-found`. `rename`
  asks it, and the PROBE-FILE of SBCL gives a pathname.
- **In a session, `^T` types its text and then Enter.** A `sendkey ret` after it is one more Enter. In one
  session, that opened the renamed file in Emma.

## Jaid: volumes (lisp/jaid.lisp)

- **The directory `""` is the list of volumes.** It is above each first directory. `above` says where the way up
  goes. It is there whenever the language says of a volume, also on a machine with one volume (issue #194).
- **Find the volume of a name with `volume-of` and `whole-name`.** They use what the language says of the
  volumes. Never read a number from the name. The reason: under SBCL the two volumes of the tests are two
  host directories, `one/` and
  `two/`, under a `*default-pathname-defaults*` of the test.
- **`*found*` is PROBE-FILE.** Under SBCL it gives a pathname. Thus the tests put `host-found` there, as
  they put `host-names` into `*names*`.
- **`asked` is a question on the last row.** It has its words and what y does. Use it for a file to delete
  and for a file that would be replaced.
- **`pressed` is the name under the button.** It also says whether to open it when you let go there. The
  first move removes it, so a file that you carry does not open.
- **`put` brings a file or a directory to a directory.** It does this for Ctrl-V and for the pointer.
  `transfer` renames on one volume (`rename-to`). To another volume it copies, and for a move it deletes the
  file or takes the directory away after the copy (`take-away`, issues #526 and #188).
- **Jaid tells the other windows through `changed`.** Each place that changes a directory calls it, with the
  directories that changed and the directories that went. The answer `refresh` runs in the browser's own
  thread. A session that reads another window after a change waits with `until` (issue #192).
- **`clara.jaid::*browsers*` is in no order that a session can count on.** The threads push in any order.
  Find a browser by its directory.
- **Jaid takes away an empty directory only through `*remove-directory*`.** The host tests set it to
  `sb-ext:delete-directory` and set it back.
- **Under SBCL, RENAME-FILE merges a relative new name below the directory of the old one.** So `rename-to`
  merges a relative name with `*default-pathname-defaults*` first.
- **Test helpers.** `browser-events` does to a browser what happened to its window, as its thread does.
  `browser-pointer` moves the pointer of the made-up screen to a place of its window.
- **tools/volumes.txt starts in the world that the first AArch64 session saved.** Thus `until`,
  `pointer-at`, `shows` and `cursor-at` are there. It defines `says`, a row of the top window with its
  colours in either order. The volume sizes it expects are those of the disks of that boot.

## Sara (lisp/sara.lisp, CLARA.SARA, Julio's issue #313)

`DESIGN.md` has the decisions, and the other options for each choice. Sara is a small language model that
learns names in a window. It is the model and the numbers of the chapter that the issue names, in our own
code.

- **No test of Sara waits on luck.** Chance comes through `*chance*`. Each test draws from a counted chance
  (`counted-chance` in lisp/host/tests.lisp).
- **A test holds a count, an order, a comparison or a loss as the model has it.** It never holds the digits
  of a float written out.
- **`plain-loss` is the second opinion.** It has the same sums in plain numbers, the way of the chapter. A
  change to the model goes into both. A change that the plain numbers must not have is a mistake.
- **Never divide by a number that can be zero, and never give it to LOG.** A share can be too small for a
  float. That is why `surprise` computes the loss of a guess as it does.
- **The lesson asks its window between two characters (`*between*`).** Then a key waits for one character,
  not one name. Each other long task of a lesson asks the same way.
- **lisp/names.txt is the file of makemore, unchanged.** Replace it by hand, like the fonts and the roots.
  Its SHA-256 is in DESIGN.md and its license in lisp/LICENSE.names. The tests and the manual count its
  names.
- **A model keeps only the names that it will use.** `given` is how many there were. Each collection of the
  machine goes through what a window keeps alive, for as long as the window is open.
- **The Sara transcript closes its window as soon as it has seen it.** CI types the manual at an emulated kernel, where a name
  takes up to a second, in the boot that types the whole manual. That boot had a minute and a half then, and
  has three minutes since issue #563. It took 66 to 70 s on the slow CI runners before Sara. It took 83 s
  with a lesson left in its window, of ten names and of two alike. The reason: a thread that learns shares
  the processor with the lines typed after it, and both collect what it keeps alive.
- **How the transcript closes Sara.** It types Ctrl-Q through `clara.windows:key-typed` and `join-thread` on
  the result of `launch`, in one `let`. Nothing leaves a thread that learns behind it.
- **Measure what a chapter adds where the manual types it.** Do it in the session of the manual, not at a
  first prompt. Type the time and `(room)` before and after the chapter in a copy of build/manual-first.txt,
  with `NO_HVF=1`. Read the result in the log of a slow runner (`boottest manual: ok after`, where
  `compiled itself and boot.lisp
  in` says 4,000 ms or more). Do this before you call the description of a pull request done.
- **No transcript puts something of an application in a `defvar`.** The reason: a `defvar` typed at a
  prompt goes into /home/defined.lisp. The machine that the manual starts again evaluates it before it loads
  the application file. There `clara.sara:` cannot be read, and all after it in the file is passed over too.
  A `defvar` that launches opens its window there. Put the model into its variable with `setq`.
- **Read `home:` in build/boot-manual-again.log after a change to what the manual types.** That log of the
  second boot says what it loaded and what it passed over. No line of a session checks it.
- **Window tests.** `lesson-rows` of the tests writes the window rows a second time. The tests also try the
  keys in the middle of a name, through the events of the window.

## Emma: finding (lisp/emma.lisp, Julio's issue #59)

`DESIGN.md` has the decisions.

- **`look-for` is the one place that looks.** It goes from `look-start` to the end of the text and then from
  its start, a line at a time. Ctrl-B goes the other way. `found-in` calls SEARCH on the line as it is, with
  `char-equal` while the text has no capital (`exact-p`).
- **`look-for` does not set `clara.windows:*sought*`.** The Enter of the question does. A look as you type
  must not change what Ctrl-G looks for (issue #224).
- **One walk of the places serves the amber, the count, Ctrl-G and Ctrl-B (`places-in`).** A place is each
  column where the text begins, also where two places overlap. A change to one changes all, and `ref-starts`
  and `ref-places` of the tests the same way (issues #227 and #223).
- **`editor-found` is what the amber comes from.** Clear it wherever the highlight goes, or the amber stays on
  a text that changed.
- **While the row asks, `message` is the words at the right end of the row.** `key` does not clear it then.
  Clear it where the question ends: `give-up` and the Enter of `answer-key`.
- **A question that moves the cursor while it is asked puts it back through `:given-up`.** Escape, Ctrl-C and
  the x in the title all go through `give-up`.
- **A find is the text from `mark` to the cursor.** It is like a highlight of the pointer, so it draws
  nothing new.
- **A new message of a find goes in three places.** `look-for` returns the words of the status row, and
  `key` and `ask-to-find` put them there. A new message is a string there, in `ref-find` of the tests, which
  words it a second time, and in the table of the manual.
- **Each code that moves the rows outside `render` calls `lift-cursor` first.** `to-the-middle` brings a
  hidden line to the middle and moves the rows outside `render`. Thus it calls `lift-cursor` first, as
  `render` does. If not, the bar of the cursor is copied with its row and stays where no cursor is.
- **A check of a key draws the window first.** The walk of keys found the cursor bar bug eleven times in
  seven hundred steps, where the checks written for the key had not. A check draws the window (`render`)
  before the key that it is about. A cursor that was never drawn leaves nothing behind.
- **`ref-find` is the second opinion.** It holds the text as one string, and the SEARCH of SBCL looks
  through it. It compares with `char=` when the text has a capital (`ref-test`), and else with `char-equal`.
- **The walk of keys and its counts.** The walk looks for a few characters of a line that it picks, or for
  something that no line has. It types them in capitals, in small letters or as the line has them. It
  presses Ctrl-G, Ctrl-B and Ctrl-R and counts the results. After a change to the keys of the walk, look at
  those counts.
- **The counts of the walk move a lot from one seed to the next.** The walk has the seed 13 and 1,400 steps.
  At 1,400 steps each of the seeds 1 to 30 keeps each threshold, and lays out at least seven lines
  (issue #733). Tab has five of its hundred steps, so no seed lays out no line, as the seed 16 did at two
  (issue #721).
- **The walk is `clara.tests::emma-key-walk`, run for one seed.** It resets the globals it reads, runs its
  steps, and gives back each count by name. `tools/host/emma-walk.lisp` runs it for a range of seeds and
  prints every count, to set the thresholds.
- **After a change to the keys of the walk, set each threshold again from 30 seeds.** Run
  `sbcl --script tools/host/emma-walk.lisp 1 30`, and set each threshold to half of the least count or less.
  APART, WRONG, PIXELS and UNSAID stay 0. Then plant one error for each counter that makes its kind of step
  do nothing, and see its check fail. The comment above the checks in lisp/host/tests.lisp says so.
- **The start words name six keys in 76 characters.** An editor with no file begins with
  `With Ctrl: S saves, O opens, F and B find, R replaces, E evaluates, Q closes`. A window of 80 columns has
  room for 79. A new key there needs shorter words.
- **tools/volumes.txt presses Ctrl-F, Ctrl-G, Ctrl-B and Ctrl-R.** There Emma has a file of two lines open.
  The boot holds the row against `lit`, with a string that ends before the cell of the cursor. `grounds`
  reads the top-left pixel of a cell, which no glyph of the console's letters covers. It is not in
  tools/session.txt, which had no seconds for it on x86_64 then (issue #213).
- **Each addition to lisp/emma.lisp compiles six times in each run of `make test`.** tools/session.txt
  launches Emma, unloads it and launches it again, on all three machines. The six functions of finding made
  a load 0.06 seconds longer where x86_64 is emulated: 0.62 for 0.56. The form was
  `(time (load (clara.system:system-file "emma.lisp")))`, in the world that the first session saved, on the
  kernel before and the kernel after.

## Violet, the IRC client (lisp/violet.lisp, CLARA.VIOLET, issue #236, 0.0.350)

- **Violet is the sixth application in a file.** The sessions and the manual write the six names.
- **Only the window thread draws.** A thread reads the connection (`read-link`) and gives each line to the
  window thread through `inbox`, with the lock of the client.
- **A session waits for the window thread before it asks about Violet.** `said` and `known` in
  tools/network.txt wait until the thread has its client. A slow runner asked before that, and the boot
  failed.
- **TLS is the default, at the port 6697. Do not change the default.** Plain IRC is only for the servers of
  `clara.violet:*plain*`, and that list is empty. This is the scheme of Julio for Quicklisp (2026-12-24).
- **`(clara.net:connect name port :secure t)` gives a stream of lines through TLS.** A TLS session has a
  lock (lisp/tls.lisp). One thread reads while a different thread writes.
- **Do not make a stream of lines and a fetch the same.** A connection read as a stream of lines (`lines`,
  lisp/net.lisp) keeps it when bytes come that the window has no room for. A fetch ends the connection
  there. This is how a fetch finds a file that is too long.
- **Never define a function with a Common Lisp name in a package that uses COMMON-LISP.** SBCL refuses the
  file in the host tests. The function `room` of the first version did this.
- **No test connects to a real IRC network.** tools/serve.py is an IRC server with and without TLS.
  `{{irc}}` and `{{irc-plain}}` in a session are its ports. The made-up network of the host tests has one
  too (`irc-server`, lisp/host/tests.lisp). A trial by hand against a real network needs the word of Julio.

## Ares, the web browser (lisp/ares.lisp, CLARA.ARES, Julio's issue #44)

`DESIGN.md` has the decisions.

- **Ares is an application in a file.** The last lines of lisp/terminal.lisp install it, like Emma. Thus it
  is in the launcher list, which the sessions and the manual write out.
- **A page goes through four steps.** They are `bytes-text`, `read-page`, `lay-page` and `paint`. Each step is a function of what the step before made. A change belongs to one step,
  and so does its test.
- **Ask for each page by HTTPS (`secure`).** Nothing in lisp/ares.lisp gives `clara.net:fetch` an address
  that begins with `http://`.
- **Each address sent goes through `sendable`.** Then a link of a page cannot write a line of its own into a
  request.

### The reader (`read-page`)

- **The reader follows the HTML Standard of the WHATWG, 13.2.** The lists at its top are the lists of that
  standard. They say which kinds end a paragraph, which end by themselves, and which a tag cannot close an
  element across. Hold a change against a browser, not against what seems right.
- **Compare with Chrome through lisp/host/pages.lisp.** It has the pages and the tree that Chrome makes of
  each. Add the page that your change is about, with an empty tree. Then run
  `python3 tools/pagecheck.py --write` by hand, on a computer with Chrome. It is not part of `make test`.
- **The tests write down the two differences from the standard.** They have the trees that the reader makes.
- **lisp/host/pages.lisp cannot hold a return or a character of the
  code 0.** The tests make such pages themselves.
- **Never intern what a page writes (`tag-of`).** The kind of an element is a keyword when lisp/ares.lisp
  names that kind anywhere, and a string for each other kind. Thus a kind becomes a keyword when you write
  it in its own clause.
- **Compare kinds with `same-tag` or `in`, never with `string=`.** Under SBCL far more keywords exist than
  on the machine. A kind that the file does not name is a keyword in the host tests and a string at a
  kernel. What `lay` does with an element must not depend on which. That is why the clause for a string
  comes after the clauses that look at what a tag said.

### Layout (`lay`)

- **Lines go through `add-piece` and `end-line`, space through `more-gap`.** `more-gap` keeps the largest
  space.
- **A new element kind that makes something other than pieces looks at `laying-measuring` first.**
  `measure` runs the same code with nothing laid out, to find the least and the most width of a cell. If the
  kind does not look, the cells of a table are laid out two times.
- **Layout test helpers.** `page-wrong` finds what is out of order in a laid-out page: a piece outside the
  page, over another, or not as wide as its text. `broken` is a second way to break words into lines. A page
  of all kinds is laid out at each width, and a new kind goes into that page.

### The window

- **`draw` draws, and `render` draws and shows.** The tests call `draw` after each key. They hold the
  surface against a full new drawing (`ares-wrong`) and, where they say so, against the page (`ares-unruly`).
- **Call `render` only where a test looks at the screen (`screen-wrong`).** A window on the test desk takes
  twenty milliseconds to show under SBCL, and the seconds of the host tests count (issue #122).
- **A window fetches through `clara.ares::*take*`.** The tests put there a function that gives out a list
  of pages (`*ares-web*`). One test calls the real one, on the made-up network.
- **Set what the window keeps of its last drawing to NIL when you change it.** This is `view-shown`, the two
  rows. If not, the window shows the old page.

### The network

- **No test asks the Internet, and nothing that you type by hand does.** The reason: Ares names ClaraOS to
  each web server.
- **tools/network.txt fetches from local pages.** It has the name server of the test, and launches Ares at
  the pages of tools/pages. The Makefile puts them beside the release that tools/serve.py gives out. The
  lines that the first page comes to at the prompt are the ones that SBCL makes of it. Thus a layout change
  changes that line of the session.
- **The manual launches Ares with no address.** The machines that type the manual reach the Internet. With no
  address, Ares shows its own page and asks nobody.
