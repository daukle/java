--- Which JDK archive a request gets. Nothing here is written by hand:
--- `daukle jdks:refresh --resolve` writes the table from the vendors' own
--- release indexes, and daukle/jdks/supported.md lists what it holds.
---
--- @implNote one table module for every vendor, because daukle loads at most
--- 64 modules for a plugin and all it requires, and daukle/gradle, which
--- requires this module, stands at 62.
local RELEASES = daukle.require("lib/jdk_releases")

--- Temurin, which ships every platform but Java 8 on arm64 macOS and most
--- arm64 Windows builds. Changing it is a breaking change for every project
--- that names no vendor.
local DEFAULT_VENDOR = "temurin"

local function numbers_of(version)
  local numbers = {}
  for number in string.gmatch(version, "%d+") do numbers[#numbers + 1] = tonumber(number) end
  return numbers
end

--- Whether a version, or a build, comes after another.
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

--- What the table writes in braces for the parts of an address that change
--- from one release to the next, the ones to prefer first. `written` is what
--- the vendor's address holds that neither the version nor the build says.
local function placeholders(version, build, written)
  local numbers = numbers_of(version)
  local list = {
    { name = "v", text = version },
    { name = "t", text = table.concat({ numbers[1], numbers[2], numbers[3] }, ".") },
    { name = "f", text = tostring(numbers[1]) },
    { name = "b", text = build },
    { name = "p", text = string.match(build, "^%d%f[%D]") and "0" .. build or build },
    { name = "u", text = tostring(numbers[3]) },
  }
  for index, text in ipairs(written) do list[#list + 1] = { name = tostring(index), text = text } end
  return list
end

local function expanded(template, release)
  local texts = {}
  for _, placeholder in ipairs(placeholders(release.version, release.build, release.written)) do
    texts[placeholder.name] = placeholder.text
  end
  return (string.gsub(template, "{(%w+)}", texts))
end

--- One line of the table: `<version>+<build> <written>...`, then for each
--- archive `|<template> <sha256>`, with a `!` behind the template once the
--- vendor has withdrawn it.
local function release_of(templates, line)
  local head = {}
  for word in string.gmatch(string.match(line, "^[^|]+"), "%S+") do head[#head + 1] = word end
  local version, build = string.match(head[1], "^([%d.]+)%+?([%d.]*)$")
  local release = { version = version, build = build, written = { table.unpack(head, 2) }, platforms = {},
                    archives = {} }
  for index, mark, sha256 in string.gmatch(line, "|(%d+)(!?) (%x+)") do
    local platform, url, home = string.match(templates[tonumber(index)], "^(%S+) (%S+) (%S+)$")
    release.platforms[#release.platforms + 1] = platform
    release.archives[platform] = { url = url, home = home, sha256 = sha256, withdrawn = mark == "!" }
  end
  return release
end

--- The table, with what was read and looked up in it so far.
local function catalogue_of(vendors)
  return { vendors = vendors, read = {}, named = {} }
end

local SHIPPED = catalogue_of(RELEASES)

--- A vendor's releases, in the table's order: newest version first, and the
--- builds of one version in the order they came to the table.
local function releases_of(catalogue, vendor)
  if catalogue.read[vendor] == nil then
    local releases = {}
    for index, line in ipairs(catalogue.vendors[vendor].releases) do
      releases[index] = release_of(catalogue.vendors[vendor].templates, line)
    end
    catalogue.read[vendor] = releases
  end
  return catalogue.read[vendor]
end

local function provided_vendors(catalogue)
  return sorted_keys(catalogue.vendors)
end

local function find_named(releases, name)
  local version, build = string.match(name, "^([%d.]+)%+?([%d.]*)$")
  local is_feature = name == feature_of(name)
  local named = {}
  for _, release in ipairs(releases) do
    local is_named = is_feature and feature_of(release.version) == name
      or release.version == version and (build == "" or release.build == build)
    if is_named then named[#named + 1] = release end
  end
  return named
end

--- Every release of a vendor that `21`, `21.0.4` or `21.0.4+7` names.
local function named_releases(catalogue, vendor, name)
  local key = vendor .. " " .. name
  catalogue.named[key] = catalogue.named[key] or find_named(releases_of(catalogue, vendor), name)
  return catalogue.named[key]
end

local function platform_of(request)
  local system = request.libc == "musl" and request.os .. "-musl" or request.os
  return system .. "/" .. request.arch
end

--- The newest of some releases that the vendor still offers for a platform.
local function newest_release(releases, platform)
  local newest = nil
  for _, release in ipairs(releases) do
    local archive = release.archives[platform]
    if archive ~= nil and not archive.withdrawn then
      if newest == nil or is_newer(release.version, newest.version)
         or release.version == newest.version and is_newer(release.build, newest.build) then
        newest = release
      end
    end
  end
  return newest
end

local function first_release(releases, platform)
  for _, release in ipairs(releases) do
    if release.archives[platform] ~= nil then return release end
  end
  return nil
end

--- The release a request gets, or nil. A feature release is its newest build
--- that the vendor still offers. An exact version is a fixed pin: the build
--- that came to the table first, whatever was rebuilt or withdrawn since.
local function release_for(catalogue, vendor, request)
  local named = named_releases(catalogue, vendor, request.version)
  local pick = request.version == feature_of(request.version) and newest_release or first_release
  return pick(named, platform_of(request))
end

--- The newest build of a withdrawn release's own version that the vendor still
--- offers, as a project writes it.
local function rebuild_of(catalogue, vendor, release, platform)
  if not release.archives[platform].withdrawn then return nil end
  local rebuild = newest_release(named_releases(catalogue, vendor, release.version), platform)
  return rebuild ~= nil and rebuild.version .. "+" .. rebuild.build or nil
end

--- What a project writes to get exactly this release on a platform.
local function name_of(catalogue, vendor, release, platform)
  local pinned = first_release(named_releases(catalogue, vendor, release.version), platform)
  if pinned == release then return release.version end
  return release.version .. "+" .. release.build
end

local function distinct(releases, value_of)
  local values = {}
  for _, release in ipairs(releases) do values[value_of(release)] = true end
  return table.concat(sorted_keys(values, is_newer), ", ")
end

local function host_of(request)
  return request.os .. " " .. request.arch .. (request.libc == "musl" and " musl" or "")
end

local function other_vendors(catalogue, vendor, request, what)
  local others = {}
  for _, other in ipairs(provided_vendors(catalogue)) do
    if other ~= vendor and release_for(catalogue, other, request) ~= nil then others[#others + 1] = other end
  end
  if #others == 0 then return ". No other vendor here has " .. what .. " for " .. host_of(request) end
  return string.format('. %s comes from %s: set "vendor"', what, table.concat(others, ", "))
end

local function features_in(releases)
  return distinct(releases, function(release) return feature_of(release.version) end)
end

--- What a vendor has that comes closest to a version it has not.
local function closest_to(catalogue, vendor, version)
  local exact, feature = string.match(version, "^[%d.]+"), feature_of(version)
  local builds = version ~= exact and named_releases(catalogue, vendor, exact) or {}
  if #builds > 0 then
    return "Of java " .. exact .. " it provides the builds "
      .. distinct(builds, function(release) return release.build end)
  end
  local same_feature = named_releases(catalogue, vendor, feature)
  if #same_feature == 0 then return "It provides " .. features_in(releases_of(catalogue, vendor)) end
  return "Of java " .. feature .. " it provides "
    .. distinct(same_feature, function(release) return release.version end)
end

local function missing_release_problem(catalogue, vendor, request)
  return string.format("%s provides no java %s. %s%s. A release published after this version of the"
                       .. " plugin comes with its next one", vendor, request.version,
                       closest_to(catalogue, vendor, request.version),
                       other_vendors(catalogue, vendor, request, "java " .. request.version))
end

local function missing_build_problem(catalogue, vendor, request)
  local platform = platform_of(request)
  local built, withdrawn = {}, false
  for _, release in ipairs(releases_of(catalogue, vendor)) do
    if release.archives[platform] ~= nil then built[#built + 1] = release end
  end
  for _, release in ipairs(named_releases(catalogue, vendor, request.version)) do
    withdrawn = withdrawn or release.archives[platform] ~= nil
  end
  local reason = withdrawn and string.format("%s has withdrawn every %s build of java %s", vendor, host_of(request),
                                             request.version)
    or string.format("%s provides no %s build of java %s", vendor, host_of(request), request.version)
  local provided = #built == 0 and ", nor of any other"
    or ". There it provides " .. features_in(built)
  return reason .. provided .. other_vendors(catalogue, vendor, request, "java " .. request.version)
end

local function problem_in(catalogue, request)
  local vendor = request.vendor or DEFAULT_VENDOR
  if catalogue.vendors[vendor] == nil then
    return string.format('no java vendor "%s". This plugin provides %s', vendor,
                         table.concat(provided_vendors(catalogue), ", "))
  end
  if #named_releases(catalogue, vendor, request.version) == 0 then
    return missing_release_problem(catalogue, vendor, request)
  end
  if release_for(catalogue, vendor, request) == nil then return missing_build_problem(catalogue, vendor, request) end
  return nil
end

local function archive_in(catalogue, request)
  local problem = problem_in(catalogue, request)
  if problem ~= nil then error(problem, 0) end

  local vendor = request.vendor or DEFAULT_VENDOR
  local release = release_for(catalogue, vendor, request)
  local archive = release.archives[platform_of(request)]
  return { url = expanded(archive.url, release), sha256 = archive.sha256, home = expanded(archive.home, release),
           vendor = vendor, version = release.version, build = release.build, withdrawn = archive.withdrawn,
           rebuild = rebuild_of(catalogue, vendor, release, platform_of(request)),
           feature = tonumber(feature_of(release.version)) }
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

local function host_platform(catalogue, vendor, release, platform)
  local system, arch = string.match(platform, "^([%l%-]+)/([%w_]+)$")
  local os_name = string.match(system, "^%l+")
  local newest = newest_release(named_releases(catalogue, vendor, feature_of(release.version)), platform)
  return { os = os_name, arch = arch, libc = os_name ~= system and "musl" or nil,
           withdrawn = release.archives[platform].withdrawn or nil, newest = newest == release or nil }
end

--- What is supported, newest first: one row for everything a project can
--- write as an exact version of a vendor, `{ vendor, feature, version,
--- platforms }`. A platform is `{ os, arch }`, with `libc = "musl"` for a musl
--- build, `newest = true` where the feature release alone gets this row, and
--- `withdrawn = true` where the vendor no longer offers it. Of the table this
--- plugin ships, unless given another in its shape.
local function rows(vendors)
  local catalogue = vendors ~= nil and catalogue_of(vendors) or SHIPPED
  local listed = {}
  for _, vendor in ipairs(provided_vendors(catalogue)) do
    local by_name = {}
    for _, release in ipairs(releases_of(catalogue, vendor)) do
      for _, platform in ipairs(release.platforms) do
        local name = name_of(catalogue, vendor, release, platform)
        if by_name[name] == nil then
          by_name[name] = { vendor = vendor, feature = tonumber(feature_of(name)), version = name, platforms = {} }
          listed[#listed + 1] = by_name[name]
        end
        table.insert(by_name[name].platforms, host_platform(catalogue, vendor, release, platform))
      end
    end
  end
  return listed
end

--- Every archive of the table in full and in the table's order, for the tasks
--- that maintain it. Of the shipped table, unless given another in its shape.
local function archives(vendors)
  local catalogue, listed = vendors ~= nil and catalogue_of(vendors) or SHIPPED, {}
  for _, vendor in ipairs(provided_vendors(catalogue)) do
    for _, release in ipairs(releases_of(catalogue, vendor)) do
      for _, platform in ipairs(release.platforms) do
        local archive = release.archives[platform]
        listed[#listed + 1] = { vendor = vendor, version = release.version, build = release.build,
                                written = release.written, platform = platform, sha256 = archive.sha256,
                                url = expanded(archive.url, release), home = expanded(archive.home, release),
                                withdrawn = archive.withdrawn }
      end
    end
  end
  return listed
end

--- Why no JDK can be provided for the request, or nil when one can.
---
--- @implNote exists because the plugin sandbox has no pcall, so a dependent
--- plugin cannot ask `for_host` and survive the raise. `for_host` raises
--- exactly this, so the two cannot drift.
--- @return string|nil
local function problem_for_host(request)
  return problem_in(SHIPPED, request)
end

--- The archive for `{ os, arch, version }` and, optionally, `vendor` and
--- `libc = "musl"`: its `url`, its `sha256`, the JDK's `home` inside it, the
--- `vendor`, exact `version`, `build` and numeric `feature` release it is,
--- whether the vendor has `withdrawn` it, and the `rebuild` to name instead.
local function for_host(request)
  return archive_in(SHIPPED, request)
end

return {
  rows = rows,
  archives = archives,
  placeholders = placeholders,
  for_host = for_host,
  problem_for_host = problem_for_host,
  libc_of = libc_of,
  is_newer = is_newer,
  default_vendor = DEFAULT_VENDOR,
}
