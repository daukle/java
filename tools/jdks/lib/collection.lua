--- Compares what the table holds with what the vendors publish. An archive is
--- one vendor's build of one Java version for one platform.
local collection = {}

--- @implNote a vendor that lists fewer than this share of what it listed
--- before has a broken page and not that many withdrawn releases.
local LEAST_STILL_LISTED = 0.9

function collection.identity_of(archive)
  return table.concat({ archive.vendor, archive.version, archive.build, archive.platform }, " ")
end

local identity_of = collection.identity_of

function collection.described(archive)
  local build = archive.build ~= "" and "+" .. archive.build or ""
  return string.format("%s %s%s %s", archive.vendor, archive.version, build, archive.platform)
end

local described = collection.described

local function by(archives, key_of)
  local index = {}
  for _, archive in ipairs(archives) do index[key_of(archive)] = index[key_of(archive)] or archive end
  return index
end

local function url_of(archive) return archive.url end

--- The archives without those a vendor lists a second time elsewhere. Raises
--- where two of one name are not the same bytes, because the table could hold
--- only one of them.
function collection.distinct(archives)
  local first, kept = {}, {}
  for _, archive in ipairs(archives) do
    local before = first[identity_of(archive)]
    if before == nil then
      first[identity_of(archive)] = archive
      kept[#kept + 1] = archive
    elseif before.sha256 ~= archive.sha256 then
      error(described(archive) .. " is both " .. before.url .. " and " .. archive.url, 0)
    end
  end
  return kept
end

--- One line per committed archive whose vendor now publishes other bytes under
--- its address or its name: published bytes never change, so that is a
--- replaced download and never an update.
function collection.changed_digests(committed, published)
  local changed = {}
  local by_url, by_identity = by(published, url_of), by(published, identity_of)
  for _, archive in ipairs(committed) do
    for _, now in pairs{ by_url[archive.url] or archive, by_identity[identity_of(archive)] or archive } do
      if now.sha256 ~= archive.sha256 then
        changed[#changed + 1] = string.format("%s: committed %s, published %s at %s", described(archive),
                                              archive.sha256, now.sha256, now.url)
        break
      end
    end
  end
  return changed
end

--- One line per vendor whose pages list far less than they did.
function collection.shrunken_vendors(committed, published)
  local offered, listed = {}, {}
  local now = by(published, identity_of)
  for _, archive in ipairs(committed) do
    if not archive.withdrawn then
      offered[archive.vendor] = (offered[archive.vendor] or 0) + 1
      if now[identity_of(archive)] ~= nil then listed[archive.vendor] = (listed[archive.vendor] or 0) + 1 end
    end
  end
  local shrunken = {}
  for vendor, count in pairs(offered) do
    if (listed[vendor] or 0) < count * LEAST_STILL_LISTED then
      shrunken[#shrunken + 1] = string.format("%s: %d of %d", vendor, listed[vendor] or 0, count)
    end
  end
  table.sort(shrunken)
  return shrunken
end

local function copy_of(archive, changes)
  local copy = {}
  for key, value in pairs(archive) do copy[key] = value end
  for key, value in pairs(changes) do copy[key] = value end
  return copy
end

--- The archives the committed table does not have, oldest build first, so that
--- the first build of a version stays the one its exact version names.
function collection.additions(committed, published, is_newer)
  local known, added = by(committed, identity_of), {}
  for _, archive in ipairs(published) do
    if known[identity_of(archive)] == nil then added[#added + 1] = archive end
  end
  table.sort(added, function(left, right)
    if left.version ~= right.version then return is_newer(right.version, left.version) end
    if left.build ~= right.build then return is_newer(right.build, left.build) end
    return identity_of(left) < identity_of(right)
  end)
  return added
end

--- The committed archives in their order, each at the address its vendor
--- lists it now or marked as withdrawn, and the new ones behind them. None
--- ever leaves the table.
function collection.merged(committed, published, is_newer)
  local now, merged = by(published, identity_of), {}
  for _, archive in ipairs(committed) do
    local listed = now[identity_of(archive)]
    merged[#merged + 1] = listed ~= nil and copy_of(archive, { url = listed.url, withdrawn = false })
      or copy_of(archive, { withdrawn = true })
  end
  for _, archive in ipairs(collection.additions(committed, published, is_newer)) do merged[#merged + 1] = archive end
  return merged
end

--- The published archives that some others name.
function collection.listed(archives, published)
  local now, listed = by(published, identity_of), {}
  for _, archive in ipairs(archives) do listed[#listed + 1] = now[identity_of(archive)] end
  return listed
end

--- The archives a refresh marks as withdrawn that were not before.
function collection.newly_withdrawn(committed, merged)
  local before, marked = by(committed, identity_of), {}
  for _, archive in ipairs(merged) do
    local old = before[identity_of(archive)]
    if old ~= nil and archive.withdrawn and not old.withdrawn then marked[#marked + 1] = described(archive) end
  end
  return marked
end

--- One line per committed archive that is not in every part what its vendor
--- publishes under that name, a folder not read yet left out.
function collection.differences(committed, published)
  local now, differences = by(published, identity_of), {}
  local function report(archive, problem) differences[#differences + 1] = described(archive) .. ": " .. problem end
  for _, archive in ipairs(committed) do
    local listed = now[identity_of(archive)]
    if listed == nil then
      if not archive.withdrawn then report(archive, "its vendor lists no such build") end
    elseif archive.withdrawn then
      report(archive, "marked as withdrawn, but its vendor lists it")
    else
      for _, part in ipairs{ "url", "sha256", "home" } do
        if listed[part] ~= nil and listed[part] ~= archive[part] then
          report(archive, string.format("its %s is %s, committed is %s", part, listed[part], archive[part]))
        end
      end
    end
  end
  return differences
end

local function feature_line(archive)
  return archive.vendor .. " " .. string.match(archive.version, "^%d+")
end

--- Tells whether an archive is of a Java version after the newest one the
--- table has of the same vendor and feature release.
local function release_watch(committed, is_newer)
  local newest = {}
  for _, archive in ipairs(committed) do
    local line = feature_line(archive)
    if newest[line] == nil or is_newer(archive.version, newest[line]) then newest[line] = archive.version end
  end
  return function(archive)
    local known = newest[feature_line(archive)]
    return known == nil or is_newer(archive.version, known)
  end
end

--- The Java versions vendors have released since the table was written.
function collection.newer_versions(committed, published, is_newer)
  local is_news, reported, newer = release_watch(committed, is_newer), {}, {}
  for _, archive in ipairs(published) do
    local name = archive.vendor .. " " .. archive.version
    if not reported[name] and is_news(archive) then
      reported[name] = true
      newer[#newer + 1] = name
    end
  end
  table.sort(newer)
  return newer
end

--- One line per archive that is no news and still not in the table, so that a
--- row cannot be taken out of it unseen.
function collection.absences(committed, published, is_newer)
  local is_news, absences = release_watch(committed, is_newer), {}
  for _, archive in ipairs(collection.additions(committed, published, is_newer)) do
    if not is_news(archive) then absences[#absences + 1] = described(archive) .. ": not in the table" end
  end
  return absences
end

return collection
