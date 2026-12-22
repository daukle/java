local github_listing = daukle.require("lib/github")
local versions = daukle.require("lib/versions")

local PLATFORMS = {
  ["linux-x64_bin.tar.gz"] = "linux/x86_64", ["linux-aarch64_bin.tar.gz"] = "linux/aarch64",
  ["macos-x64_bin.tar.gz"] = "macos/x86_64", ["macos-aarch64_bin.tar.gz"] = "macos/aarch64",
  ["windows-x64_bin.zip"] = "windows/x86_64",
}

--- @implNote the releases before GraalVM named its builds after the Java
--- version are skipped by this pattern: `graalvm-ce-java17-linux-amd64-22.3.3`
--- does not say which Java 17 it is.
local ARCHIVE = "^graalvm%-community%-jdk%-([%w%.%-]-)_([%w%-]+_bin%.[%a%.]+)$"

--- The number GraalVM gives a release beside the Java version since it stopped
--- naming its releases after that alone.
local function build_of(tag)
  return string.match(tag, "^graal%-([%d%.]+)$") or ""
end

return function(web, add)
  for _, release in ipairs(github_listing(web, "repos/graalvm/graalvm-ce-builds/releases")) do
    for _, asset in ipairs(release.prerelease and {} or release.assets) do
      local name, suffix = string.match(asset.name, ARCHIVE)
      if PLATFORMS[suffix] ~= nil then
        add{ version = versions.of(string.match(name, "[%d%.]+$")), build = build_of(release.tag_name),
             written = { string.match(name, "^(%w+)%-") }, platform = PLATFORMS[suffix],
             url = asset.browser_download_url, digest_url = asset.browser_download_url .. ".sha256" }
      end
    end
  end
end
