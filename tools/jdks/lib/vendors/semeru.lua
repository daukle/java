local github_listing = daukle.require("lib/github")
local versions = daukle.require("lib/versions")

local PLATFORMS = {
  x64_linux = "linux/x86_64", aarch64_linux = "linux/aarch64",
  x64_mac = "macos/x86_64", aarch64_mac = "macos/aarch64",
  x64_windows = "windows/x86_64", aarch64_windows = "windows/aarch64",
}

local function repositories(web)
  local names = {}
  for _, repository in ipairs(github_listing(web, "orgs/ibmruntimes/repos")) do
    if string.match(repository.name, "^semeru%d+%-binaries$") then names[#names + 1] = repository.name end
  end
  return names
end

local function is_milestone(release)
  return release.prerelease or string.match(release.tag_name, "%-m%d+%a?$") ~= nil
end

local function platform_in(name)
  local platform = string.match(name, "^ibm%-semeru%-open%-jdk_(%w+_%l+)_.+%.tar%.gz$")
    or string.match(name, "^ibm%-semeru%-open%-jdk_(%w+_%l+)_.+%.zip$")
  return PLATFORMS[platform]
end

--- IBM's own number in an archive's name, of OpenJ9 or of the release, and the
--- part of it that tells two builds of one Java build apart.
local function own_number_in(name)
  local openj9 = string.match(name, "openj9%-([%d%.]*%d)")
  if openj9 ~= nil then return openj9, openj9 end
  local release = string.match(name, "_([%d%.]*%d)%.%a")
  return release, string.match(release, "%d+$")
end

--- The Java version and build an archive's description quotes the JDK itself
--- with, `(build 21.0.13.1+2-LTS)` or `(build 1.8.0_422-b05)`.
---
--- @implNote nothing else says it: the `21.0.13.10` in the archive's name is
--- 21.0.13.1+2, and the description's own version field calls 21.0.13.0.3+1
--- `21.0.13.0`. The first releases for a platform say `17.0.4-ea+8`.
local function stated_version(description, url)
  local output = description.full_version_output or ""
  local update, java_8_build = string.match(output, "%(build 1%.8%.0_(%d+)%-?%l*%-b(%d+)")
  if update ~= nil then return "8.0." .. update, versions.numbers(java_8_build)[1] end
  local version, build = string.match(output, "%(build ([%d%.]+)%-?%l*%+(%d+)")
  if version == nil then error(url .. " does not say which Java it is", 0) end
  return versions.of(version), build
end

local function archives_of(web)
  local archives = {}
  for _, repository in ipairs(repositories(web)) do
    for _, release in ipairs(github_listing(web, "repos/ibmruntimes/" .. repository .. "/releases")) do
      for _, asset in ipairs(is_milestone(release) and {} or release.assets) do
        local platform = platform_in(asset.name)
        if platform ~= nil then
          local own_number, own_build = own_number_in(asset.name)
          archives[#archives + 1] = { platform = platform, url = asset.browser_download_url, own_build = own_build,
                                      digest_url = asset.browser_download_url .. ".sha256.txt",
                                      written = { own_number } }
        end
      end
    end
  end
  return archives
end

return function(web, add)
  local archives, descriptions = archives_of(web), {}
  for index, archive in ipairs(archives) do descriptions[index] = archive.url .. ".json" end
  for index, text in ipairs(web.texts(descriptions)) do
    local archive = archives[index]
    local version, build = stated_version(daukle.json_parse(text), descriptions[index])
    archive.version, archive.build = version, build .. "." .. archive.own_build
    add(archive)
  end
end
