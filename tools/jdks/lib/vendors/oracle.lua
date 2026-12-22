local versions = daukle.require("lib/versions")
local web = daukle.require("lib/web")

local ARCHIVE_PAGE = "https://www.oracle.com/java/technologies/javase/jdk%d-archive-downloads.html"
local FIRST_FREELY_LICENSED = 17
local PLATFORMS = {
  ["linux-x64_bin.tar.gz"] = "linux/x86_64", ["linux-aarch64_bin.tar.gz"] = "linux/aarch64",
  ["macos-x64_bin.tar.gz"] = "macos/x86_64", ["macos-aarch64_bin.tar.gz"] = "macos/aarch64",
  ["windows-x64_bin.zip"] = "windows/x86_64",
}

--- Listed with a digest file that answers 404, so there is nothing to pin.
local WITHOUT_DIGEST = {
  ["https://download.oracle.com/java/18/archive/jdk-18.0.1_linux-aarch64_bin.tar.gz"] = true,
}

--- @implNote read from Oracle's own download page, because the archive page of
--- a feature that does not exist answers 404 and fails the run.
local function newest_feature()
  local newest = FIRST_FREELY_LICENSED
  local page = web.text("https://www.oracle.com/java/technologies/downloads/")
  for feature in string.gmatch(page, "https://download%.oracle%.com/java/(%d+)/latest/") do
    newest = math.max(newest, math.tointeger(tonumber(feature)))
  end
  return newest
end

return function(add)
  local seen = {}
  for feature = FIRST_FREELY_LICENSED, newest_feature() do
    for url, version, suffix in string.gmatch(web.text(string.format(ARCHIVE_PAGE, feature)),
        "(https://download%.oracle%.com/java/%d+/archive/jdk%-([%d%.]+)_([%w%-]+_bin%.[%a%.]+))") do
      local platform = PLATFORMS[suffix]
      if platform ~= nil and not seen[url] and not WITHOUT_DIGEST[url] then
        seen[url] = true
        add{ java = versions.of(version), build = { 0 }, platform = platform, url = url,
             digest_url = url .. ".sha256" }
      end
    end
  end
end
