# Rules: The website and the documents

This part of ClaraOS is site/build.py, the manual, the milestones page, the published releases, README and
the community files. It also covers how you write the documents.

Read this file before you change the part. `CLAUDE.md` has the rules that hold in each session, and the
section "The website and the documents" of `DESIGN.md` has the decisions.

## The website and site.yml

- **The website, https://claraos.org, is site/index.html.** The user manual and site/milestones.html are
  beside it. site/build.py fills them in from ROADMAP.md, kernel/kernel.h (the version)
  and the console font. To see it, run `make site`, then open build/site/index.html.
- **site.yml publishes the site, the release and the packages.** .github/workflows/site.yml runs on each push
  to main that touches the pages, the system or packages/. It builds the system of that commit. Beside the
  pages, it publishes the release at `https://claraos.org/releases/` and the packages at
  `https://claraos.org/packages/`.
- **Why site.yml waits and tries again.** GitHub lists an upload some time after it takes it. So the
  deployment waits ten seconds and tries up to three times. The artifact has the number of the attempt in its
  name, so that you can run a failed run again (issues #102 and #185).
- **Look at the site.yml run after each merge that starts it, beside the CI run.** When it fails, the
  site and the release stay those of the merge before. Run it again with `gh run rerun <id> --failed`.

## The milestones page and ROADMAP.md

- **Keep the form of the two lists of ROADMAP.md.** The front page counts the milestone entries. The page
  site/milestones.html lists them, and under the day of each, the entries under "Infrastructure, done"
  (Julio's issues #91 and #92). The list was too long for the front page, and no version after the
  milestones showed anywhere.
- **The form of an "Infrastructure, done" entry.** An entry begins `- **Title** (2026-11-22, version
  0.0.49).`. When the entry left the system as it was, it begins `- **Title** (2026-11-22, issue #39; the
  system is as it was, and so is its version).`. The page then shows the issue in the place of the version.
- **`make site` checks the entries and the versions.** It stops at an entry that begins another way. The
  version of the kernel must be in an entry. No version is in two entries, no entry is ahead of the kernel,
  and no number is missing between two recorded ones. So a bump without its entry stops CI. Do not add
  anything to the milestones page by hand.
- **Look at the milestones page at phone width.** A row is a dot, the milestone code, the name of the piece
  and its version. Some rows have no milestone code. The name can go on to a second line. After a change to the
  style, look at the page at phone width. Chrome makes no window narrower than 500 pixels, so look at a
  narrow page in a frame of a wider one.
- **A link to another page of the site must name a page that `make site` builds.** Otherwise `make site`
  stops, as it does for a missing id.

## The packages page, site/packages.html

- **site/packages.html lists the packages, built from `packages/` (issue #118).** `site/build.py` fills
  `{{packages}}` with a card for each package, from its file `package`: the name, the version, what it is,
  the oldest ClaraOS it is for, the packages it needs, the applications it brings, and a link to its files in
  the repository. So the page cannot fall behind what Parker installs. `parse_package` reads a file
  `package`, the way `described` in `tools/release.py` does, and `packages_list` makes the cards.
- **The front page and the manual's chapter on packages link to it.** `check_anchors` holds those links, so
  the page is in the `pages` that `make site` builds.
- **`site/build.py --packages <file>` writes the aarch64-packages session (issue #119).** It is a test
  session, not a page. `docs/rules/testing.md` has it. It uses the same `parse_package`.

## The user manual, site/manual.html

- **Change the manual in the same pull request.** The manual is the second page of the website. Julio
  (2026-11-17): it "should have everything a user needs to operate ClaraOS, from installation to command line
  operations", and "should be updated constantly as features are introduced". So change it with each change
  that gives a user something new to type or see. Examples are a new function, macro, message or key, a new
  way to start the machine, or a limit that went or came.
- **`make site` checks the lists of names.** The lists are the elements of the class "names", at the end of
  the manual. `make site` stops when the kernel defines a name that is in no list. It also stops when a list
  has a name that nothing defines. Put a new name in the list of its subject. Then say what it is for in its
  chapter, because the list only names it.
- **The exports of lisp/ have lists too.** The same check holds for what the package of a file in lisp/
  exports. Each package has a list with `data-package`.
- **`make site` checks the ids.** It stops when a link inside a page names a missing id. It also stops
  when an id is there two times. A browser goes to the first of two ids, so a link
  can lead into the wrong chapter.

## The transcripts of the manual

- **`make test` types each `<pre class="session">`.** The boot named manual types each transcript of the
  prompt at a kernel. It types the ones of the class "session again" after it starts the machine again from
  the world that the first ones saved. An answer that the kernel no longer gives fails the boot.
- **The transcripts are one world, from top to bottom.** What an example defines is there for each example
  after it. So give a new example names that no other example has. `*heard*` and `area` were names of later
  examples (0.0.229).
- **How to write a transcript line.** Write `&lt;`, `&gt;` and `&amp;` as in any HTML. A form that goes on
  has two spaces before its next line. Break a line that would be longer than 84 characters, because a box
  shows that much of a line.
- **`make site` refuses a form line longer than 84 characters.** `check_lines` in site/build.py holds every
  form line of a `<pre>` block to the limit, with the HTML tags taken out and each entity as one character.
  A form line is one you type: a line that begins with the prompt `&gt; `, or a line that continues such a
  form with two spaces. The build stops and names each line that is too long (issue #747). Break it the way
  above: a form that goes on has two spaces before its next line.
- **A line that the kernel or a tool prints is not held to 84 characters.** You cannot break it without
  changing what the machine showed, so `check_lines` leaves it alone. A message or a value that is too long
  overflows its box, and the box shows the first 84 characters. The machine says what it says.
- **`<kbd>Ctrl-C</kbd>` alone on a line is the key.** It comes after a form that the whole manual types one
  time.
- **`<kbd class="answer">` is an answer.** A machine line can end with text in `<kbd class="answer">`.
  The boot types that text in answer, where a form reads a line. site/build.py makes the `^A` of
  the boot test from it. So the manual asks each question that it shows.
- **Put machine-specific output in a plain `<pre>`.** Some answers differ between machines: the devices,
  the memory, a time. Put them in a `<pre>` without the class. Nothing types it.
- **How to try the transcripts.** Run these:
  `python3 -I site/build.py --sessions build`, then
  `NAME=manual SESSION=build/manual-first.txt tools/boottest.sh aarch64` and
  `NAME=manual-again DISK=build/boot-manual.img SESSION=build/manual-again.txt tools/boottest.sh aarch64`.

## The prose and the layout of the manual

- **You check the prose.** No check reads the prose. Read the chapter that your change touches. Look at the
  built page (build/site/manual.html), and not only at its source.
- **A table has two columns: what you explain and the explanation.** In a window narrower
  than 40rem, a row is two lines, with the second cell under the first. Code longer than a line breaks where
  it must (issue #97). So a third column has no place.
- **In a window of 320 pixels, only a transcript goes past the edge.** It scrolls in its box.
- **Measure the width after a layout change.** Do this after a change to a table, a list of names or the style
  sheet. Ask a browser for `document.documentElement.scrollWidth`. Do it in a frame of a wider page, as for
  the milestones page. The widest thing can be a name in a list, and not a table.

## The community files

- **Keep the six community files true.** GitHub asks a community for these files (Julio's issue #94). A change
  that makes a sentence of one untrue changes that sentence in the same pull request.
- **CODE_OF_CONDUCT.md: do not change its words.** It is the Contributor Covenant 2.0 as GitHub offers it.
  The way to report is GitHub's "Report content", because the project publishes no address.
- **SECURITY.md: add each new input from outside the machine.** It says that only the newest version gets
  fixes (Julio: "fix forward"). It says that you report a vulnerability with the GitHub form, and what counts
  as one. When the system starts to take something new from outside the machine, add it to that list.
- **ACCESSIBILITY.md: keep its two lists current.** One list has what works, and one has what does not work
  yet, with an issue for each line. A key, a setting or a way to reach a window that comes or goes changes
  them. A line goes out with the pull request that closes its issue.
- **CONTRIBUTING.md is the rules of `CLAUDE.md` in a page for a person.** It also says what a pull request
  must pass.
- **The templates are for the forms of the website.** They are .github/ISSUE_TEMPLATE/bug.md and feature.md
  and .github/pull_request_template.md. `gh issue create --body-file` and `gh pr create --body-file` do not
  use them. Write the issue of a session as before.
