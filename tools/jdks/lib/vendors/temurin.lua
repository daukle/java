local versions = daukle.require("lib/versions")

local API = "https://api.adoptium.net/v3/"
local PLATFORMS = { ["linux"] = "linux", ["alpine-linux"] = "linux-musl", ["mac"] = "macos", ["windows"] = "windows" }
local ARCHITECTURES = { x64 = "x86_64", aarch64 = "aarch64" }

local function page_of(web, feature, order, page)
  return daukle.json_parse(web.text(API .. "assets/feature_releases/" .. feature .. "/ga?image_type=jdk&vendor=eclipse"
                                    .. "&heap_size=normal&jvm_impl=hotspot&page_size=20&sort_order=" .. order
                                    .. "&page=" .. page))
end

--- Every release of a feature, newest first.
---
--- @implNote a page past the end answers 404, which fails the whole run, so
--- the oldest release is asked for first and paging stops where it appears.
local function releases_of(web, feature)
  local oldest = page_of(web, feature, "ASC", 0)[1].release_name
  local releases = {}
  local page = 0
  while true do
    for _, release in ipairs(page_of(web, feature, "DESC", page)) do
      releases[#releases + 1] = release
      if release.release_name == oldest then return releases end
    end
    page = page + 1
  end
end

--- `jdk-21.0.13.1+2` and `jdk8u422-b05` as a Java version and a build.
local function parsed_name(name)
  local update, build = string.match(name, "^jdk8u(%d+)%-b([%d%.]+)$")
  if update ~= nil then return "8.0." .. update, versions.joined(versions.numbers(build)) end
  local version, modern_build = string.match(name, "^jdk%-([%d%.]+)%+([%d%.]+)$")
  if version == nil then error("Adoptium names a release this cannot read: " .. name, 0) end
  return versions.of(version), modern_build
end

return function(web, add)
  for _, feature in ipairs(daukle.json_parse(web.text(API .. "info/available_releases")).available_releases) do
    for _, release in ipairs(releases_of(web, math.tointeger(feature))) do
      local java, build = parsed_name(release.release_name)
      for _, binary in ipairs(release.binaries) do
        local system, architecture = PLATFORMS[binary.os], ARCHITECTURES[binary.architecture]
        if system ~= nil and architecture ~= nil then
          add{ version = java, build = build, platform = system .. "/" .. architecture,
               url = binary.package.link, sha256 = binary.package.checksum }
        end
      end
    end
  end
end
