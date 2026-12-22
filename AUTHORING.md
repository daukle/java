# Authoring notes

`plugin.lua` and `lib/*.lua` are the whole plugin. It is published as a release asset, one
uncompressed tar of those, and acquired by a `[plugins]` entry naming `daukle/java@<range>`.
**Whatever the plugin reads at run time belongs in `lib/`, with no folder below it**: core's example
harness stages `plugin.lua` and `lib/`, and the asset takes `lib/*.lua`. `test/cases.sh` runs every
case on that asset, and fails when the asset, the staged files and the committed files differ. `tools/jdks` is a second plugin that maintains the JDK table for this
repository's own `daukle.toml`, and is not published.

## What this plugin owns

A `java` toolchain that compiles, tests, runs and packages a JVM project, with its resources, using
a JDK it provisions itself. It generates no file anywhere. Everything it writes into the project is
written by `javac`, `jar` or the test launcher into `build/daukle/java/`.

It also exports `lib/jdks`, which picks the JDK archive for a host, a vendor and a version.
`for_host` returns it, `problem_for_host` says why there is none, `libc_of` recognises a musl host
and `rows` lists everything a project can name. A dependent plugin reaches it with
`daukle.require("java:lib/jdks")` and provisions the archive itself, under its own capability.
`lib/launcher` is exported on the same terms: `jar(feature)` is the pinned JUnit Platform console
launcher that runs on that feature release.

## What it does not own

**Coordinates.** This toolchain takes artifacts that are already pinned by url and sha256; it
resolves nothing, reads no POM and computes no transitive closure. Turning
`group:artifact:version` into a set of urls is what `gradle` and `maven` are for.

**A fat jar, and `mergeServiceFiles`.** `java:jar` packages this project's own classes and bundles
no dependency. Merging several jars correctly needs the resource-merge rules a shaded build has, and
a half-done version produces a jar that runs until a `ServiceLoader` lookup returns the wrong
implementation.

**`daukle/gradle` serves it instead, and that is measured rather than offered as a consolation.**
All 62 build files in this tree that apply a shadow plugin are Gradle build files, and
`daukle/gradle` applies a real one from a jar `daukle/maven` pinned, relocates the closure and
produces a jar `java -jar` runs, with no repository in the generated build and no Gradle in the
project. So the user is not sent back to the tool, which is the only test this boundary has to
pass. `D-114`, and `D-48` ranks the rest: a sources jar is wanted by 5 build files and a javadoc
jar by 3.

**A multi-project build, and `daukle/gradle` serves that one too.** This toolchain compiles one
source tree per project and models no module graph: there is no `[modules]` here, no inter-module
dependency and no per-module source root. `daukle/gradle` takes core's `[modules]` list, writes a
`settings.gradle` including each module and a build file per module, and makes `requires` a real
`implementation project(':x')`. The shape is small where it occurs, **2 to 5 modules in 51 of the
60 multi-project roots in this tree**, and it is Gradle's own mechanism rather than one invented
here. `D-111`.

A processor path apart from the class path, the module path, javadoc and signing. The design spec's
section 3 lists them with the reason. **Tests left this list on 2026-10-04** and are below; a
processor found on the class path runs, as "The host's environment, and annotation processing" says.

## The classpath

A dependency is declared as a pinned artifact, and repeated for as many as the project has:

```toml
[[toolchains.java.classpath]]
url = "https://repo1.maven.org/maven2/org/slf4j/slf4j-api/2.0.13/slf4j-api-2.0.13.jar"
sha256 = "..."
as = "slf4j-api 2.0.13"
```

`url` and `sha256` are both required: a classpath entry is pinned like every other acquisition and
there is no unpinned form. `as` is an optional label for the acquisition report. Entries reach
`java:compile` and `java:run` in **declaration order**, which is preserved because classpath order
decides which of two copies of a class wins. `testClasspath` takes the same fields and reaches
`java:test-compile` and `java:test` only, **never `java:compile`**: a test-only dependency is not
on the main compile classpath, which is `testImplementation` against `implementation` in Gradle's
terms. It reached `java:compile` until 2026-10-04, so a main source could import a test-only
dependency, compile, and fail at run time.

**The jar is kept as a jar and never unpacked**, and that is the whole point rather than an
implementation detail. An exploded jar is not a jar: a multi-release dependency serves its
versioned classes as a file on the classpath and its **base** classes as the same content in a
directory, with no error and no warning, and signed jars and sealed packages lose their meaning the
same way. Measured both ways; see `2026-10-02-java-classpath-design.md`.

**An entry with `path` is a distribution archive rather than a single jar.** It is provisioned and
unpacked, and `path` names the directory inside it that belongs on the classpath:

```toml
[[toolchains.java.classpath]]
url = "https://example.invalid/some-distribution.tar.gz"
sha256 = "..."
path = "lib"
```

The JVM expands its own `lib/*` wildcard, so a directory of jars needs no enumeration. Use this form
only for an archive that really is a distribution: a single jar given a `path` would be unpacked,
which is what the paragraph above warns about.

**A producer can hand its artifact over instead**, in its own module block for this toolchain, with
the same `url` and `sha256` fields. That is the same shape `daukle/c` receives and writes into a
`FetchContent` block; here the two fields are fetched rather than delegated.

## Limits a user will meet

**`roots` NARROWS what is compiled; leaving it out compiles everything.** A toolchain naming
neither `roots` nor `main` compiles every `.java` under `sourceRoot`, which is what a library needs:
its entry points are its consumers and none of them exists at compile time. Gradle's `java` plugin
compiles the whole tree with no configuration, and a replacement that charges for what the original
gives away is not one. `main` is still required by `java:run` and `java:jar`, which need an entry
point.

**When you DO name `roots`, a class no root reaches is not compiled, and nothing here reports it.**
`javac -sourcepath` compiles what is reachable from the roots it is given, so a class reached only
reflectively or through `ServiceLoader` is absent from the output and the first symptom is a
`NoClassDefFoundError` in a consumer. **This plugin cannot warn**: the sandbox gives a plugin no
log channel, only `error()`, and erroring would break the legitimate case of narrowing on purpose.
Leaving `roots` out is the remedy.

**A class name may use only ASCII identifiers.** `javac` accepts more; this plugin's validation
does not, because Lua's `%a` is ASCII-only under the sandbox's locale.

## Which JDK a project gets

`version` is a feature release (`"21"`) or an exact one (`"21.0.4"`, `"8.0.422"`). A range is
refused: matching one would mean a semver implementation in Lua. `vendor` says whose build it is,
and `daukle/jdks/supported.md` lists what every vendor has for every platform.

| `version` | which archive |
| --- | --- |
| `"21"` | the newest build of the newest release that the vendor still offers for the host |
| `"21.0.4"` | the first build of it that came to the table: a fixed pin |
| `"21.0.4+9.1"` | that build, for a version a vendor built again |

**An exact version stays where it is on a platform.** A rebuild becomes a row of its own, and a build
its vendor withdraws stays in the table: a feature release passes over it, an exact version still
names it, and the acquisition report then says `withdrawn by its vendor` and which rebuild can be
named instead. The download may be gone all the same.

**Only a version with its build, `"21.0.4+7"`, is one build everywhere.** Where a vendor rebuilt a
version for some platforms alone, the exact version is a different build on each: Temurin's 17.0.9 is
build 9.1 on Windows and 9 elsewhere. And a vendor that adds an older build for a platform later
moves the exact version on that platform to it, because the older build stands first.

**A feature release differs by platform** where a vendor built its newest release for some alone:
Temurin's 21 on arm64 Windows is one release behind. The acquisition report names the exact version
and build.

**`version` is which JDK COMPILES and `release` is which bytecode comes OUT.** `javac --release 8`
from a modern JDK emits Java 8 classes with Java 8's API signatures, so a library that targets an
old Java does not need an old JDK. A project that wants the old compiler itself names it.

**`version` may be left out, and then it is 21; `vendor` may be, and then it is Temurin**, which
builds nearly every platform. Neither default is read from the host, and changing one is a breaking
change.

**Under a range such as `^2` a feature release, or a version left out, moves by itself.** daukle keeps
no lock for a plugin range, so the next release of this plugin brings its newer builds to a project
nobody changed, and two machines can differ until both have it. A project that must keep its JDK
writes an exact version.

**A release whose table moved a feature release is a minor one at least**, never a patch, and its
notes list every move, which `jdks:refresh` prints at its end. A move backwards is never ordinary. The
plugin's own version stands in `daukle.toml`, and a release is a tag of that number.

**Every archive is pinned by the sha256 its vendor publishes.** `lib/jdk_releases.lua` holds the
rows and nobody writes it by hand:

| command | does |
| --- | --- |
| `daukle jdks:refresh --resolve` | reads every vendor's release index over TLS, rewrites the table and the list, and names every row it marked as withdrawn and every feature release that moved |
| `daukle jdks:check` | offline: both files are byte for byte what a refresh writes for the rows in them, and every address is the vendor's; `test/cases.sh` runs it |
| `daukle jdks:review` | holds the two files in `proposed/` against this table, and refuses a pull request that `proposed/files.txt` says changes more; `jdks.yml` writes the three and runs it |
| `daukle jdks:verify` | compares every part of every row with what its vendor publishes now; `jdks.yml` runs it weekly |
| `daukle jdks:news` | names the Java versions vendors released since the last refresh; `jdks.yml` runs it weekly |

A refresh is refused where a vendor publishes another digest for something already in the table,
because published bytes do not change; where a vendor's pages list less than nine tenths of what they
listed, because that is a broken page; and where the newest build of a feature release is no longer
listed. For the last, look at the vendor's page, and if the build was withdrawn, say so by name:
`DAUKLE_JDKS_WITHDRAWN="temurin 21.0.13.1"`, several with commas between. All but `jdks:check` need
`curl` and `tar` on `PATH`. GitHub's API allows 60 requests an hour without a `GITHUB_TOKEN`, and one
run needs more than half of them.

**A table may only grow.** `jdks:review` lets every old row stay as it is and in its order, but for the
mark of a withdrawn build and an address its vendor moved with the digest unchanged. A new row must be
listed by its vendor now, in every part. It stands behind the older builds of its version, and no
build of that version the vendor lists may be left out, because the first one is the exact version for
good. No feature release may move backwards, so a pull request with a refresh that was told so by name
fails here, and a person decides.

**The target branch judges a pull request, not the pull request itself.** `jdks.yml` runs on
`pull_request_target`: the target branch's workflow, tools and `lib/jdks.lua`, over the proposed files
read as text. A change to the table comes alone, and every other file is read by a person, because
this check cannot judge it: it fails on a pull request that changes anything else, such as
`tools/jdks`, `lib/jdks.lua` or the workflow itself. A direct push to a branch is not reviewed at all.

**A row takes its version from what the vendor states about the build, never from a file name that
says something else.** Amazon left Java's fourth number out of its names until October 2026, so
Corretto's comes from the version file of the release's source; IBM's names carry a number of its own,
so Semeru's comes from the description beside each archive. The folder a JDK is in is read from the
beginning of the archive itself.

**The table is strings and nothing else**: for each vendor its address shapes with the changing parts
in braces, and one line per release. What an index says is held against a list of characters and the
vendor's own address before it is asked for and before it is written. It is about 0.4 MB and grows by
about 0.1 MB a year, so it reaches the 1 MiB daukle allows a module around 2032. It must stay one
module, because `daukle/gradle`, which loads it, is at the limit of 64. Writing the digests in base
64 instead of hexadecimal would take off another third.

**A release newer than the table is refused, not looked up.** The message names what the vendor has
here and says that a newer one comes with the next version of the plugin. Fetching it from the
vendor's index instead would provide a JDK no committed digest vouches for, and make one manifest
mean two compilers on two days.

**Not provided, and why:**

| what | why |
| --- | --- |
| BellSoft Liberica | its index publishes sha1 and no sha256 |
| JetBrains Runtime, Tencent Kona | no index reader is written yet |
| Corretto releases whose notes give an md5 alone | nothing to pin: all of 15 and 16, and the older updates of 8, 11 and 17 |
| GraalVM before Java 17.0.7 | its file names do not say which Java release they are |
| Oracle before 17, and the later updates of 17 and 21 | Oracle asks for a login |
| 32-bit builds | daukle reports every 32-bit and unusual architecture as `x86`, so none can be told apart |

**A musl host gets a musl build.** daukle tells a plugin the system and not its C library, so a task
asks `ldd`, which a Linux host needs on `PATH`. `sync` runs no tool, so a vendor without a musl
build is refused by the first task on such a host and not by `sync`.

**An older JDK's own tools differ, and the plugin follows them.** Java 8 gets `-source` and
`-target` for `release` and `jar`'s short options, so `jarArgs` for it must be short options too.
Below Java 17 the tests run on JUnit 5's launcher, because JUnit 6 needs 17.

**The first build downloads roughly 331 MB and reports no progress while it does.** That is daukle's
open risk, not this plugin's, and it is named here because this is where a user meets it.

## How sources are found

With no `roots` and no `main`, the plugin enumerates the source tree itself, using the JDK it has
already provisioned:

```
jar --create --file .daukle-sources.jar -C <sourceRoot> .
jar --list   --file .daukle-sources.jar
```

`jar` walks a tree recursively and prints it, identically on every platform. **This is the only
enumeration available to a plugin**: the sandbox has no directory verb and `daukle.read` takes one
file. The archive is written in the derived directory, never in the repository.

Three refusals rather than silence: a missing `sourceRoot` and a `sourceRoot` holding no `.java`
are each an error naming the directory, and a listing larger than the **1 MiB** daukle captures
from a tool (`truncated`) is an error telling the user to name `roots` explicitly.

**The list reaches `javac` through an `@argfile`, and since 2026-10-04 that is true.** It was
written here before it was built: the paths used to be appended to `argv` one per source, and
`daukle.exec` takes at most 256 arguments, so a project of roughly **250 sources could not compile
at all**. `D-80` measured that raising the cap would not have helped, because Windows refuses a
command line over 32767 characters, which at ordinary path lengths is fewer sources still, and
because the real ceiling is a character count that moves when the checkout moves. The argfile makes
the whole list one argument: **400 sources compile, where 253 failed.**

**The quoting rule is not obvious and the obvious one is wrong.** `javac` treats backslash as an
escape INSIDE quotes, so an unescaped `"C:\Users\finn\..."` arrives as `C:Users innAppData...`.
Each path is quoted AND its backslashes doubled, which is the one form that survives both a Windows
path and a path containing a space. On POSIX the doubling matches nothing and the quoting carries
the space. **`jar` does not accept that same file** (`option --file requires an argument`), so the
dialect is per tool and lives here rather than in core, which is why `daukle.write` hands back a
path and formats nothing.

`javac` itself cannot do this: a directory argument is refused, it expands a FLAT glob but refuses
`**`, so a package tree genuinely needs a list.

## The host's environment, and annotation processing

**A build does not depend on the developer's shell.** Five host variables change what a JDK tool
does, and every tool this plugin runs gets each one the host sets as an empty value. Measured
2026-11-30 on Windows with Temurin 17.0.13, 21.0.5 and 25.0.4.1, all three alike:

| variable | read by | blank |
| --- | --- | --- |
| `CLASSPATH` | `javac` when no `-cp` is given, which is `java:compile` with an empty `classpath` | same as unset: same class file |
| `JDK_JAVAC_OPTIONS` | `javac` | same as unset |
| `JDK_JAVA_OPTIONS` | `java` | `java` prints `NOTE: Picked up JDK_JAVA_OPTIONS:` with nothing after it |
| `_JAVA_OPTIONS`, `JAVA_TOOL_OPTIONS` | every JVM, so `javac`, `java` and `jar` | the JVM prints `Picked up <name>:` with nothing after it |

A variable the host does not set is left unset, so the usual build prints nothing new. **Blanking
is the most a plugin can do**: `daukle.exec`'s `env` sets a variable and has no form that removes
one, which is why the three JVM variables still leave their empty note behind when the host set them.
`ignores-the-hosts-jdk-option-variables` sets four of them to options that fail the build.

**Annotation processing is stated, never left to the JDK's default.** `java:compile` and
`java:test-compile` pass `-proc:full` first from Java 21 on, because the default changed under the
same manifest: JDK 21 runs a processor it finds on the class path, and JDK 25 runs none unless an
option configures processing. An older JDK runs it by default and gets no flag, since only late
updates of each accept it. Measured on 21 and 25: a project with no processor gets the same class
files and the same output, and JDK 21 drops its "Annotation processing is enabled because one or
more processors were found" note. A `-proc:none` or `-proc:only` in `compileArgs` still wins, being
later. `runs-annotation-processors-on-jdk-25` is the case.

## Resources, and what a jar contains

`resourceRoot` defaults to `src/main/resources` and `testResourceRoot` to `src/test/resources`.
**Both are optional and silently absent**, which is the asymmetry worth knowing: a missing
`sourceRoot` is an error, because a project with no sources is a mistake, and a missing resource
directory is the common case.

**Resources are never copied.** The directory goes on the classpath as itself and into a jar as a
second `-C` group, so `java:run` and `java:test` see a resource exactly as a packaged consumer
would. Nothing is staged into `classes/`, which also means a plugin needs no ability to write
files.

| root | compile | test compile | run | jar | test | sources jar |
| --- | --- | --- | --- | --- | --- | --- |
| `sourceRoot` | compiled | via `classes/` | via `classes/` | via `classes/` | via `classes/` | **packaged** |
| `resourceRoot` | no | **classpath** | **classpath** | **packaged** | **classpath** | **packaged** |
| `testResourceRoot` | no | **classpath** | no | no | **classpath** | no |

**Resources are not on `java:compile`'s classpath**: putting them there lets a main source resolve a
class out of a resource directory, which is a confusing way to make a build pass. **`java:test-compile`
puts both resource roots on its `-cp`**, after `classes/` and before the dependencies, the same
entries `java:test` runs with; so a processor registered under `resourceRoot`'s
`META-INF/services` runs when the tests compile. **A test fixture never reaches the jar**, which is
why `testResourceRoot` stops at the test classpath.

**`main` is optional for `java:jar` and required for `java:run`.** With no `main` the jar carries
no `Main-Class`, exactly as Gradle's does, because a library has no entry point. That is `D-74`'s
finding applied one task over: `java:compile` stopped requiring `roots` for the same reason and
`java:jar` went on charging for it until 2026-10-04.

## N entry points

`main` names ONE class and a project with several runnable ones had no way to name the rest.
`[toolchains.java.entries.<name>]` registers a `java:run-<name>` task for each:

```toml
[toolchains.java]
main = "com.example.Main"          # optional, still what `java:run` runs

[toolchains.java.entries.cheapest]
main = "com.example.CheapestExample"

[toolchains.java.entries.display-demo]
main = "io.github.intisy.signalflux.DisplayDemo"
runArgs = ["--fullscreen"]
```

**`java:run-<name>` and not `java:<name>`**, because `daukle/cmake` is the precedent that fits: it
names a buildable thing `cmake:<target>` and a runnable one `cmake:run-<target>`, and an entry
point is only ever runnable. `node:<script>` is unprefixed because a script is not specifically a
run.

**The demand for this is in SOURCE rather than in build files**, which is worth knowing before
extending it. Measured 2026-10-13 on the live tree: **9 projects declare several `main()` methods
and not one of them exposes the extras through Gradle either**, so this serves a shape the tool
left unserved rather than one it serves better. The one build file here that really declares two
entry points needs `D-53` instead, because its second one carries `System.in`, an environment value
and an `if` over the host OS.

**Exactly two keys per entry, and the omissions are deliberate.** `main` is required and `runArgs`
optional; a per-entry `classpath`, `roots`, `jdk` or `jarArgs` is refused by name. Nothing measured
asks for one, and a key added later is cheaper than a key removed.

**A project-wide `runArgs` reaches EVERY entry and the entry's own are appended after it.** Same
rule `daukle/gradle` settled on for project-wide keys: they reach every module rather than only the
unnamed one. An entry that must not see them is a second toolchain.

**An entry's `runArgs` is JVM-level, exactly like the project-wide key, and there is NO
program-argument mechanism here.** They are passed before the main class, so `-D` works and a flag
a `main` expects in `args` never arrives. **This cost a red example before it was understood**: the
first draft of `java-several-entry-points` passed `--dry-run` expecting `args`, and that is a real
JDK 21 launcher option which loads every class and then **skips `main`**, so the run exited 0 and
printed nothing. The `-cp` edge above is the same shape and the more expensive one.

**Entries do NOT narrow what is compiled.** A project naming neither `roots` nor `main` still
compiles its whole tree, which already holds every entry class, so declaring entries cannot
silently compile less than before. When narrowing IS in effect, every entry's class is appended to
it, because a narrowed build that omitted its own entry class would fail at run time with a missing
class instead of at compile time with a cause.

**`java:run` with entries and no `main` names the entry tasks rather than demanding a key.** That
is `node:run`'s answer one plugin over. With both declared, `java:run` runs `main`: it is the
declared default, so there is no ambiguity to refuse, unlike `daukle/gradle`, where two modules
declaring `main` had no tiebreak.

**`java:jar` is untouched.** An entry contributes nothing to a jar's `Main-Class`. One jar per
entry would be N artifacts, a different task, and a fat jar is served through `daukle/gradle`
(`D-114`).

**The tasks are registered from the CHUNK, and the `.toml` gate is not optional.** A daukle task
takes no arguments, so N classes need N registered tasks (`D-110`). Parsing `daukle.manifest` when
it is Lua is **fatal on every command** rather than degraded, which is the crash `daukle/cmake@1.4.0`
shipped; a Lua-manifest project keeps `java:run` and gains no entry tasks. **Proved by mutation**:
deleting the gate makes `daukle tasks` fail outright on the Lua-manifest case.

**Nothing reads `main()` out of the source tree.** `pcall` is in the sandbox's `REMOVED` list and
`daukle.read` raises, so a plugin cannot probe a path without dying on the project that lacks it.
Entries are declared, never discovered, which is why a project with eleven example classes writes
eleven blocks rather than getting a scan.

`java:sources-jar` packages the source root and, when present, the resource root, as
`<artifact>-sources.jar`. It needs no compilation and depends on nothing. **It does not meet the
argument ceiling** in "How sources are found", because `jar -C dir .` is a fixed argument count
however large the tree.

**Presence is measured by running `jar`, not by asking.** The sandbox has no directory verb, so the
plugin probes with `jar --create -C <dir> .` under `check = false` and reads the exit code. The
probe is not optional: `jar --create -C classes . -C nosuchdir .` fails the whole invocation, so an
absent resource root must be omitted rather than passed and tolerated.

## Running a project's tests

`java:test-compile` compiles `testSourceRoot`, defaulting to `src/test/java`, into `test-classes/`
beside `classes/`. They are kept apart because `java:jar` packages `-C classes .` whole and a test
class in there would ship in the artifact. `java:test` then runs the JUnit Platform console
launcher over `test-classes/`.

**A project declares nothing about the launcher and needs nothing in `testClasspath` to write a
JUnit test.** `lib/launcher.lua` pins `junit-platform-console-standalone`, which carries the
jupiter API, the jupiter engine, the vintage engine, `opentest4j` and `apiguardian` in one jar. It
is pinned here for the reason the default JDK version is: a given plugin version always runs the
same launcher. A project that wants a different JUnit puts it in `testClasspath`, where it lands
**before** the launcher on the compile classpath and wins.

Test sources are **always enumerated** and there is no `testRoots` or `testMain`. `roots` and
`main` exist because a program has entry points a human knows; a test tree's entry points are every
`@Test` in it.

**`--fail-if-no-tests` is passed always and is not configurable.** Without it the launcher exits 0
on a tree it discovered nothing in, so `java:test` would be green on a project whose tests reach
nothing. The launcher's exit codes are mapped rather than reported raw: 1 is a failing test, 2 is
nothing discovered under `testSourceRoot`.

`testArgs` appends arguments to the launcher, which is how a project reaches `--include-tag`,
`--select-class`, `--reports-dir` or `--details=tree` without this plugin modelling any of them.

## Tests

`test/cases.sh` runs every directory under `test/cases/` against a real daukle.

- a case with `expect-error.txt` must fail `daukle sync` with a message carrying that clause
- a case with `task.txt` runs `daukle <task>`. It carries exactly one of `produces.txt`, requiring
  every listed path to exist and be non-empty afterwards, or `expect-task-error.txt`, requiring the
  task to fail carrying that clause; the two are mutually exclusive and a case carrying both fails.
  Its `env.txt`, when present, holds `NAME=value` lines exported for that task only
- a case's `shipped/` replaces modules of the staged plugin, and one with `tools/` is laid out as
  this repository with its `repository/` over it, which is how the JDK table is tampered with
- a case with `not-on.txt` is skipped on the hosts it names, one `uname -sm` a line. It is for a
  JDK its vendor does not build there: Temurin has no Java 8 for arm64 macOS
- a case may add `contains.txt` beside `produces.txt`, each line a produced path and a literal that
  must appear in it. **It is for archive ENTRY NAMES**: a zip stores them uncompressed in its
  central directory, so grepping the archive finds them with no `unzip` on the runner. **Entry
  CONTENTS are deflated and are not greppable**, which is why nothing asserts on a manifest;
  measured both ways
- a case with `expected/` must sync cleanly and match every file byte for byte, and is synced twice
- a case whose `expected/` or `produces.txt` lists nothing is a failure, not a pass

**Task cases run by default on Linux only.** They provision a real JDK, and one download per CI run
is the trade. Set `DAUKLE_JAVA_E2E=1` to run them on Windows or macOS. The test cases also fetch
the 3 MB launcher, which is small enough beside the JDK's 331 MB to need no gate of its own.

**Do not use `javaw` as a broken-tool mutation on Windows.** Temurin's Windows JDK ships
`javaw.exe` beside `java.exe`, and with output redirected it runs a class identically, so the swap
proves nothing. `javac` is the tool that is present and wrong.

## Coverage this repository does not have, stated rather than implied

**The Windows `.exe` suffix is not covered by the default run.** Dropping it from `executable`
turns no case red on Linux. Running the suite with `DAUKLE_JAVA_E2E=1` on Windows is what covers it.

**The macOS `Contents/Home` path is not covered by the default run**, for the same reason and with
the same remedy.

**Most rows of the JDK table are never downloaded whole.** `jdks:verify` compares each with its
vendor; the task cases provision Java 8, 17, 21, 25 and 27. `reads-every-vendors-index` runs each
vendor's reader over pages recorded once, so a vendor that changes its pages shows in the weekly run
and not in the suite.

**A user's `compileArgs` can send output into the repository.** `javac` honours the last `-d`, so
`compileArgs = ["-d", "../../.."]` writes class files outside `build/daukle/java/`. This plugin's
"nothing is written into the repository" property is therefore a property of what the plugin itself
passes, not a boundary it enforces against the manifest. It is the user's own manifest, so this is a
sharp edge rather than a hole, and it is named here rather than left for someone to discover.

**`jarArgs` and `runArgs` have the same edge, and `runArgs` is now the expensive one.** Measured
with the JDK rather than reasoned: `jar --create --file first.jar --file second.jar` writes
`second.jar`, so the last `--file` wins exactly as the last `-d` does, and a `jarArgs` naming one
decides where the artifact lands. `java` honours the last `-cp` the same way, so
`runArgs = ["-cp", "classes"]` silently replaces the classpath this plugin built and **every
declared dependency disappears from the run**, with no error: the first class that resolved only
through a dependency fails at the point it is loaded, which may be nowhere near the start. Add to a
classpath by declaring another `[[toolchains.java.classpath]]` entry, never by passing `-cp`.

**Nothing asserts the absence of output outside the derived directory.** The task cases assert that
the expected files exist and are non-empty. A `javac` invocation that wrote to the right place AND
somewhere else would still pass every case.

**No case runs a task twice.** Every sync case is run twice to prove that applying twice equals
applying once, and task cases get no equivalent, so a task that is not idempotent would not be
caught here.

**`testArgs` reaches the launcher and a case proves it.** `passes-test-args-to-the-launcher` passes
`--details=tree` and asserts the per-test name appears, which the summary default does not print.
Dropping the `append_args` call reddens exactly that case.

**No case runs a JUnit 4 test.** The pinned launcher carries the vintage engine, so a JUnit 4 test
on the classpath is discovered, but nothing here asserts it and the plugin promises nothing about
it.

**No case has more test sources than fit in one `javac` invocation**, which is the ceiling
"How sources are found" names. Every case here is one or two files.

**Nothing asserts that a jar's manifest LACKS `Main-Class`.** A manifest is deflated, so the
`contains.txt` trick cannot read it, and no case unpacks a jar. What is asserted is that
`java:jar` SUCCEEDS with no `main`, which is what used to fail; the absence of the attribute is
`jar`'s own behaviour and is taken on trust.

**No case has a resource whose name collides with a class file path.** Two `-C` groups writing the
same entry is a real packaging hazard and this plugin neither detects nor resolves it.

**No case reads a resource from a jar through a CONSUMER.** A resource being in the archive is not
the same as a dependent project loading it, and nothing here builds that chain.

## Conventions this repository is held to

**Every message uses `error(msg, 0)`**, so Lua's `plugin.lua:<line>:` prefix is suppressed and a
message reads as daukle's. A test asserting on a message must assert on a clause, never on a token.

**The version constraint is read in exactly one function**, `version_of`. `generate` receives it as
`config.version` and a task's `run` receives it as `toolchain.version`, with
`toolchain.config.version` absent. Reading it in one place is what stops that asymmetry becoming two
behaviours.

**`.github/workflows/test.yml` pins `extra_ref: development`** because `daukle/daukle`'s `main` has
no managed mode. Remove the pin only in the change that promotes managed mode to `main`.
