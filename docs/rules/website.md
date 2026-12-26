# Rules: The website and the documents

This file has the rules for work on this part of ClaraOS: site/build.py, the manual, the milestones page, the published releases, README and the community files, how the documents are written.

Read it before you change the part. `CLAUDE.md` has the rules that hold in each session, and the
section "The website and the documents" of `DESIGN.md` has the decisions.

These rules were in one list in `CLAUDE.md` until 0.0.350, and most of them have the old voice. A rule
that says "above" or "below" names another rule of that list, which can be in the file of another part
now. When you change a rule, rewrite it in the new voice.

- The website, https://claraos.org, is site/index.html, with the user
  manual and site/milestones.html beside it, filled in by
  site/build.py from ROADMAP.md, kernel/kernel.h (the version)
  and the console font (`make site`, then open build/site/index.html), and
  published by .github/workflows/site.yml on every push to main that touches
  them, the system, or packages/: the same workflow builds the system of
  that commit and publishes it beside the pages, as the release at
  `https://claraos.org/releases/` (above), and the packages at
  `https://claraos.org/packages/`. GitHub lists what the workflow
  uploaded some time after it has taken it, so the deployment waits ten
  seconds and is tried up to three times, and the artifact is named after
  the attempt of its run, which is what lets a run that failed be run
  again (issues #102 and #185). Look at that run after every merge that
  starts it, beside CI's: when it failed, the site and the release are
  still those of the merge before, and `gh run rerun <id> --failed` runs
  it again. The front page counts the milestone
  entries of ROADMAP.md, and site/milestones.html (Julio's issues #91 and
  #92: the list was too long for the front page, and no version after
  the milestones showed anywhere) lists them and, under the day of each,
  the entries under "Infrastructure, done": so keep the form of both. An
  entry of the second list begins `- **Title** (2026-11-22, version
  0.0.49).`, or, when it left the system as it was, `- **Title**
  (2026-11-22, issue #39; the system is as it was, and so is its
  version).`, and the page shows the issue where the version would be.
  `make site` stops at an entry that begins another way, and holds the
  versions: the kernel's has to be in an entry, none in two, no entry
  ahead of the kernel, no number missing between two that are recorded.
  So a bump without its entry stops CI, and nothing is added to that page
  by hand. A row of the lists is a dot, the milestone's code where there
  is one, what the piece is called and its version, and what a row is
  called may go on to a second line, below itself: look at the page as
  narrow as a phone after a change to its style (Chrome's window is never
  narrower than 500 pixels, so a narrow page is looked at in a frame of a
  wider one). A link from one page of the site to another has to name a
  page that is built, or `make site` stops as it does for an id.
- The user manual is site/manual.html, the second page of the website
  (Julio, 2026-11-17: it "should have everything a user needs to operate
  ClaraOS, from installation to command line operations", and "should be
  updated constantly as features are introduced"). So a change that gives
  a user something to type, or something else to see, changes the manual
  in the same pull request: a new function or macro, a new message, a new
  key, another way to start the machine, a limit that went or came. Two
  things see to part of that. `make site` stops when the kernel defines a
  name that is in none of the manual's lists (the elements of the class
  "names", at its end), or when a list has a name that nothing defines:
  put a new name where its subject is, and say what it is for in the
  chapter that it belongs to, since the list alone only names it. The
  same goes for what the package of a file in lisp/ exports, which has a
  list with `data-package` for each package. `make site` also stops when
  a link of a page into itself names an id that is not there, or an id is
  there twice: a browser goes to the first of two, which is how the two
  links to the list of the system's files came to lead into the
  compiler's chapter. And
  what the manual shows of the prompt, every `<pre class="session">`, is
  typed at a kernel by `make test`, with the ones of the class
  "session again" typed after the machine was started again from the world
  that the first ones saved: an answer that the kernel no longer gives
  fails the boot named manual. Such a transcript is in the order of the
  page, one world from top to bottom, so what an example defines is
  there for every example after it, and a new example takes names that
  no other example has (`*heard*` and `area` were names of later
  examples, 0.0.229); `&lt;`, `&gt;` and `&amp;` are
  written as in any HTML; a form that goes on has two spaces before its
  next line, and goes on there when its line would be longer than 84
  characters, which is what a box shows of a line on the page; a line
  that is `<kbd>Ctrl-C</kbd>` and nothing else is the
  key, after a form that is typed once in the whole manual; what a line
  of the machine's ends with in `<kbd class="answer">` is typed in answer
  to it, where a form reads a line (site/build.py makes the boot test's
  `^A` of it), so a question that the manual shows is asked; and what a
  machine answers differently from another, its devices, its memory, a
  time, belongs in a `<pre>` without the class, which nothing types. To
  try it: `python3 -I site/build.py --sessions build`, then
  `NAME=manual SESSION=build/manual-first.txt tools/boottest.sh aarch64`
  and
  `NAME=manual-again DISK=build/boot-manual.img SESSION=build/manual-again.txt tools/boottest.sh aarch64`.
  The prose is nobody's to check but the writer's: read the chapter that
  a change touches, and look at the page as it is built
  (build/site/manual.html), not only at its source. A table there has
  two columns, what is explained and the explanation, and in a window
  narrower than 40rem a row is two lines, the second cell under the
  first, and code that is longer than a line breaks where it has to
  (issue #97): a third column has no place in that. Nothing of the page
  reaches past a window of 320 pixels but a transcript, which scrolls in
  its box. After a change to a table, to a list of names or to the style
  sheet, ask a browser how wide the page is in such a window
  (`document.documentElement.scrollWidth`, in a frame of a wider page,
  as for the milestones' page above): the widest thing was a name in a
  list, not a table, by the time the tables were mended.
- What GitHub asks of a community (Julio's issue #94) is six files, and
  each says of the project what is so, which makes it a thing to keep
  true: a change that makes a sentence of one untrue changes the sentence
  in the same pull request. CODE_OF_CONDUCT.md is the Contributor
  Covenant 2.0 as GitHub offers it, with the way to report filled in
  (GitHub's "Report content", since no address is published): leave its
  words alone. SECURITY.md says that the newest version alone is looked
  after (Julio: "fix forward"), that a vulnerability is reported with
  GitHub's form, and what counts as one: when the system comes to take
  something new from outside the machine, it goes into that list.
  ACCESSIBILITY.md has two lists, what works and what does not yet, the
  second with an issue for each line: a key, a setting or a way to reach
  a window that comes or goes changes them, and a line goes out with the
  pull request that closes its issue. CONTRIBUTING.md is this file in a
  page, for a person: what a pull request has to pass is said there too.
  The templates, .github/ISSUE_TEMPLATE/bug.md and feature.md and
  .github/pull_request_template.md, are for the website's forms:
  `gh issue create --body-file` and `gh pr create --body-file` pass them
  by, and an issue of a session's is written as before.
