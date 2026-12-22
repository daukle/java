daukle.plugin{ api = 1, uses = {},
               requires = { java = { url = "https://invalid.example/plugin.lua", sha256 = "0000000000000000000000000000000000000000000000000000000000000000" } } }

local jdks = daukle.require("java:lib/jdks")

daukle.toolchain{ name = "probe", generate = function() return {} end }

local function announce_when(name, holds)
  if holds then
    daukle.task{ name = name, run = function() end }
  end
end

local function pick(vendor, version, os_name)
  return jdks.for_host{ vendor = vendor, version = version, os = os_name or "linux", arch = "x86_64" }
end

local function problem(vendor, version, arch)
  return jdks.problem_for_host{ vendor = vendor, version = version, os = "linux", arch = arch or "x86_64" }
end

local function says(text, clause)
  return text ~= nil and string.find(text, clause, 1, true) ~= nil
end

local function platform_of(version, os_name)
  for _, row in ipairs(jdks.rows()) do
    if row.vendor == "temurin" and row.version == version then
      for _, platform in ipairs(row.platforms) do
        if platform.os == os_name then return platform end
      end
    end
  end
  return nil
end

announce_when("probe:exact-version-stays-on-its-first-build", pick("temurin", "21.0.4").build == "7")
announce_when("probe:exact-version-is-the-first-build-of-each-platform",
  pick("temurin", "21.0.4", "windows").build == "9.1")
announce_when("probe:rebuild-can-be-named", pick("temurin", "21.0.4+9.1").url == "https://example.com/21.0.4+9.1-linux.tar.gz")
announce_when("probe:feature-is-the-newest-build-still-offered",
  pick("temurin", "21").version == "21.0.4" and pick("temurin", "21").build == "9.1")
announce_when("probe:withdrawn-build-is-still-provided-and-says-so",
  pick("temurin", "21.0.5").withdrawn == true and pick("temurin", "21.0.4").withdrawn == false)
announce_when("probe:withdrawn-pin-names-its-rebuild",
  pick("temurin", "21.0.3").rebuild == "21.0.3+9.1" and pick("temurin", "21.0.5").rebuild == nil
  and pick("temurin", "21.0.4").rebuild == nil)
announce_when("probe:unknown-build-names-the-builds-there-are",
  says(problem("temurin", "21.0.4+8"), "Of java 21.0.4 it provides the builds 10, 9.1, 7"))
announce_when("probe:feature-with-nothing-left-says-it-was-withdrawn",
  says(problem("temurin", "17"), "temurin has withdrawn every linux x86_64 build of java 17. There it provides 21, 17"))
announce_when("probe:feature-with-nothing-left-names-who-has-it",
  says(problem("temurin", "17"), 'java 17 comes from zulu: set "vendor"'))
announce_when("probe:a-vendor-without-a-build-for-the-host-is-not-named",
  says(problem("temurin", "9"), "No other vendor here has java 9 for linux x86_64")
  and says(problem("temurin", "9", "aarch64"), 'java 9 comes from zulu: set "vendor"'))
announce_when("probe:missing-build-names-what-the-host-can-have",
  says(problem("zulu", "9"), "zulu provides no linux x86_64 build of java 9. There it provides 17"))
announce_when("probe:rows-name-the-rebuild-and-the-newest",
  platform_of("21.0.4+9.1", "linux").newest and platform_of("21.0.4", "windows").newest
  and platform_of("21.0.4+9.1", "windows") == nil and not platform_of("21.0.4", "linux").newest)
announce_when("probe:rows-mark-what-was-withdrawn",
  platform_of("21.0.5", "linux").withdrawn and not platform_of("21.0.4", "linux").withdrawn)
