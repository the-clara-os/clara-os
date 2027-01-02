#!/usr/bin/env python3
"""The ANSI test suite of Common Lisp, run against ClaraOS's Lisp (`make ansi`, issue #381).

usage: tools/ansi/run.py <suite> <program> <out> <file>...

<suite> is a checkout of https://gitlab.common-lisp.net/ansi-test/ansi-test, <program> the Lisp world
as a program on this computer (tools/host/ansi.c), <out> the directory for what is found out, and the
files are those that the program's world is made of: the language, the compiler, the object system,
the pretty printer, FORMAT, LOOP, the file system with the stand-in for its disk (tools/ansi/disk.lisp),
and last the image of that disk, which holds the suite's directory sandbox/ (issue #400).

What the suite is, SBCL says (tools/ansi/suite.lisp): where every form of every file begins and ends,
and which tests the suite defines, chapter by chapter. That list of tests is what ClaraOS is held to.
Each chapter then has a process of its own, several of them at once. A process is handed
tools/ansi/rt.lisp, which stands in for the suite's own harness, then the files that the suite loads
before its first chapter, and then the chapter's files in the order of its load.lsp, each form a
record; the program says of every record how it went, and rt.lisp of every test that a record ran.
A form that does nothing but load another file is that file's forms, in its place: the program's
disk holds sandbox/, where the tests read and write, and none of the suite's own files. And two macros of the suite's auxiliary files are left out, HANDLER-CASE and
HANDLER-BIND, which the suite defines in a package that shadows Common Lisp's two. Each is Common
Lisp's own with a LET around it, and ClaraOS, which cannot shadow a name yet, would take them for
new definitions of Common Lisp's. Nothing else stands in for anything: where the suite's own files
ask for more of Common Lisp than there is, the tests that needed it fail.

The suite's own run goes through the chapters in one Lisp and in one directory, so a chapter finds on
the disk what the chapters before it left there. Here a chapter has a disk of its own, and is handed
one form for each thing that it would have found, before its own files (LEFT, issue #593): the
directory scratch/, which a test of the chapter on files makes and four tests of the chapter on
streams write a file into.

The suite's own harness defines every test and runs them after the load, so a test can call a function
that the suite defines after it. Here a test runs where the suite defines it. A test that ended with an
UNDEFINED-FUNCTION runs a second time after the last file of its chapter: the last record of a chapter is
AGAIN, and rt.lisp then says "later" of each such test that passes. Such a test counts as passed, and the
summary names it (issue #670). No other test has a second run.

A process that began again after a form that ended the program gets the tests that the processes before
it kept (issue #674). rt.lisp says "owed" for each test that it keeps and "again" before each second run.
The new process reads the record of each owed test again, with the names of the owed tests around it, and
rt.lisp then keeps those tests and runs nothing. When a second run ends the program, the test of that run
stays as it was, and the next process does the second runs after it. The summary names the chapters that
began again, and each test that had no second run.

A form has twenty seconds (rt.lisp); one that takes longer is interrupted and has run out of time. A
process that ends before its last record has met a form that the program does not survive, and one
that says nothing for a minute has met a form that it does not come back from. That record is
written down as such, and the chapter goes on in another process, which is first handed again the
records before it that ran no test, for what they define.

A test of the suite's list is one of:
  pass     its form gave the values that the test names, where the suite defines it or at its second run
  fail     it gave other values
  error    it ended with a condition, or its record could not be read or evaluated; the words follow
  timeout  it was interrupted after twenty seconds
  crash    it ended the program
  stuck    the program never came back from it
  missing  nothing defined it: the form that would have is no DEFTEST, and did not go well

Written into <out>: summary.md; results.txt, a line for every test, with tabs between the chapter,
the test, one of those words and what ClaraOS said; records.txt, a line for every form of the suite
that is no test and did not go well, with where it is, how it begins and what ClaraOS said;
suite.txt, what SBCL said; and chapters/, the records that each process was handed and everything
that it printed.

From the environment: SBCL, the program of that name; ANSI_CHAPTERS, the chapters to run, with
blanks between them, all of them without it; ANSI_JOBS, how many processes at once, as many as this
computer has processors without it; ANSI_AGAINST, the results.txt of another run, which this one is
then held against: the summary says which tests pass now that did not, and which no longer do, and
the status is 1 when any no longer does.
"""
import collections
import os
import re
import subprocess
import sys
import time

HERE = os.path.dirname(os.path.abspath(__file__))
STANDS_IN = ["compile-and-load.lsp", "rt-package.lsp", "rt.lsp", "cl-test-package.lsp"]  # what rt.lisp is there for
LOADS = re.compile(r'(#[+-]\S+\s+)?\((load|compile-and-load\*?)\s+"([^"]+)"')
A_LOAD = re.compile(r'\((load|compile-and-load\*?)\s+"([^"]+)"\s*\)')
# Two macros of the suite's that need a package that shadows; see the text above.
SHADOWING = ("auxiliary/ansi-aux-macros.lsp", re.compile(r"\(defmacro\s+(handler-case|handler-bind)\s"))
OWN = [open(os.path.join(HERE, "rt.lisp"), "rb").read(), b"(in-package :cl-test)"]  # the first records of every process
ARM = b"(regression-test::arm)\n"   # before every form of the suite: its twenty seconds begin
AGAIN = b"(regression-test::again)"  # the last record of a chapter: the second run of the tests that met an undefined function
OWED = b"(let ((regression-test::*owed* '(%s))) %s\n)"  # a record that a new process reads again, to keep its owed tests
# What a chapter finds on the disk in the suite's own run and not on a disk of its own, as the forms that make it.
# ENSURE-DIRECTORIES-EXIST.8 of files/ makes scratch/; INPUT-STREAM-P.4, OUTPUT-STREAM-P.4 and OPEN-STREAM-P.3 and
# .5 of streams/ write scratch/foo.txt.
LEFT = {"streams": [b'(ensure-directories-exist (merge-pathnames "scratch/" regression-test::*sandbox-path*))']}
SILENCE = 60                        # seconds without a line: the process is taken for stuck
PROCESSES = 400                     # for one chapter, before the run is given up
OUT_OF_TIME = "interrupted from the keyboard"  # what ClaraOS says of a form that rt.lisp's clock interrupted
MARK = "\x01"                       # what a line of the program's or of rt.lisp's begins with
KINDS = ["pass", "fail", "error", "timeout", "crash", "stuck", "missing"]
HEADS = ["pass", "other values", "a condition", "out of time", "ended the program", "never came back", "never defined"]
REDRAWS = 3                         # a test of DRAWN_AGAIN that fails is re-run, a fresh draw, this many times at most
# Tests that the suite's own range of draws makes fail once in a while, where ClaraOS is right: the range
# is one value too wide. PRINT.SINGLE-FLOAT.4 draws a whole number in [-10000000, 10000000) and wants
# "<n>.0f0", but -10000000 prints as "-1.0f7", the exponent form that the standard wants for 10^7 and
# above (22.1.3.1.3); about one run in a thousand draws it. Such a test is drawn again, a fresh chapter,
# up to REDRAWS times, as tools/ansi/rt.lisp draws ENCODE-UNIVERSAL-TIME.1 again (issue #766). Add a test
# here only for a draw that the language is right to refuse, never to hide a defect.
DRAWN_AGAIN = frozenset(["PRINT.SINGLE-FLOAT.4"])


def stop(message):
    sys.exit("ansi: " + message)


def said(answer):
    """What ClaraOS said of a record that did not go well, as the summary has it."""
    how, _, words = answer.partition(" ")
    return "unreadable: " + words if how == "unreadable" else words if how == "error" else answer


def asks_for(text):
    """The files that a form loads, when that is all that it does: a LOAD or a COMPILE-AND-LOAD by
    itself, or an EVAL-WHEN around some. None for every other form."""
    inner = re.fullmatch(r"\(eval-when\s*\([^()]*\)(.*)\)", text, re.S)
    rest = inner.group(1) if inner else text
    return A_LOAD.findall(rest) if re.fullmatch(r"(\s*%s)+\s*" % A_LOAD.pattern, rest) else None


def plain(text):
    """A form's text without its comments and the blanks around it: enough to see what it is."""
    return "\n".join(re.sub(r"(^|\s);.*$", "", line) for line in text.split("\n")).strip()


def symbol_name(word):
    """The name of the symbol that a word of a form is: in capitals, but for what a backslash or bars keep."""
    name, kept, at = "", False, 0
    while at < len(word):
        if word[at] == "\\" and at + 1 < len(word):
            at += 1
            name += word[at]
        elif word[at] == "|":
            kept = not kept
        else:
            name += word[at] if kept else word[at].upper()
        at += 1
    return name


class Record:
    def __init__(self, text, file=None, line=0):
        self.text, self.file, self.line = text, file, line
        self.answer = None  # "ok", "error ...", "unreadable ...", "crash ...", "stuck"
        self.tests = []     # the tests that it ran

    def words(self):
        return plain(self.text.decode("utf-8", "replace")).split()


class Suite:
    """What SBCL said of the suite, and the suite's files."""

    def __init__(self, root, told):
        self.root = root
        self.forms = {}                            # a file's path -> where each of its forms begins and ends
        self.chapters = collections.OrderedDict()  # a chapter -> its tests
        path = chapter = None
        for line in open(told, encoding="utf-8"):
            kind, _, rest = line.rstrip("\n").partition(" ")
            if kind == "file":
                path = rest
                self.forms[path] = []
            elif kind == "form":
                self.forms[path].append(tuple(int(n) for n in rest.split()))
            elif kind == "chapter":
                chapter = rest
                self.chapters[chapter] = []
            elif kind == "test":
                self.chapters[chapter].append(rest)
        if not self.chapters or not self.forms:
            stop("SBCL found no chapter, or no file, in the suite: %s" % told)

    def records(self, path):
        """The forms of a file, each a record, with the line that it begins in."""
        if path not in self.forms:
            stop("the suite's loader asks for %s, and SBCL read no such file: has the loader changed?" % path)
        data = open(os.path.join(self.root, path), "rb").read()
        found = []
        for begin, end in self.forms[path]:
            text = data[begin:end]
            before = 0  # the lines of the stretch that come before the form: blank ones and comments
            for line in text.split(b"\n"):
                if line.strip() and not line.lstrip().startswith(b";"):
                    break
                before += 1
            found.append(Record(text, path, data.count(b"\n", 0, begin) + 1 + before))
        return found

    def place(self, how, name, beside, chapter):
        """Where the suite's loader finds a file: COMPILE-AND-LOAD* among the auxiliary files,
        COMPILE-AND-LOAD beside the file that asks for it, and LOAD in the directory that a
        chapter's load.lsp makes the default, which is the chapter's own."""
        if how == "compile-and-load*":
            return "auxiliary/" + name
        return os.path.normpath(os.path.join(beside if how == "compile-and-load" else chapter, name))

    def loads(self, path):
        """The files that a file of the suite's loader loads, in its order."""
        text = plain(open(os.path.join(self.root, path), encoding="utf-8", errors="replace").read())
        found = []
        for condition, how, name in LOADS.findall(text):
            if condition and condition.strip() != "#-lispworks":
                stop("%s loads %s only %s, and this runner knows no such condition: look at the suite's loader"
                     % (path, name, condition.strip()))
            found.append(self.place(how, name, os.path.dirname(path), os.path.dirname(path)))
        return found


class Chapter:
    def __init__(self, suite, name, common, out):
        self.name, self.out = name, out
        self.records = [Record(text) for text in OWN]
        self.loaded = set()
        for path in common:
            self.add(suite, path, "")
        self.left = [Record(text) for text in LEFT.get(name, [])]  # what the chapters before it left on the disk
        self.records += self.left
        for path in suite.loads(name + "/load.lsp"):
            self.add(suite, path, name)
        self.records.append(Record(AGAIN))
        self.later = []                             # the tests that passed at their second run
        self.owed = collections.OrderedDict()       # a test that waits for its second run -> its record
        self.unpaid = []                            # the tests whose second run ended the program
        self.todo = list(range(len(self.records)))  # the records that the next process is handed
        self.processes = 0
        self.done = False
        self.tests = collections.OrderedDict()      # a test -> (what became of it, ticks, the words, its record)
        self.seconds = 0.0
        self.system = None

    def add(self, suite, path, chapter, depth=0):
        """A file's records, and in the place of a form that loads another file, that file's."""
        if depth > 8:
            stop("%s loads itself" % path)
        if path.startswith("auxiliary/") and path in self.loaded:
            return  # the suite loads such a file once
        self.loaded.add(path)
        for record in suite.records(path):
            text = plain(record.text.decode("utf-8", "replace"))
            if path == SHADOWING[0] and SHADOWING[1].match(text):
                continue
            asked = asks_for(text)
            if asked is None:
                self.records.append(record)
                continue
            for how, name in asked:
                other = suite.place(how, name, os.path.dirname(path), chapter)
                if how == "load" or other not in self.loaded:
                    self.add(suite, other, chapter, depth + 1)

    def start(self, program, lisp):
        self.processes += 1
        self.path = os.path.join(self.out, "chapters", "%s-%d" % (self.name, self.processes))
        with open(self.path + ".records", "wb") as f:
            for index in self.todo:
                text = self.records[index].text if index < len(OWN) else ARM + self.records[index].text
                names = [name for name, record in self.owed.items() if record == index]
                if names and self.records[index].answer is not None:
                    # A record of an earlier process: rt.lisp keeps its owed tests and runs nothing.
                    quoted = " ".join('"%s"' % name.replace("\\", "\\\\").replace('"', '\\"') for name in names)
                    text = ARM + OWED % (quoted.encode("utf-8"), self.records[index].text)
                f.write(b"%d %d\n" % (index, len(text)) + text + b"\n")
        self.log = open(self.path + ".log", "wb")
        self.process = subprocess.Popen([program] + lisp, stdout=self.log, stderr=subprocess.STDOUT,
                                        env=dict(os.environ, ANSI_RECORDS=self.path + ".records"))
        self.size, self.heard, self.began = 0, time.time(), time.time()

    def ended(self):
        """False while the process runs. Otherwise it has ended, or was ended, and what it said is read."""
        size = os.path.getsize(self.path + ".log")
        stuck = False
        if self.process.poll() is None:
            if size != self.size:
                self.size, self.heard = size, time.time()
            if time.time() - self.heard < SILENCE:
                return False
            self.process.kill()
            self.process.wait()
            stuck = True
        self.log.close()
        self.seconds += time.time() - self.began
        self.read(stuck)
        return True

    def read(self, stuck):
        said = open(self.path + ".log", "rb").read().decode("utf-8", "replace")
        system = re.search(r"^ClaraOS (\S+) on this computer", said, re.M)
        self.system = system.group(1) if system else self.system
        new = set(i for i in self.todo if self.records[i].answer is None)
        at = 0      # how far into self.todo the answers have come
        tests = []  # the tests that have run since the last answer
        for line in said.split("\n"):
            if line.startswith(MARK + "T\t"):
                parts = line.split("\t")
                if len(parts) == 5:
                    tests.append((parts[2], parts[1], int(parts[3]) if parts[3].isdigit() else 0, parts[4]))
                continue
            answer = re.match(MARK + r"(\d+) (.*)$", line)
            if not answer or at == len(self.todo) or int(answer.group(1)) != self.todo[at]:
                continue
            if self.todo[at] in new:
                self.keep(self.todo[at], answer.group(2), tests)
            at += 1
            tests = []
        for index in range(len(OWN)):
            if self.records[index].answer != "ok":
                stop("%s: tools/ansi/rt.lisp did not load in ClaraOS (%s): %s.log"
                     % (self.name, self.records[index].answer, self.path))
        for record in self.left:
            if record.answer not in (None, "ok"):
                stop("%s: what the chapters before it leave on the disk was not made (%s): %s.log"
                     % (self.name, record.answer, self.path))
        if at == len(self.todo):
            if "ansi: every record is answered" not in said:
                stop("%s: the program ended after its last record and did not say so: %s.log" % (self.name, self.path))
            self.done = True
            return
        index = self.todo[at]
        if index not in new:
            stop("%s: a record that went well in the process before did not in this one: %s.log" % (self.name, self.path))
        if stuck:
            self.keep(index, "stuck", tests)
        else:
            panic = [line for line in said.split("\n") if line.startswith("panic:")]
            self.keep(index, "crash " + (panic[-1] if panic else "the program ended with status %s" % self.process.returncode),
                      tests)
        # The next process: the records so far that ran no test, for what they define, the records of the
        # tests that wait for their second run, and then the rest.
        last = len(self.records) - 1
        if index == last:
            # A second run ended the program: the test of that run stays as it was, and each test before
            # it had its second run.
            tried = [name for name, how, _, _ in tests if how == "again"]
            if tried and tried[-1] in self.owed:
                self.unpaid.append(tried[-1])
            for name in tried:
                self.owed.pop(name, None)
        owed = set(self.owed.values())
        self.todo = [i for i in self.todo[:at] if not self.records[i].tests or i in owed] + self.todo[at + 1:]
        if index == last and self.owed:
            self.records[last].answer = None
            self.todo.append(last)

    def keep(self, index, answer, tests):
        self.records[index].answer = answer
        for name, how, ticks, words in tests:
            if how == "owed":
                self.owed[name] = index
                continue
            if how == "again":
                continue
            if how == "later":
                self.later.append(name)
                self.owed.pop(name, None)
                how = "pass"
            self.tests[name] = (how, ticks, words, index)
            if name not in self.records[index].tests:
                self.records[index].tests.append(name)

    def outcome(self, test, named):
        """What became of a test of the suite's list: one of KINDS, and what ClaraOS said."""
        if test in self.tests:
            how, _, words, _ = self.tests[test]
            return how, words
        if test not in named:
            return "missing", ""
        # The record that names it never ran it: what became of the record became of the test.
        how, _, words = named[test].answer.partition(" ")
        if how in ("crash", "stuck"):
            return how, words
        return ("timeout", "") if words == OUT_OF_TIME else ("error", said(named[test].answer))


def told_by_sbcl(root, out):
    told = os.path.join(out, "suite.txt")
    sbcl = os.environ.get("SBCL") or "sbcl"
    began = time.time()
    try:
        went = subprocess.run([sbcl, "--noinform", "--non-interactive", "--load", os.path.join(HERE, "suite.lisp"),
                               os.path.abspath(told)], cwd=root, stdout=subprocess.PIPE, stderr=subprocess.STDOUT)
        version = subprocess.run([sbcl, "--version"], stdout=subprocess.PIPE).stdout.decode().strip()
    except OSError as e:
        stop("%s, which reads the suite, does not start: %s" % (sbcl, e))
    if went.returncode != 0:
        sys.stdout.write(went.stdout.decode("utf-8", "replace")[-4000:])
        stop("SBCL did not load the suite, status %d" % went.returncode)
    print("%s has read and loaded the suite in %.0f seconds" % (version, time.time() - began), flush=True)
    return told, version


def main():
    if len(sys.argv) < 5:
        stop(__doc__.split("\n\n")[1])
    root, program, out = sys.argv[1:4]
    lisp = sys.argv[4:]
    os.makedirs(os.path.join(out, "chapters"), exist_ok=True)
    for name in os.listdir(os.path.join(out, "chapters")):
        os.remove(os.path.join(out, "chapters", name))
    began = time.time()
    told, version = told_by_sbcl(root, out)
    suite = Suite(root, told)
    common = suite.loads("gclload1.lsp")
    for name in STANDS_IN:
        if name not in common:
            stop("gclload1.lsp no longer loads %s, which tools/ansi/rt.lisp stands in for: look at the suite's loader"
                 % name)
    common = [path for path in common if path not in STANDS_IN]
    only = os.environ.get("ANSI_CHAPTERS", "").split()
    for name in only:
        if name not in suite.chapters:
            stop("the suite has no chapter %s; it has %s" % (name, " ".join(suite.chapters)))
    chapters = [Chapter(suite, name, common, out) for name in suite.chapters if not only or name in only]
    jobs = int(os.environ.get("ANSI_JOBS") or 0) or os.cpu_count() or 2
    waiting, running = list(chapters), []
    while waiting or running:
        while waiting and len(running) < jobs:
            running.append(waiting.pop(0))
            running[-1].start(program, lisp)
        time.sleep(0.1)
        for chapter in list(running):
            if not chapter.ended():
                continue
            running.remove(chapter)
            if chapter.done:
                print("%-22s %5d forms, %5d tests ran, %5.1f seconds%s"
                      % (chapter.name, len(chapter.records) - len(OWN) - len(chapter.left) - 1, len(chapter.tests), chapter.seconds,
                         ", %d processes" % chapter.processes if chapter.processes > 1 else ""), flush=True)
            elif chapter.processes == PROCESSES:
                stop("%s: %d processes, and not at its end: %s.log" % (chapter.name, PROCESSES, chapter.path))
            else:
                waiting.insert(0, chapter)
    against = os.environ.get("ANSI_AGAINST")
    if against:
        redraw(suite, chapters, common, against, program, lisp, out)
    commit = subprocess.run(["git", "-C", root, "rev-parse", "HEAD"], stdout=subprocess.PIPE).stdout.decode().strip()
    sys.exit(report(suite, chapters, out, time.time() - began, version, commit))


def run_chapter(chapter, program, lisp):
    """Drive one chapter to its end, a new process after each that did not reach it, as the main loop does."""
    chapter.start(program, lisp)
    while True:
        if not chapter.ended():
            time.sleep(0.1)
            continue
        if chapter.done or chapter.processes == PROCESSES:
            return
        chapter.start(program, lisp)


def redraw(suite, chapters, common, against, program, lisp, out):
    """Draw a DRAWN_AGAIN test again, a fresh chapter, when it failed on an unlucky draw that main passed,
    so a sound run does not fail the job (issue #766). The fresh logs go under a redraw/ directory, so the
    first run's logs stay for a real regression. A test that still fails after REDRAWS draws keeps that."""
    before = {}
    for line in open(against, encoding="utf-8"):
        parts = line.rstrip("\n").split("\t")
        if len(parts) >= 3:
            before[parts[1]] = parts[2]
    hot = os.path.join(out, "redraw")
    for chapter in chapters:
        pending = [test for test in DRAWN_AGAIN
                   if test in suite.chapters.get(chapter.name, ()) and before.get(test) == "pass"
                   and chapter.tests.get(test, (None,))[0] != "pass"]
        drew = 0
        while pending and drew < REDRAWS:
            os.makedirs(os.path.join(hot, "chapters"), exist_ok=True)
            fresh = Chapter(suite, chapter.name, common, hot)
            run_chapter(fresh, program, lisp)
            drew += 1
            for test in list(pending):
                if fresh.tests.get(test, (None,))[0] == "pass":
                    chapter.tests[test] = fresh.tests[test]
                    pending.remove(test)
            print("%-22s drawn again (%d): %s"
                  % (chapter.name, drew, "all pass now" if not pending else "%d still failing" % len(pending)), flush=True)


def report(suite, chapters, out, seconds, version, commit):
    rows, results, reasons, slow, others, records = [], [], collections.Counter(), [], [], []
    seen = set()
    for chapter in chapters:
        listed = set(suite.chapters[chapter.name])
        named = {}  # the name of a test -> the record that names it and never came to run it
        for record in chapter.records:
            if record.answer == "ok" or record.tests:
                continue
            words = record.words()
            if len(words) > 1 and symbol_name(words[1].rstrip(")")) in listed:
                named[symbol_name(words[1].rstrip(")"))] = record
            elif record.file and (record.file, record.line) not in seen:
                seen.add((record.file, record.line))
                records.append(("%s:%d" % (record.file, record.line), " ".join(words[:2])[:80], record.answer))
        count = collections.Counter()
        for test in suite.chapters[chapter.name]:
            how, words = chapter.outcome(test, named)
            count[how] += 1
            results.append((chapter.name, test, how, words))
            if how == "error":
                reasons[words] += 1
        others += [(chapter.name, test) for test in chapter.tests if test not in listed]
        slow += [(ticks, chapter.name, test) for test, (how, ticks, _, _) in chapter.tests.items() if ticks >= 100 and how != "timeout"]
        rows.append((chapter.name, len(listed), count))
    total = collections.Counter()
    for _, _, count in rows:
        total.update(count)
    tests = sum(n for _, n, _ in rows)
    with open(os.path.join(out, "results.txt"), "w", encoding="utf-8") as f:
        f.writelines("\t".join(result) + "\n" for result in results)
    with open(os.path.join(out, "records.txt"), "w", encoding="utf-8") as f:
        f.writelines("\t".join(record) + "\n" for record in records)

    system = next((chapter.system for chapter in chapters if chapter.system), "?")
    text = ["## The ANSI test suite, against ClaraOS %s" % system, "",
            "**%s of %s tests pass**, %.1f%%%s. The suite is at `%s`, and %s counts its tests. %s, %s forms, "
            "%d processes, %.0f seconds."
            % (f"{total['pass']:,}", f"{tests:,}", 100.0 * total["pass"] / max(tests, 1),
               "" if len(chapters) == len(suite.chapters) else ", in the chapters that were asked for", commit[:12],
               version, "%d chapters" % len(chapters) if len(chapters) != 1 else "One chapter",
               f"{len(set((r.file, r.line) for chapter in chapters for r in chapter.records if r.file)):,}",
               sum(chapter.processes for chapter in chapters), seconds), "",
            "| chapter | tests | " + " | ".join(HEADS) + " |", "|---|" + "---:|" * (len(KINDS) + 1)]
    for name, n, count in rows:
        text.append("| %s | %d | " % (name, n) + " | ".join(str(count[kind]) for kind in KINDS) + " |")
    text.append("| **all** | **%d** | " % tests + " | ".join("**%d**" % total[kind] for kind in KINDS) + " |")

    status = 0
    against = os.environ.get("ANSI_AGAINST")
    if against:
        before = {}
        for line in open(against, encoding="utf-8"):
            parts = line.rstrip("\n").split("\t")
            if len(parts) >= 3:
                before[parts[1]] = parts[2]
        both = [(chapter, test, how) for chapter, test, how, _ in results if test in before]
        gained = [(chapter, test) for chapter, test, how in both if how == "pass" and before[test] != "pass"]
        lost = [(chapter, test, how) for chapter, test, how in both if how != "pass" and before[test] == "pass"]
        text += ["", "### Held against `%s`" % against, "",
                 "Of the %s tests that both runs have, %s passed there and %s pass here: **%d pass that did not, "
                 "and %d no longer do.**"
                 % (f"{len(both):,}", f"{sum(1 for _, test, _ in both if before[test] == 'pass'):,}",
                    f"{sum(1 for _, _, how in both if how == 'pass'):,}", len(gained), len(lost))]
        if lost:
            status = 1
            text += ["", "No longer passing:", ""] + ["- `%s` in %s: %s" % (test, chapter, how) for chapter, test, how in lost[:200]]
        if gained:
            text += ["", "Passing now:", "", " ".join("`%s`" % test for _, test in gained[:400])
                     + (" and %d more" % (len(gained) - 400) if len(gained) > 400 else "")]

    again = ["%s (%d processes)" % (chapter.name, chapter.processes) for chapter in chapters if chapter.processes > 1]
    if again:
        text += ["", "### Chapters that began again", "",
                 "A form ended the program, or the program did not answer for a minute, and a new process "
                 "went on after that form.", "", ", ".join(again)]
    unpaid = [test for chapter in chapters for test in chapter.unpaid]
    if unpaid:
        text += ["", "### Tests that had no second run", "",
                 "Each called a function that the suite defines after the test. Its second run ended the "
                 "program, so its first result stays.", "", " ".join("`%s`" % test for test in unpaid[:200])]
    later = [test for chapter in chapters for test in chapter.later]
    if later:
        text += ["", "### Tests that passed at their second run", "",
                 "Each called a function that the suite defines after the test, and passed after the last file "
                 "of its chapter.",
                 "", " ".join("`%s`" % test for test in later[:200])]
    if reasons:
        text += ["", "### What stands in the way of the most tests", "",
                 "What ClaraOS said of the tests that ended with a condition, or whose form it could not read or evaluate.",
                 "", "| tests | what ClaraOS says |", "|---:|---|"]
    for reason, n in reasons.most_common(30):
        text.append("| %d | %s |" % (n, reason.replace("|", "\\|")[:200]))
    if records:
        text += ["", "### The forms that are no tests", "",
                 "%s of the suite's forms that are no tests could not be read or evaluated, and what they define "
                 "is not there for the tests after them. They are in `records.txt`." % f"{len(records):,}",
                 "", "| forms | what ClaraOS says |", "|---:|---|"]
        for reason, n in collections.Counter(said(answer) for _, _, answer in records).most_common(15):
            text.append("| %d | %s |" % (n, reason.replace("|", "\\|")[:200]))
    hard = []
    for where, head, answer in records:
        how, _, words = answer.partition(" ")
        if how in ("crash", "stuck") or words == OUT_OF_TIME:
            hard.append("- `%s`, `%s`: %s" % (where, head, {"crash": "ended the program, " + words,
                                                           "stuck": "never came back"}.get(how, "ran out of time")))
    for chapter, test, how, words in results:
        if how in ("timeout", "crash", "stuck"):
            hard.append("- `%s` in %s: %s" % (test, chapter, {"crash": "ended the program, " + words,
                                                              "stuck": "never came back"}.get(how, "ran out of time")))
    if hard:
        text += ["", "### Forms that ran out of time, ended the program, or never came back", ""] + hard[:100]
    if slow:
        text += ["", "### Tests that took a second or more of their twenty", ""]
        text += ["- `%s` in %s: %.1f s" % (test, chapter, ticks / 100) for ticks, chapter, test in sorted(slow, reverse=True)[:50]]
    if others:
        text += ["", "### Tests that ran and that SBCL does not count", "", " ".join("`%s`" % test for _, test in others[:200])]
    with open(os.path.join(out, "summary.md"), "w", encoding="utf-8") as f:
        f.write("\n".join(text) + "\n")
    print("\n" + "\n".join(text))
    if status:
        print("\nansi: tests of the suite that passed in %s do not pass here" % against)
    return status


if __name__ == "__main__":
    main()
