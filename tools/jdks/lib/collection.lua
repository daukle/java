local collection = {}

local function is_newer_build(left, right)
  for index = 1, math.max(#left, #right) do
    local left_number, right_number = left[index] or 0, right[index] or 0
    if left_number ~= right_number then return left_number > right_number end
  end
  return false
end

local function child(parent, key)
  parent[key] = parent[key] or {}
  return parent[key]
end

--- Archives as `releases[java][platform]`. Where a vendor built one Java
--- version several times, each platform keeps its newest build.
function collection.releases_of(archives)
  local releases = {}
  for _, archive in ipairs(archives) do
    local platforms = child(releases, archive.java)
    local kept = platforms[archive.platform]
    if kept == nil or is_newer_build(archive.build, kept.build) then platforms[archive.platform] = archive end
  end
  return releases
end

--- Every archive in `vendors[name][java][platform]`.
function collection.archives_of(vendors)
  local archives = {}
  for _, releases in pairs(vendors) do
    for _, platforms in pairs(releases) do
      for _, archive in pairs(platforms) do archives[#archives + 1] = archive end
    end
  end
  return archives
end

--- The committed table as url to digest, and as url to the JDK's home.
function collection.committed(table_of_vendors)
  local digests, homes = {}, {}
  for _, releases in pairs(table_of_vendors) do
    for _, release in pairs(releases) do
      for _, build in pairs(release) do
        if type(build) == "table" then
          local url = release.url .. build[1]
          digests[url], homes[url] = build[3], release.home .. build[2]
        end
      end
    end
  end
  return digests, homes
end

--- One line per archive whose vendor now publishes another digest than the
--- committed one: published bytes never change, so that is a replaced
--- download and never an update.
function collection.changed_digests(committed, vendors)
  local changed = {}
  for _, archive in ipairs(collection.archives_of(vendors)) do
    local pinned = committed[archive.url]
    if pinned ~= nil and pinned ~= archive.sha256 then
      changed[#changed + 1] = string.format("%s: committed %s, published %s", archive.url, pinned, archive.sha256)
    end
  end
  table.sort(changed)
  return changed
end

--- The committed archives their vendor no longer lists, so a build that names
--- one may find nothing to download.
function collection.withdrawn(committed, listed)
  local gone = {}
  for url in pairs(committed) do
    if not listed[url] then gone[#gone + 1] = url end
  end
  table.sort(gone)
  return gone
end

return collection
