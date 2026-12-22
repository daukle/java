local versions = daukle.require("lib/versions")
local web = daukle.require("lib/web")

local RELEASES_PER_PAGE = 25
local PLATFORMS = {
  x64_linux = "linux/x86_64", aarch64_linux = "linux/aarch64",
  x64_mac = "macos/x86_64", aarch64_mac = "macos/aarch64",
  x64_windows = "windows/x86_64", aarch64_windows = "windows/aarch64",
}

--- The version part of an archive's name as a Java version and a build:
--- `21.0.4_7_openj9-0.46.1`, `8u422b05_openj9-0.46.1` or `21.0.13.10`, whose
--- last number is Semeru's own.
local function parsed_version(text)
  local update, rest = string.match(text, "^8u(%d+)(b.+)$")
  if update ~= nil then return "8.0." .. update, versions.numbers(rest) end
  local version, build = string.match(text, "^([%d%.]+)_(.+)$")
  if version ~= nil then return versions.of(version), versions.numbers(build) end
  local numbers = versions.numbers(text)
  return versions.normalized({ table.unpack(numbers, 1, 3) }), { numbers[4] }
end

local function repositories()
  local names = {}
  for _, repository in ipairs(web.github_listing("orgs/ibmruntimes/repos")) do
    if string.match(repository.name, "^semeru%d+%-binaries$") then names[#names + 1] = repository.name end
  end
  return names
end

local function is_milestone(release)
  return release.prerelease or string.match(release.tag_name, "%-m%d+%a?$") ~= nil
end

local function add_asset(add, asset)
  local platform, version = string.match(asset.name, "^ibm%-semeru%-open%-jdk_(%w+_%l+)_(.+)%.tar%.gz$")
  if platform == nil then
    platform, version = string.match(asset.name, "^ibm%-semeru%-open%-jdk_(%w+_%l+)_(.+)%.zip$")
  end
  if PLATFORMS[platform] == nil then return end
  local java, build = parsed_version(version)
  add{ java = java, build = build, platform = PLATFORMS[platform], url = asset.browser_download_url,
       digest_url = asset.browser_download_url .. ".sha256.txt" }
end

return function(add)
  for _, repository in ipairs(repositories()) do
    local listing = "repos/ibmruntimes/" .. repository .. "/releases"
    for _, release in ipairs(web.github_listing(listing, RELEASES_PER_PAGE)) do
      if not is_milestone(release) then
        for _, asset in ipairs(release.assets) do add_asset(add, asset) end
      end
    end
  end
end
