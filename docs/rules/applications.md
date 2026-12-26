# Rules: Applications

This file has the rules for work on this part of ClaraOS: emma, Jaid, Ares, Sara, Violet, Galculator, the Console application, how an application is defined and launched.

Read it before you change the part. `CLAUDE.md` has the rules that hold in each session, and the
section "Applications" of `DESIGN.md` has the decisions.

These rules were in one list in `CLAUDE.md` until 0.0.350, and most of them have the old voice. A rule
that says "above" or "below" names another rule of that list, which can be in the file of another part
now. When you change a rule, rewrite it in the new voice.

- The Console (issue #245, 0.0.320). The ring of the kernel
  (`g_log`, console.c) has each byte that `put_char` sends.
  lisp/console.lisp tells it the text that the Lisp side sends by
  itself (`clara.unsafe:note-console`). A new path to the serial port
  tells the ring too, or the window does not show its text.
- A window that is opened with `:events t` keeps what it is told, and its
  program takes it with `clara.windows:next-event`, in its own thread:
  `(:key code)`, `(:pointer x y buttons)`, `(:close)`, and `(:drag x y
  buttons)` when it asked for the moves. That is how an
  application is written: a loop that waits, changes what it holds, and
  draws. The close box is told once until the program has taken it.
- Applications in files (lisp/emma.lisp, lisp/jaid.lisp, lisp/ares.lisp,
  lisp/settings.lisp, lisp/sara.lisp).
  They are in lisp/, so the build puts them on the boot volume, and they
  are not in
  `world` of lisp.c: the last lines of lisp/terminal.lisp install them
  (`clara.windows:install-application`), and the launcher loads the file
  when the application is launched and has no function. The file's last
  form is its `define-application`, under the same name. What the file's
  package exports goes into a list of the manual like any other file's,
  and lisp/host/tests.lisp loads the file itself, next to the others,
  which is why an application has a function there without the launcher.
  `unload-application` stops the threads and deletes the packages that
  were new after the load; a file that puts its definitions somewhere
  else leaves them behind. One application starts another by its name,
  `(clara.windows:launch "Emma" name)`, and holds none of its symbols:
  the package may not be there when the file is read.
  A new one is named in more places than its file: the line of
  lisp/terminal.lisp that installs it; in lisp/host/tests.lisp the files
  that are loaded at the top and the checks of the launcher's list; the
  lists of applications in tools/session.txt, network.txt, upgrade.txt
  and resumed.txt; in the manual its six lists of applications, the
  listing of the system's files, the sentences that count the
  applications, a section of its own and the names of its package; and
  README.md, which lists the applications in a table.
- The editor is Emma (Julio's issue #41; it was the Editor until 0.0.50):
  that is the application's name, in the launcher's list and for its
  threads, and its file and its package go by it, lisp/emma.lisp and
  CLARA.EMMA, where they were lisp/editor.lisp and CLARA.EDITOR. The
  names inside the file and in the tests say what it is and stayed: the
  struct `editor`, `open-editor`, `editor-wrong`. The title of its
  window is `title`'s to say and nobody else's: `Emma` for a text with no
  file, and `Emma - ` and the name of the file once there is one (Julio,
  the same day: "in the window title, i would like it to say `Emma -
  <name of open file>`"). The host tests and the sessions write such a
  title out; none of them calls `title` for what it expects.
- The file browser is Jaid (Julio's issue #45; it was Files until 0.0.54),
  the same way: lisp/jaid.lisp and CLARA.JAID, where they were
  lisp/files.lisp and CLARA.FILES, with the names inside the file and in
  the tests as they were (the struct `browser`, `open-browser`,
  `browser-wrong`), and a window titled `Jaid - ` and the directory that
  it lists, by a `title` of its own.
- An application of the system's that is renamed gets a line in
  `clara.windows::*former-names*`, the old name and the new one. The
  account of a world that leaves an older system says the order of the
  launcher's list in the names of that system, and `arrange` reads them
  through `present-name`: without the line the application is one that
  the account does not name, and goes back behind the name that it was
  defined after, wherever its user had put it. That is all an old name
  is kept for. Nothing is launched by one, and a session or a test that
  asks for the old name has to be told that there is no such application.
- An application is written so that the tests can drive it without its
  thread: `open-editor` makes the window and the state, `key`, `point` and
  `happened` change the state, `render` draws, and `run` is the loop that
  the launcher's thread sits in. The same in lisp/jaid.lisp. A window of
  cells is drawn a row at a time, by `shown`, the strings that were drawn
  last: whatever changes what a row shows has to make the string another,
  or set the row's place to NIL, and what moves pixels moves `shown` with
  them (`scroll`). In the tests, `wrong-cells` holds every cell of such a
  window against the rows it should show, `editor-wrong` and
  `browser-wrong` say which rows those are, and `ref-key` is a second
  editor, kept as a plain list of lines: a key that the editor learns is
  taught to `ref-key` in the same change, and to the walk of random keys
  below it. Under SBCL the files are the host's, in a directory that the
  tests make under /tmp and delete (`scratch`, `write-scratch`), and the
  one function that lists a directory is replaced by `host-names`
  (`clara.jaid::*names*`): SBCL's DIRECTORY gives pathnames.
- Jaid's two keys for a file (issues #247 and #105; DESIGN.md has what
  was decided). Ctrl-L loads the file that is picked when its name ends
  in `.lisp`, with LOAD in a thread named "loading" (`load-file`), as
  Emma's Ctrl-E has "evaluating". Ctrl-N asks for its new name
  (`rename-picked`, `answer-key`, `rename`), and RENAME-FILE renames it.
  - A question that wants words is `browser-asking` with
    `browser-answer`, beside `browser-asked`, which wants a y. `status`
    shows it first. Whatever leaves `asked` leaves `asking` too: a
    button that goes down on a name, a file that is let go.
  - The tests of Ctrl-L are in the first browser of
    lisp/host/tests.lisp, and take their three files away again. SBCL's
    LOAD writes where in a file an error was to the global
    `*error-output*`, so the test puts another stream there meanwhile
    (`*errors-of-threads*`).
  - The tests of Ctrl-N are in a browser of their own, after
    `clara.jaid::*found*` is `host-found`: `rename` asks it, and SBCL's
    PROBE-FILE gives a pathname.
  - In a session, `^T` types its text and then Enter. A `sendkey ret`
    after it is one Enter more: mine opened the renamed file in Emma.
- Jaid and volumes (lisp/jaid.lisp). The directory `""` is the list of
  the volumes, above every first directory: `above` says where the way up
  leads, which is nowhere on a machine with one volume, so nothing that
  such a machine shows has changed. `volume-of` and `whole-name` say
  which volume a name is on, by what the language says of the volumes,
  and never by reading the name for a number: under SBCL the two volumes
  of the tests are two directories of the host's, named `one/` and
  `two/` under a `*default-pathname-defaults*` of the test's. `*found*`
  is PROBE-FILE, which gives a pathname under SBCL, so the tests put
  `host-found` there, as they put `host-names` into `*names*`. A question
  of the last row is `asked`, its words and what y does, for a file that
  is to be deleted and for one that would be replaced. `pressed` is the
  name that the button went down on and whether letting go of it there
  opens it, and the first move takes it away: what is carried is not
  opened. `put` is where a file comes to a directory, by Ctrl-V and by
  the pointer, and `transfer` the copy, and the delete after it for a
  move. In the tests `browser-events` does to a browser what happened to
  its window, as its thread would, and `browser-pointer` moves the
  made-up screen's pointer to a place of its window. tools/volumes.txt
  starts in the world that the first AArch64 session saved, so `until`,
  `pointer-at`, `shows` and `cursor-at` are there, and defines `says`, a
  row of the window on top with its colours either way round; the sizes
  that it expects of the volumes are those of that boot's disks.
- Sara (lisp/sara.lisp, the package CLARA.SARA, Julio's issue #313;
  DESIGN.md has what was decided, and what else each choice could have
  been). A small language model that learns names in a window: the
  model and the numbers of the chapter that the issue names, in this
  system's own code. What chance gives it comes through `*chance*`, and
  every test of it draws from a chance that is counted
  (`counted-chance` in lisp/host/tests.lisp): no test of it waits on
  luck. What a test holds is a count, an order, a comparison, or a loss
  as the model itself has it, never the digits of a float written out.
  The model is held against `plain-loss` of the tests, the same sums in
  plain numbers and the chapter's way: a change to what the model is
  goes into both, and one that the plain numbers should not have is a
  mistake. A number that can come out as nothing is not divided by and
  not given to LOG: a share can be too small for a float, which is why
  the loss of a guess is worked out as it is (`surprise`). The lesson
  asks its window between two characters (`*between*`), so that a key
  waits a character long and not a name; whatever else a lesson comes
  to do for long asks the same way. lisp/names.txt is makemore's file,
  unchanged, and is replaced by hand like the fonts and the roots: its
  SHA-256 is in DESIGN.md, its license in lisp/LICENSE.names, and the
  tests and the manual count its names. A model keeps only the names
  that it will come to (`given` is how many there were): what a window
  keeps alive, every collection of the machine goes through for as long
  as the window is open. What the manual shows of Sara is typed at an
  emulated kernel on CI, where a name takes up to a second, in the boot
  that types the whole manual. That boot had a minute and a half then,
  and has three minutes since issue #563. It took
  66 to 70 s on CI's slow runners before Sara and 83 s with a lesson
  left learning in its window, of ten names and of two alike: a thread
  that learns shares the processor with the lines that are typed after
  it, and both collect with whatever it keeps alive. So the transcript
  closes the window as soon as it has seen it, Ctrl-Q through
  `clara.windows:key-typed` and `join-thread` on what `launch` gave, in
  one `let`, and nothing leaves a thread learning behind it. What a
  chapter's transcript adds to that boot is measured where it is typed,
  in the manual's own session (the time and `(room)` typed before and
  after the chapter in a copy of build/manual-first.txt, `NO_HVF=1`),
  not at a first prompt, and read in the log of a slow runner
  (`boottest manual: ok after`, where `compiled itself and boot.lisp
  in` says 4,000 ms or more) before a pull request's description is
  called done. And no transcript makes something of an application's in
  a `defvar`: a `defvar` typed at a prompt is written down in
  /home/defined.lisp and evaluated again by the machine that the manual
  starts again, before the application's file is loaded, where
  `clara.sara:` cannot be read and everything after it in the file is
  passed over with it; and one that launches opens its window there.
  The model goes into its variable with `setq`. The second boot's log
  says what it loaded and what it passed over (`home:` in
  build/boot-manual-again.log), and no line of a session asks: read it
  after a change to what the manual types. The window's rows
  are `lesson-rows` of the tests, written a second time, and the keys
  are tried in the middle of a name as well, through the window's own
  events.
- Finding (lisp/emma.lisp, Julio's issue #59; DESIGN.md has what was
  decided). `look-for` is the one place that looks: from the cursor to
  the end of the text and then from its start, a line at a time
  (`found-in`, which is handed both strings in small letters), and what
  it finds is the text from `mark` to the cursor, like what the pointer
  highlights, so nothing new is drawn for it. What it gives back is the
  words of the status row, and `key` and `ask-to-find` are where they are
  put there: a new thing for the row to say of a look is a string there,
  in `ref-find` of the tests, which words it a second time, and in the
  manual's table. A line that the window does not show is brought to its
  middle by `to-the-middle`, which moves the rows outside `render`: so it
  calls `lift-cursor` first, as `render` does, and whatever else comes to
  move the rows does too, or the bar of the cursor is copied with its row
  and stays where no cursor is. The walk of keys found that, eleven times
  in seven hundred steps, where the checks that were written for the key
  had not: a check there draws the window (`render`) before the key that
  it is about, since a cursor that was never drawn leaves nothing behind.
  In the tests `ref-find` is the second opinion: the text as one string,
  which SBCL's SEARCH looks through with `char-equal`. The walk looks for
  a few characters of a line that it picks, in capitals, or for what no
  line has, presses Ctrl-G after every other one, and counts what came of
  it, so a change to the keys of the walk is followed by a look at those
  counts. The words that an editor with no file begins with name five
  keys in 73 characters, of the 79 that a window of 80 columns has room
  for: a sixth key means fewer words for the others. A boot presses the
  two keys in tools/volumes.txt, where Emma has a file of two lines open,
  and holds the row against `lit`, with a string that ends before the
  cursor's cell. It is not tools/session.txt's to show, which had no
  seconds for it on x86_64 then (issue #213). That session pays for the
  file all the same: it launches Emma, unloads it and launches it again, on
  all three machines, so what is added to lisp/emma.lisp is compiled
  six times a run of `make test`. The six functions of finding made a
  load 0.06 seconds longer where x86_64 is emulated, 0.62 for 0.56
  (`(time (load (clara.system:system-file "emma.lisp")))` in the world
  that the first session saved, on the kernel before and the kernel
  after).
- Violet, the IRC client (lisp/violet.lisp, the package CLARA.VIOLET,
  issue #236, 0.0.350). It is the sixth application in a file, and the
  sessions and the manual write the six names.
  - A thread reads the connection (`read-link`) and gives each line to
    the thread of the window through `inbox`, with the lock of the
    client. Only the thread of the window draws.
  - A session that asks about Violet waits for the thread of the window
    first: `said` and `known` in tools/network.txt wait until the thread
    has its client. A slow runner asked before that, and the boot failed.
  - TLS is the default, at the port 6697. Plain IRC is only for the
    servers of `clara.violet:*plain*`, and that list is empty. This is
    Julio's scheme for Quicklisp (2026-12-24). Do not change the
    default.
  - `(clara.net:connect name port :secure t)` gives a stream of lines
    through TLS. A session of TLS has a lock (lisp/tls.lisp): one thread
    reads while a different thread writes.
  - A connection that a program reads as a stream of lines (`lines`,
    lisp/net.lisp) keeps its connection when bytes come that the window
    has no room for. A fetch ends the connection there. Do not make the
    two the same: a fetch finds a file that is too long this way.
  - A package that uses COMMON-LISP must not define a function with a
    name of Common Lisp. SBCL refuses the file in the host tests: the
    function `room` of the first version did this.
  - No test connects to a real IRC network. tools/serve.py is an IRC
    server with TLS and without it, and `{{irc}}` and `{{irc-plain}}`
    in a session are its ports. The made-up network of the host tests
    has one too (`irc-server`, lisp/host/tests.lisp). A trial by hand
    against a real network needs Julio's word.
- Ares, the web browser (lisp/ares.lisp, the package CLARA.ARES, Julio's
  issue #44; DESIGN.md has what was decided). It is an application in a
  file, installed by the last lines of lisp/terminal.lisp like Emma, so
  it is in the launcher's list of applications, which the sessions and
  the manual write out. A page goes through four steps, each
  a function of what the one before made: `bytes-text`, `read-page`,
  `lay-page`, `paint`; a change belongs to one of them, and so does its
  test. Every page is asked for by HTTPS (`secure`): nothing in that file
  hands `clara.net:fetch` an address that begins with `http://`, and what
  is sent of an address has been through `sendable`, so that a page's
  link cannot write a line of its own into a request.
- The reader (`read-page` and what it calls) follows the rules that
  browsers read a page by, the WHATWG's HTML Standard, 13.2, and the lists
  at its top are that standard's lists: which kinds end a paragraph,
  which end by themselves, which a tag cannot close an element across. A
  change there is held against a browser, not against what seems right.
  lisp/host/pages.lisp has the pages and the tree that Chrome makes of
  each; add the page that a change is about, with an empty tree, and run
  `python3 tools/pagecheck.py --write`, by hand, on a computer that has
  Chrome: it is no part of `make test`. The two places where the reader
  is not the standard's are written down in the tests with the trees
  that it makes. That file cannot hold a return or a character of the
  code 0; the tests make such pages themselves.
- The kind of an element is a keyword for a kind that lisp/ares.lisp
  names anywhere, and the name as a string for any other (`tag-of`): what
  a page writes is never interned. So a kind that gets a clause of its
  own becomes a keyword by being written there, and code that looks at a
  kind compares with `same-tag` or `in`, never with `string=`. Under SBCL
  far more keywords exist than on the machine, so a kind that the file
  does not name is a keyword in the host tests and a string at a kernel:
  what `lay` does with an element must not depend on which, which is why
  the clause for a string stands behind the ones that look at what a tag
  said.
- Laying out (`lay` and what it calls). Whatever makes a line goes
  through `add-piece` and `end-line`, and whatever leaves space through
  `more-gap`, which keeps the largest. `measure` runs the same code with
  nothing laid out, to find how wide a cell is at the least and at the
  most: a new kind of element that makes something other than pieces
  looks at `laying-measuring` before it makes it, or a table's cells are
  laid out twice. The tests have `page-wrong`, what is out of order in
  any page that was laid out (a piece outside the page, over another, or
  not as wide as its text), `broken`, a second way of breaking words into
  lines, and a page of everything that is laid out at every width: a new
  kind goes into that page.
- The window. `draw` draws and `render` draws and shows; the tests call
  `draw` after each key and hold the surface against what drawing
  everything anew gives (`ares-wrong`) and, where they say so, against
  the page (`ares-unruly`), and `render` only where they look at the
  screen (`screen-wrong`): showing a window on the tests' desk takes
  twenty milliseconds under SBCL, and the host tests' seconds are
  counted (issue #122). A window fetches through `clara.ares::*take*`, where
  the tests put a function that hands out a list of pages (`*ares-web*`);
  one test calls the real one, on the made-up network. Whatever the
  window keeps of what it drew (`view-shown`, the two rows) is set to NIL
  by what changes it, or the window shows the page of before.
- No test asks the Internet, and nothing typed by hand does: Ares names
  ClaraOS to every web server. The boot that fetches (tools/network.txt)
  has the test's name server, and launches Ares at the pages of
  tools/pages, which the Makefile puts beside the release that
  tools/serve.py hands out; the lines that the first of those pages comes
  to at the prompt are the ones that SBCL makes of it, so a change to how
  a page is laid out changes that line of the session. The manual's
  transcript launches Ares with no address, since the machines that the
  manual is typed at reach the Internet: with none, Ares shows the page
  that it has of itself and asks nobody.
