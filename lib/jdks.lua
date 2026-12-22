--- Which JDK archive a request gets. Nothing here is written by hand:
--- `daukle jdks:refresh --resolve` writes the table from the vendors' own
--- release indexes, and daukle/jdks/supported.md lists what it holds.
---
--- @implNote one table module for every vendor, because daukle loads at most
--- 64 modules for a plugin and all it requires, and daukle/gradle, which
--- requires this module, stands at 62.
local RELEASES = daukle.require("daukle/jdks/releases")

--- Temurin, which ships every platform but Java 8 on arm64 macOS and most
--- arm64 Windows builds. Changing it is a breaking change for every project
--- that names no vendor.
local DEFAULT_VENDOR = "temurin"

local function numbers_of(version)
  local numbers = {}
  for number in string.gmatch(version, "%d+") do numbers[#numbers + 1] = tonumber(number) end
  return numbers
end

local function is_newer(left, right)
  local left_numbers, right_numbers = numbers_of(left), numbers_of(right)
  for index = 1, math.max(#left_numbers, #right_numbers) do
    local left_number, right_number = left_numbers[index] or 0, right_numbers[index] or 0
    if left_number ~= right_number then return left_number > right_number end
  end
  return false
end

local function feature_of(version)
  return string.match(version, "^%d+")
end

local function sorted_keys(set, order)
  local keys = {}
  for key in pairs(set) do keys[#keys + 1] = key end
  table.sort(keys, order)
  return keys
end

local function provided_vendors()
  return sorted_keys(RELEASES)
end

local function features_of(vendor)
  local features = {}
  for version in pairs(RELEASES[vendor]) do features[feature_of(version)] = true end
  return sorted_keys(features, is_newer)
end

--- The releases of a vendor a request's version names, newest first: every
--- one of a feature for `21`, the one release for `21.0.4`.
local function named_releases(vendor, version)
  local is_feature = version == feature_of(version)
  local named = {}
  for release in pairs(RELEASES[vendor]) do
    if release == version or (is_feature and feature_of(release) == version) then named[release] = true end
  end
  return sorted_keys(named, is_newer)
end

local function platform_of(request)
  local system = request.libc == "musl" and request.os .. "-musl" or request.os
  return system .. "/" .. request.arch
end

--- The newest release a request names that its host has a build of.
local function release_for(vendor, request)
  local platform = platform_of(request)
  for _, release in ipairs(named_releases(vendor, request.version)) do
    if RELEASES[vendor][release][platform] ~= nil then return release end
  end
  return nil
end

--- " <what> comes from a and b: set "vendor" to one of them", or nothing when
--- no vendor is left to name.
local function other_vendors(vendor, what, provides)
  local others = {}
  for _, other in ipairs(provided_vendors()) do
    if other ~= vendor and provides(other) then others[#others + 1] = other end
  end
  if #others == 0 then return "" end
  return string.format('. %s comes from %s: set "vendor"', what, table.concat(others, ", "))
end

local function missing_release_problem(vendor, version)
  local feature = feature_of(version)
  local same_feature = named_releases(vendor, feature)
  local provided = #same_feature == 0 and "It provides " .. table.concat(features_of(vendor), ", ")
    or "Of java " .. feature .. " it provides " .. table.concat(same_feature, ", ")
  return string.format("%s provides no java %s. %s%s. A release published after this version of the"
                       .. " plugin comes with its next one", vendor, version, provided,
                       other_vendors(vendor, "java " .. version, function(other)
                         return #named_releases(other, version) > 0
                       end))
end

local function missing_build_problem(vendor, request)
  local host = request.os .. " " .. request.arch .. (request.libc == "musl" and " musl" or "")
  return string.format("%s provides no %s build of java %s%s", vendor, host, request.version,
                       other_vendors(vendor, "One", function(other)
                         return release_for(other, request) ~= nil
                       end))
end

--- Why no JDK can be provided for the request, or nil when one can.
---
--- @implNote exists because the plugin sandbox has no pcall, so a dependent
--- plugin cannot ask `for_host` and survive the raise. `for_host` raises
--- exactly this, so the two cannot drift.
--- @return string|nil
local function problem_for_host(request)
  local vendor = request.vendor or DEFAULT_VENDOR
  if RELEASES[vendor] == nil then
    return string.format('no java vendor "%s". This plugin provides %s', vendor,
                         table.concat(provided_vendors(), ", "))
  end
  if #named_releases(vendor, request.version) == 0 then
    return missing_release_problem(vendor, request.version)
  end
  if release_for(vendor, request) == nil then return missing_build_problem(vendor, request) end
  return nil
end

--- The archive for `{ os, arch, version }` and, optionally, `vendor` and
--- `libc = "musl"`: its `url`, its `sha256`, the JDK's `home` inside it, and
--- the `vendor`, exact `version` and numeric `feature` release it is.
local function for_host(request)
  local problem = problem_for_host(request)
  if problem ~= nil then error(problem, 0) end

  local vendor = request.vendor or DEFAULT_VENDOR
  local version = release_for(vendor, request)
  local release = RELEASES[vendor][version]
  local url_end, home_end, sha256 = table.unpack(release[platform_of(request)])
  return { url = release.url .. url_end, sha256 = sha256, home = release.home .. home_end,
           vendor = vendor, version = version, feature = tonumber(feature_of(version)) }
end

--- "musl" on a Linux host whose C library is musl, or nil.
---
--- @implNote core tells a plugin the system and not its C library, and a glibc
--- JDK does not start on musl. The verbs are the caller's, because a module
--- required across a plugin boundary has none. `ldd` names the loader of any
--- program; asking a shell instead fails on Alpine, whose shell is BusyBox under
--- a link that daukle.tool resolves.
local function libc_of(host_os, tool, exec)
  if host_os ~= "linux" then return nil end
  local answer = exec(tool("ldd"), { "/bin/sh" }, { capture = true, check = false })
  return string.find(answer.stdout, "musl", 1, true) ~= nil and "musl" or nil
end

local function platforms_of(release)
  local platforms = {}
  for _, key in ipairs(sorted_keys(release)) do
    local system, arch = string.match(key, "^([%l%-]+)/([%w_]+)$")
    if system ~= nil then
      local os_name = string.match(system, "^%l+")
      platforms[#platforms + 1] = { os = os_name, arch = arch, libc = os_name ~= system and "musl" or nil }
    end
  end
  return platforms
end

--- What is supported, one row for each exact version of each vendor, newest
--- first: `{ vendor, feature, version, platforms }`, a platform being
--- `{ os, arch }`, with `libc = "musl"` for a musl build. Of the committed
--- table, unless given another in its shape.
local function rows(releases)
  releases = releases or RELEASES
  local listed = {}
  for _, vendor in ipairs(sorted_keys(releases)) do
    for _, version in ipairs(sorted_keys(releases[vendor], is_newer)) do
      listed[#listed + 1] = { vendor = vendor, feature = tonumber(feature_of(version)), version = version,
                              platforms = platforms_of(releases[vendor][version]) }
    end
  end
  return listed
end

return {
  rows = rows,
  for_host = for_host,
  problem_for_host = problem_for_host,
  libc_of = libc_of,
  releases = RELEASES,
  is_newer = is_newer,
  default_vendor = DEFAULT_VENDOR,
}
