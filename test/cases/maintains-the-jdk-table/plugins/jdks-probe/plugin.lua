daukle.plugin{ api = 1, uses = {} }

local collection = daukle.require("lib/collection")
local documents = daukle.require("lib/documents")
local homes = daukle.require("lib/homes")

daukle.toolchain{ name = "probe", generate = function() return {} end }

local function announce_when(name, holds)
  if holds then
    daukle.task{ name = name, run = function() end }
  end
end

local function archive(build, sha256)
  return { java = "21.0.4", build = build, platform = "linux/x86_64", sha256 = sha256,
           url = "https://example.com/jdk-" .. table.concat(build, "-") .. ".tar.gz", home = "jdk" }
end

local OLD, NEW = archive({ 7, 1 }, "aa"), archive({ 10, 0 }, "bb")

local function newest_build(archives)
  return collection.releases_of(archives)["21.0.4"]["linux/x86_64"]
end

announce_when("probe:newest-build-wins-in-either-order",
  newest_build({ OLD, NEW }) == NEW and newest_build({ NEW, OLD }) == NEW)

local PUBLISHED = { example = collection.releases_of({ NEW }) }

announce_when("probe:same-digest-is-no-change",
  #collection.changed_digests({ [NEW.url] = "bb" }, PUBLISHED) == 0)

local changed = collection.changed_digests({ [NEW.url] = "cc" }, PUBLISHED)
announce_when("probe:replaced-download-is-named",
  #changed == 1 and changed[1] == NEW.url .. ": committed cc, published bb")

local gone = collection.withdrawn({ [OLD.url] = "aa", [NEW.url] = "bb" }, { [NEW.url] = true })
announce_when("probe:withdrawn-download-is-named", #gone == 1 and gone[1] == OLD.url)

local ROWS = {
  { vendor = "example", feature = 21, version = "21.0.4", platforms = { { os = "linux", arch = "x86_64" } } },
  { vendor = "example", feature = 21, version = "21.0.3",
    platforms = { { os = "linux", arch = "x86_64" }, { os = "linux", arch = "aarch64", libc = "musl" } } },
}
local page = documents.list_text(ROWS, "example")

announce_when("probe:list-shows-the-newest-of-each-platform",
  string.find(page, "\n| 21 | 21.0.4 | - | - | 21.0.3 |", 1, true) ~= nil)
announce_when("probe:list-shows-every-version",
  string.find(page, "\n- 21: 21.0.4, 21.0.3\n", 1, true) ~= nil)
announce_when("probe:list-names-the-default",
  string.find(page, "\n## example (the default)\n", 1, true) ~= nil)

announce_when("probe:home-is-the-top-folder", homes.home_of({ "jdk8/", "jdk8/bin/" }) == "jdk8")
announce_when("probe:home-is-inside-a-macos-bundle",
  homes.home_of({ "jdk-21/", "jdk-21/Contents/", "jdk-21/Contents/Info.plist" }) == "jdk-21/Contents/Home")
announce_when("probe:home-is-inside-a-nested-bundle-and-not-its-links",
  homes.home_of({ "zulu21/", "zulu21/bin", "zulu21/zulu-21.jdk/" }) == "zulu21/zulu-21.jdk/Contents/Home")
announce_when("probe:no-folder-is-no-home", homes.home_of({ "readme.txt" }) == nil)

local digests, committed_homes = collection.committed{
  example = { ["21.0.4"] = { url = "https://example.com/", home = "jdk", ["linux/x86_64"] = { "a.zip", "-21", "aa" } } },
}
announce_when("probe:committed-rows-are-read-back",
  digests["https://example.com/a.zip"] == "aa" and committed_homes["https://example.com/a.zip"] == "jdk-21")
