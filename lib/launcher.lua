--[[ The test launcher is infrastructure rather than a project dependency, so
     it is pinned HERE and moves only with a release of this plugin: a given
     plugin version always runs the same launcher, and a project writes nothing
     about it. Same reproducibility argument lib/jdks.lua makes for the default
     JDK version. D-79. ]]
--- @implNote two of them, because JUnit 6 needs Java 17 to run and JUnit 5
--- runs from Java 8.
local PINS = {
  { oldest_java = 17, version = "6.1.3",
    sha256 = "e62b96ac475dbcde8599ea905d088f65d90778f86e259b856a49fa5c4ea256ec" },
  { oldest_java = 8, version = "1.14.5",
    sha256 = "beab16fb1a3e7d474e5831a9d6411f31c2e6f58b3b3330e4fd6dd84a296211fb" },
}

--[[ Transcribed from the .sha256 Maven Central publishes beside the asset and
     checked once against the downloaded bytes. Never computed from a file on
     disk: core.autocrlf rewrites line endings and a digest taken from a working
     tree stops matching the published bytes. ]]

--[[ The standalone jar carries the jupiter api, the jupiter engine, the vintage
     engine, opentest4j and apiguardian, so a project that declares nothing in
     testClasspath can still write and run a JUnit 5 test. Measured: 2135
     entries, and bytecode compiled against jupiter 5.10.1 runs under it
     unchanged.

     It carries JUnit 4 and hamcrest TOO, which this note omitted until it was
     measured on 2026-10-05: org/junit/Assert.class and
     org/hamcrest/MatcherAssert.class are both in those 2135 entries, because
     the vintage engine is shaded in with its own dependencies. So a junit 4
     test compiles and runs here with an EMPTY testClasspath, and a project
     that wants to know whether its resolved test dependencies are reaching
     the compiler cannot find out with junit or hamcrest. assertj and mockito
     are not in the jar and are the honest probes. ]]
--- The launcher for a JDK, by its feature release as a number.
local function jar(feature)
  if type(feature) ~= "number" then
    error("lib/launcher.jar needs the feature release of the JDK the tests run on, such as 21", 0)
  end
  for _, pin in ipairs(PINS) do
    if feature >= pin.oldest_java then
      return {
        url = "https://repo1.maven.org/maven2/org/junit/platform/junit-platform-console-standalone/"
              .. pin.version .. "/junit-platform-console-standalone-" .. pin.version .. ".jar",
        sha256 = pin.sha256,
        as = "junit-platform-console-standalone " .. pin.version,
      }
    end
  end
  error("no JUnit launcher runs on java " .. feature, 0)
end

return { jar = jar }
