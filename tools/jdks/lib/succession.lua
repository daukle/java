local collection = daukle.require("lib/collection")

--- What a table may become: every row stays, in its order and as it is but for
--- the mark of a withdrawn build, and new rows join behind.
---
--- @implNote a row its vendor no longer lists cannot be compared with anything
--- published, so the table before is the only witness that it was ever real.
local succession = {}

local function version_line(archive)
  return archive.vendor .. " " .. archive.version
end

local function build_line(archive)
  return version_line(archive) .. "+" .. archive.build
end

local function indexed(archives)
  local index = {}
  for position, archive in ipairs(archives) do
    index[collection.identity_of(archive)] = { archive = archive, position = position }
  end
  return index
end

local function builds_in(archives)
  local builds = {}
  for _, archive in ipairs(archives) do builds[build_line(archive)] = true end
  return builds
end

--- What happened to a row that was there before, or nil.
---
--- @implNote an address may follow its vendor's as long as the digest stays;
--- `changed` hands such a row on to be compared with what the vendor lists.
local function problem_with(old, now, last_position)
  if now == nil then return "was taken out" end
  if now.position < last_position then return "no longer stands behind the row it stood behind" end
  if now.archive.sha256 ~= old.sha256 then return "has another sha256" end
  if now.archive.home ~= old.home then return "has another folder" end
  if now.archive.url ~= old.url and now.archive.withdrawn then return "is withdrawn and has another address" end
  return nil
end

local function append_changes(breaches, before, after)
  local now, last_position = indexed(after), 0
  for _, old in ipairs(before) do
    local found = now[collection.identity_of(old)]
    local problem = problem_with(old, found, last_position)
    if problem ~= nil then breaches[#breaches + 1] = collection.described(old) .. " " .. problem end
    if found ~= nil then last_position = math.max(last_position, found.position) end
  end
end

--- @implNote an exact version is its first build, so a new build in front of an
--- old one would move every project pinned to that version.
local function append_intruders(breaches, before, after)
  local known, builds, newcomer = indexed(before), builds_in(before), {}
  for _, archive in ipairs(after) do
    local version = version_line(archive)
    if known[collection.identity_of(archive)] == nil and archive.withdrawn then
      breaches[#breaches + 1] = collection.described(archive) .. " is new and already marked as withdrawn"
    end
    if not builds[build_line(archive)] then
      newcomer[version] = archive
    elseif newcomer[version] ~= nil then
      breaches[#breaches + 1] = collection.described(newcomer[version]) .. " is new and stands before "
        .. collection.described(archive)
      newcomer[version] = nil
    end
  end
end

--- @implNote the oldest of several new builds has to come first for the same
--- reason, as a refresh puts it.
local function append_disorder(breaches, before, after, is_newer)
  local builds, last = builds_in(before), {}
  for _, archive in ipairs(after) do
    local version = version_line(archive)
    if not builds[build_line(archive)] then
      if last[version] ~= nil and is_newer(last[version], archive.build) then
        breaches[#breaches + 1] = collection.described(archive) .. " is new and stands behind the newer build "
          .. last[version]
      end
      last[version] = archive.build
    end
  end
end

--- One line for each way the table after does not follow from the one before.
function succession.breaches(before, after, is_newer)
  local breaches = {}
  append_changes(breaches, before, after)
  append_intruders(breaches, before, after)
  append_disorder(breaches, before, after, is_newer)
  return breaches
end

--- The rows that are new, or whose mark or address changed: what has to be
--- compared with the vendors before the table after may stand.
function succession.changed(before, after)
  local known, changed = indexed(before), {}
  for _, archive in ipairs(after) do
    local old = known[collection.identity_of(archive)]
    if old == nil or old.archive.url ~= archive.url or old.archive.withdrawn ~= archive.withdrawn then
      changed[#changed + 1] = archive
    end
  end
  return changed
end

--- One line per archive a vendor lists of a version that has new rows, and
--- that is in neither table: added later, it could no longer stand first.
function succession.omissions(before, after, published, is_newer)
  local touched, omissions = {}, {}
  for _, archive in ipairs(collection.additions(before, after, is_newer)) do touched[version_line(archive)] = true end
  for _, archive in ipairs(collection.additions(after, published, is_newer)) do
    if touched[version_line(archive)] then
      omissions[#omissions + 1] = collection.described(archive) .. ": its vendor lists it, and the table leaves it out"
    end
  end
  return omissions
end

local function newest_builds(archives, is_newer)
  local newest = {}
  for _, archive in ipairs(archives) do
    local key = archive.vendor .. " " .. string.match(archive.version, "^%d+") .. " " .. archive.platform
    local best = newest[key]
    if not archive.withdrawn and (best == nil or is_newer(archive.version, best.version)
       or archive.version == best.version and is_newer(archive.build, best.build)) then
      newest[key] = archive
    end
  end
  return newest
end

local function is_backwards(from, to, is_newer)
  if to == nil or is_newer(from.version, to.version) then return true end
  return from.version == to.version and is_newer(from.build, to.build)
end

--- Every bare number that now gives another build on a platform, as
--- `{ from, to, backwards }`, `to` being nil where nothing is left.
function succession.moves(before, after, is_newer)
  local newest, moves = newest_builds(after, is_newer), {}
  for key, from in pairs(newest_builds(before, is_newer)) do
    local to = newest[key]
    if to == nil or to.version ~= from.version or to.build ~= from.build then
      moves[#moves + 1] = { from = from, to = to, backwards = is_backwards(from, to, is_newer) }
    end
  end
  return moves
end

--- Moves as lines for a release's notes, one for the platforms that share it.
function succession.move_lines(moves)
  local platforms, lines = {}, {}
  for _, move in ipairs(moves) do
    local with_build = move.to ~= nil and move.to.version == move.from.version
    local function name(archive) return archive.version .. (with_build and "+" .. archive.build or "") end
    local line = string.format("%s %s: %s to %s", move.from.vendor, string.match(move.from.version, "^%d+"),
                               name(move.from), move.to ~= nil and name(move.to) or "nothing")
    platforms[line] = platforms[line] or {}
    table.insert(platforms[line], move.from.platform)
  end
  for line, moved in pairs(platforms) do
    table.sort(moved)
    lines[#lines + 1] = line .. " (" .. table.concat(moved, ", ") .. ")"
  end
  table.sort(lines)
  return lines
end

--- The moves backwards, without those from a version `accepted` names, such as
--- `temurin 21.0.13.1`.
function succession.retreats(moves, accepted)
  local retreats = {}
  for _, move in ipairs(moves) do
    local is_accepted = string.find("," .. accepted .. ",", "," .. version_line(move.from) .. ",", 1, true) ~= nil
    if move.backwards and not is_accepted then retreats[#retreats + 1] = move end
  end
  return retreats
end

return succession
