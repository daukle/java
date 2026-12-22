daukle.plugin{ api = 1, uses = {},
               requires = { java = { url = "https://invalid.example/plugin.lua", sha256 = "0000000000000000000000000000000000000000000000000000000000000000" } } }

local jdks = daukle.require("java:lib/jdks")

daukle.toolchain{ name = "probe", generate = function() return {} end }

local function announce_when(name, holds)
  if holds then
    daukle.task{ name = name, run = function() end }
  end
end

local function problem(vendor, version, os_name, arch, libc)
  return jdks.problem_for_host{ vendor = vendor, version = version, os = os_name, arch = arch, libc = libc }
end

local function says(text, clause)
  return text ~= nil and string.find(text, clause, 1, true) ~= nil
end

announce_when("probe:provided-has-no-problem", problem(nil, "17", "linux", "x86_64") == nil)
announce_when("probe:missing-feature-is-explained",
  says(problem(nil, "99", "linux", "x86_64"), "temurin provides no java 99. It provides 2")
  and says(problem(nil, "99", "linux", "x86_64"), "comes with its next one"))
announce_when("probe:missing-exact-version-names-what-exists",
  says(problem("temurin", "21.0.99", "linux", "x86_64"), "Of java 21 it provides 2")
  and says(problem("temurin", "21.0.99", "linux", "x86_64"), ", 21.0.4, "))
announce_when("probe:missing-host-build-names-the-vendors-that-have-one",
  says(problem("temurin", "17", "windows", "aarch64"), "temurin provides no windows aarch64 build of java 17")
  and says(problem("temurin", "17", "windows", "aarch64"), "microsoft"))
announce_when("probe:missing-musl-build-is-explained",
  says(problem("oracle", "21", "linux", "x86_64", "musl"), "oracle provides no linux x86_64 musl build of java 21"))
announce_when("probe:unknown-vendor-is-explained",
  says(problem("adoptium", "21", "linux", "x86_64"), 'no java vendor "adoptium". This plugin provides corretto'))

local PUBLISHED_21_0_4 = {
  ["linux/x86_64"] = "51fb4d03a4429c39d397d3a03a779077159317616550e4e71624c9843083e7b9",
  ["linux/aarch64"] = "d768eecddd7a515711659e02caef8516b7b7177fa34880a56398fd9822593a79",
  ["musl/x86_64"] = "8fa232fc9de5a861c1a6b0cbdc861d0b0a2bdbdd27da53d991802a460a7f0973",
  ["musl/aarch64"] = "849c6d5a62a1f3dc2a3d2d7be07ffda089d35b862f6160b2a288c0408c2d8be8",
}

local function picks_what_was_published()
  for host, sha256 in pairs(PUBLISHED_21_0_4) do
    local libc, arch = string.match(host, "^(%l+)/(.+)$")
    local pick = jdks.for_host{ version = "21.0.4", os = "linux", arch = arch, libc = libc == "musl" and libc or nil }
    if pick.sha256 ~= sha256 or pick.vendor ~= "temurin" or pick.version ~= "21.0.4" or pick.feature ~= 21 then
      return false
    end
  end
  return true
end

announce_when("probe:exact-version-picks-the-published-archive", picks_what_was_published())

local newest_21 = jdks.for_host{ version = "21", os = "linux", arch = "x86_64" }.version
announce_when("probe:feature-picks-its-newest-release", jdks.is_newer(newest_21, "21.0.12"))

local function libc_when_ldd_says(output)
  return jdks.libc_of("linux", function(name) return name end,
                      function() return { stdout = output, code = 1 } end)
end

announce_when("probe:musl-is-recognised", libc_when_ldd_says("\t/lib/ld-musl-x86_64.so.1 (0x7f)\n") == "musl")
announce_when("probe:glibc-is-recognised", libc_when_ldd_says("\tlibc.so.6 => /lib/libc.so.6 (0x7f)\n") == nil)
announce_when("probe:only-linux-is-asked", jdks.libc_of("windows") == nil)

local function row_of(vendor, version)
  for _, row in ipairs(jdks.rows()) do
    if row.vendor == vendor and row.version == version then return row end
  end
  return nil
end

local function has_platform(row, os_name, arch, libc)
  for _, platform in ipairs(row.platforms) do
    if platform.os == os_name and platform.arch == arch and platform.libc == libc then return true end
  end
  return false
end

local row = row_of("temurin", "21.0.4")
announce_when("probe:rows-name-feature-and-platforms",
  row ~= nil and row.feature == 21 and has_platform(row, "linux", "x86_64") and has_platform(row, "windows", "x86_64")
  and has_platform(row, "linux", "aarch64", "musl") and not has_platform(row, "windows", "aarch64"))
