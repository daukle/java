local versions = daukle.require("lib/versions")
local web = daukle.require("lib/web")

local INDEX = "https://sap.github.io/SapMachine/assets/data/sapmachine-releases-all.json"
local PART = 4 * 1024 * 1024
local PLATFORMS = {
  ["linux-x64"] = { "linux/x86_64", "tar.gz" },
  ["linux-aarch64"] = { "linux/aarch64", "tar.gz" },
  ["linux-x64-musl"] = { "linux-musl/x86_64", "tar.gz" },
  ["linux-aarch64-musl"] = { "linux-musl/aarch64", "tar.gz" },
  ["macos-x64"] = { "macos/x86_64", "tar.gz" },
  ["macos-aarch64"] = { "macos/aarch64", "tar.gz" },
  ["windows-x64"] = { "windows/x86_64", "zip" },
  ["windows-aarch64"] = { "windows/aarch64", "zip" },
}

local function add_release(add, name, release)
  local version = string.match(name, "^sapmachine%-([%d%.]+)$")
  if version == nil or release.ea ~= "false" then return end
  for published_platform, archives in pairs(release.assets.jdk or {}) do
    local platform = PLATFORMS[published_platform]
    local archive = platform ~= nil and archives[platform[2]] or nil
    if archive ~= nil then
      add{ java = versions.of(version), build = versions.numbers(version), platform = platform[1],
           url = archive.url, sha256 = string.match(archive.checksum, "%x+") }
    end
  end
end

return function(add)
  for _, feature in pairs(daukle.json_parse(web.text_in_parts(INDEX, PART))) do
    for _, releases in pairs(feature.updates) do
      for name, release in pairs(releases) do add_release(add, name, release) end
    end
  end
end
