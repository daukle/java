daukle.plugin{ api = 1, uses = { "env", "exec", "read", "tool", "write" }, env = { "GITHUB_TOKEN" },
               requires = { java = { url = "https://invalid.example/plugin.lua", sha256 = "0000000000000000000000000000000000000000000000000000000000000000" } } }

local jdks = daukle.require("java:lib/jdks")
local collection = daukle.require("lib/collection")
local documents = daukle.require("lib/documents")
local downloads = daukle.require("lib/downloads")
local homes = daukle.require("lib/homes")
local sources = daukle.require("lib/sources")
local succession = daukle.require("lib/succession")

daukle.toolchain{ name = "probe", generate = function() return {} end }

local function announce_when(name, holds)
  if holds then
    daukle.task{ name = name, run = function() end }
  end
end

local FIRST, SECOND = string.rep("a", 64), string.rep("b", 64)

local function archive(changes)
  local built = { vendor = "temurin", version = "21.0.4", build = "7", platform = "linux/x86_64", written = {},
                  url = "https://github.com/adoptium/temurin21/a.tar.gz", sha256 = FIRST, home = "jdk-21.0.4+7",
                  withdrawn = false }
  for key, value in pairs(changes or {}) do built[key] = value end
  return built
end

local function is_named(lines, clause)
  return #lines == 1 and string.find(lines[1], clause, 1, true) ~= nil
end

local COMMITTED = { archive() }

announce_when("probe:nothing-differs-from-itself", #collection.differences(COMMITTED, { archive() }) == 0)

local swaps = {
  { url = "https://github.com/adoptium/temurin21/old.tar.gz" },
  { sha256 = SECOND },
  { home = "jdk-21.0.1+12" },
  { url = "https://github.com/ibmruntimes/semeru21/a.tar.gz", sha256 = SECOND, home = "jdk" },
}
local caught = 0
for _, swap in ipairs(swaps) do
  if #collection.differences({ archive(swap) }, { archive() }) > 0 then caught = caught + 1 end
end
announce_when("probe:every-swapped-part-is-a-difference", caught == #swaps)
announce_when("probe:another-version-platform-or-vendor-is-a-difference",
  is_named(collection.differences({ archive({ version = "21.0.13.1" }) }, COMMITTED), "lists no such build")
  and is_named(collection.differences({ archive({ platform = "linux-musl/x86_64" }) }, COMMITTED), "lists no such build")
  and is_named(collection.differences({ archive({ vendor = "semeru" }) }, COMMITTED), "lists no such build"))
announce_when("probe:hiding-a-jdk-as-withdrawn-is-a-difference",
  is_named(collection.differences({ archive({ withdrawn = true }) }, COMMITTED), "but its vendor lists it"))

announce_when("probe:a-row-taken-out-is-noticed-and-a-new-java-version-is-not",
  is_named(collection.absences({ archive({ version = "21.0.5" }) }, { archive(), archive({ version = "21.0.6" }) },
                               jdks.is_newer), "temurin 21.0.4+7 linux/x86_64: not in the table"))

announce_when("probe:same-digest-is-no-change", #collection.changed_digests(COMMITTED, { archive() }) == 0)
announce_when("probe:replaced-download-is-named",
  is_named(collection.changed_digests(COMMITTED, { archive({ sha256 = SECOND }) }), "committed " .. FIRST))
announce_when("probe:other-bytes-at-a-new-address-are-named",
  is_named(collection.changed_digests(COMMITTED, { archive({ url = "https://github.com/adoptium/temurin21/b.tar.gz",
                                                              sha256 = SECOND }) }), "committed " .. FIRST))

local REBUILT = archive({ build = "9.1", url = "https://github.com/adoptium/temurin21/b.tar.gz", sha256 = SECOND })
local merged = collection.merged(COMMITTED, { REBUILT }, jdks.is_newer)
announce_when("probe:a-refresh-keeps-a-withdrawn-build-and-marks-it",
  #merged == 2 and merged[1].build == "7" and merged[1].withdrawn and COMMITTED[1].withdrawn == false)
announce_when("probe:a-refresh-adds-a-rebuild-behind-it", merged[2].build == "9.1" and not merged[2].withdrawn)
announce_when("probe:a-build-listed-again-is-no-longer-withdrawn",
  collection.merged({ archive({ withdrawn = true }) }, { archive() }, jdks.is_newer)[1].withdrawn == false)
announce_when("probe:new-builds-join-oldest-first",
  collection.merged({}, { REBUILT, archive() }, jdks.is_newer)[1].build == "7")

announce_when("probe:a-build-listed-twice-counts-once",
  #collection.distinct({ archive(), archive({ url = "https://github.com/adoptium/temurin21/b.tar.gz" }) }) == 1)

local TEN = {}
for number = 1, 10 do TEN[number] = archive({ version = "21.0." .. number }) end
announce_when("probe:a-half-empty-page-is-named",
  is_named(collection.shrunken_vendors(TEN, { table.unpack(TEN, 1, 8) }), "temurin: 8 of 10")
  and #collection.shrunken_vendors(TEN, { table.unpack(TEN, 1, 9) }) == 0)

local NEWEST = archive({ version = "21.0.5", url = "https://github.com/adoptium/temurin21/c.tar.gz" })
local BOTH = { NEWEST, archive() }
local shrunk = collection.merged(BOTH, { archive() }, jdks.is_newer)
local retreats = succession.moves(BOTH, shrunk, jdks.is_newer)

announce_when("probe:a-refresh-names-what-it-marks",
  is_named(collection.newly_withdrawn(BOTH, shrunk), "temurin 21.0.5+7 linux/x86_64")
  and #collection.newly_withdrawn(shrunk, shrunk) == 0)
announce_when("probe:a-vanished-newest-release-is-a-retreat",
  is_named(succession.move_lines(succession.retreats(retreats, "")), "temurin 21: 21.0.5 to 21.0.4 (linux/x86_64)"))
announce_when("probe:a-retreat-can-be-accepted-by-name-alone",
  #succession.retreats(retreats, "zulu 21.0.5,temurin 21.0.5") == 0
  and #succession.retreats(retreats, "temurin 21.0.4") == 1 and #succession.retreats(retreats, "temurin 21") == 1)
announce_when("probe:a-feature-with-nothing-left-is-a-retreat",
  is_named(succession.move_lines(succession.retreats(
    succession.moves(COMMITTED, { archive({ withdrawn = true }) }, jdks.is_newer), "")), "21.0.4 to nothing"))

local forward = succession.moves(COMMITTED, BOTH, jdks.is_newer)
announce_when("probe:a-move-forward-is-listed-and-allowed",
  is_named(succession.move_lines(forward), "temurin 21: 21.0.4 to 21.0.5 (linux/x86_64)")
  and #succession.retreats(forward, "") == 0)

announce_when("probe:a-new-listed-build-behind-may-follow",
  #succession.breaches(COMMITTED, { NEWEST, archive(), REBUILT }, jdks.is_newer) == 0)
local OLDER_BUILD = archive({ version = "21.0.5", build = "6" })
announce_when("probe:a-listed-build-of-a-new-version-may-not-be-left-out",
  is_named(succession.omissions(COMMITTED, BOTH, { OLDER_BUILD, NEWEST, archive() }, jdks.is_newer),
           "temurin 21.0.5+6 linux/x86_64: its vendor lists it, and the table leaves it out"))
announce_when("probe:a-version-nobody-touched-is-not-asked-for",
  #succession.omissions(COMMITTED, COMMITTED, { OLDER_BUILD, archive() }, jdks.is_newer) == 0
  and #succession.omissions(COMMITTED, BOTH, BOTH, jdks.is_newer) == 0)
announce_when("probe:a-mark-may-follow",
  #succession.breaches(COMMITTED, { archive({ withdrawn = true }) }, jdks.is_newer) == 0)
announce_when("probe:a-changed-part-may-not-follow",
  is_named(succession.breaches(COMMITTED, { archive({ sha256 = SECOND }) }, jdks.is_newer), "has another sha256")
  and is_named(succession.breaches(COMMITTED, { archive({ home = "jdk" }) }, jdks.is_newer), "has another folder"))
announce_when("probe:new-marked-and-moved-rows-are-compared-with-the-vendors",
  #succession.changed(BOTH, { NEWEST, archive({ withdrawn = true }), REBUILT }) == 2
  and #succession.changed(COMMITTED, { archive({ url = "https://github.com/adoptium/temurin21/d.tar.gz" }) }) == 1
  and #succession.changed(BOTH, BOTH) == 0)

local newer = collection.newer_versions(COMMITTED, { archive({ version = "21.0.3" }), archive({ version = "21.0.5" }),
                                                     archive({ version = "22.0.0" }), REBUILT }, jdks.is_newer)
announce_when("probe:newer-java-versions-are-named", table.concat(newer, ", ") == "temurin 21.0.5, temurin 22.0.0")

local function refused(part, value)
  return sources.row_problem(archive({ [part] = value })) ~= nil
end

announce_when("probe:sound-row-is-accepted", sources.row_problem(archive()) == nil)
announce_when("probe:address-outside-the-vendors-place-is-refused",
  refused("url", "https://attacker.example/adoptium/temurin21/a.tar.gz")
  and refused("url", "https://github.com/adoptium/temurin21/../../attacker/a.tar.gz")
  and refused("url", "http://github.com/adoptium/temurin21/a.tar.gz"))
announce_when("probe:text-that-is-not-plain-data-is-refused",
  refused("url", 'https://github.com/adoptium/temurin21/"..os.exit().."') and refused("home", 'jdk"..x.."')
  and refused("home", "../jdk") and refused("version", '21.0.4"') and refused("build", "7\n")
  and refused("written", { "a b" }) and refused("sha256", "abc") and refused("platform", "linux/x86"))

local function round_trip(archives)
  local vendors = documents.table_of(archives)
  local lines = {}
  for _, line in ipairs(vendors.temurin.releases) do lines[#lines + 1] = string.match(line, "^[^|]+") end
  return table.concat(lines, ", "), vendors.temurin.templates
end

local names, templates = round_trip({
  archive({ url = "https://github.com/adoptium/temurin21-binaries/jdk-21.0.4%2B7/x64_21.0.4_7.tar.gz" }),
  archive({ version = "21.0.5", build = "11", home = "jdk-21.0.5+11",
            url = "https://github.com/adoptium/temurin21-binaries/jdk-21.0.5%2B11/x64_21.0.5_11.tar.gz" }),
  archive({ version = "21.0.4", build = "3", home = "jdk-21.0.4+3",
            url = "https://github.com/adoptium/temurin21-binaries/jdk-21.0.4%2B3/x64_21.0.4_3.tar.gz" }),
})
announce_when("probe:releases-of-one-shape-share-a-template",
  #templates == 1 and templates[1] == "linux/x86_64 https://github.com/adoptium/temurin{f}-binaries/jdk-{v}%2B{b}/x64_{v}_{b}.tar.gz jdk-{v}+{b}")
announce_when("probe:builds-keep-the-order-they-came-in", names == "21.0.5+11, 21.0.4+7, 21.0.4+3")

local function every_archive_can_be_had()
  for _, held in ipairs(jdks.archives()) do
    local system, arch = string.match(held.platform, "^(.+)/(.+)$")
    local pick = jdks.for_host{ vendor = held.vendor, os = string.match(system, "^%l+"), arch = arch,
                                version = held.version .. (held.build ~= "" and "+" .. held.build or ""),
                                libc = string.match(system, "musl") }
    if pick.url ~= held.url or pick.sha256 ~= held.sha256 or pick.home ~= held.home then return false end
  end
  return true
end

local function every_feature_is_its_newest_build()
  local newest = {}
  for _, held in ipairs(jdks.archives()) do
    local key = held.vendor .. " " .. string.match(held.version, "^%d+") .. " " .. held.platform
    local best = newest[key]
    if not held.withdrawn and (best == nil or jdks.is_newer(held.version, best.version)
       or held.version == best.version and jdks.is_newer(held.build, best.build)) then
      newest[key] = held
    end
  end
  for key, held in pairs(newest) do
    local vendor, feature, system, arch = string.match(key, "^(%l+) (%d+) (.+)/(.+)$")
    local pick = jdks.for_host{ vendor = vendor, version = feature, os = string.match(system, "^%l+"), arch = arch,
                                libc = string.match(system, "musl") }
    if pick.url ~= held.url then return false end
  end
  return true
end

announce_when("probe:every-archive-of-the-table-can-be-had-by-name", every_archive_can_be_had())
announce_when("probe:every-feature-release-is-its-newest-build", every_feature_is_its_newest_build())

announce_when("probe:home-is-the-top-folder", homes.home_of({ "jdk8/", "jdk8/bin/" }) == "jdk8")
announce_when("probe:home-is-inside-a-macos-bundle",
  homes.home_of({ "jdk-21/", "jdk-21/Contents/", "jdk-21/Contents/Info.plist" }) == "jdk-21/Contents/Home")
announce_when("probe:home-is-inside-a-nested-bundle-and-not-its-links",
  homes.home_of({ "zulu21/", "zulu21/bin", "zulu21/zulu-21.jdk/" }) == "zulu21/zulu-21.jdk/Contents/Home")
announce_when("probe:no-folder-is-no-home", homes.home_of({ "readme.txt" }) == nil)

announce_when("probe:githubs-limit-is-explained",
  string.find(downloads.failure_of("https://api.github.com/orgs/corretto/repos", "403"), "set GITHUB_TOKEN", 1, true) ~= nil
  and string.find(downloads.failure_of("https://cdn.azul.com/a", "403"), "GITHUB_TOKEN", 1, true) == nil)
