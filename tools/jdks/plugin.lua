--- Maintains lib/jdk_releases.lua, the table of JDKs the plugin ships, and
--- daukle/jdks/supported.md, the list of them the docs show. It is not part of
--- the released plugin.
daukle.plugin{
  api = 1,
  uses = { "json_parse", "read", "write", "env", "tool", "exec" },
  env = { "GITHUB_TOKEN", "DAUKLE_JDKS_WITHDRAWN" },
  requires = {
    java = {
      url = "https://invalid.example/plugin.lua",
      sha256 = "0000000000000000000000000000000000000000000000000000000000000000",
    },
  },
}

local jdks = daukle.require("java:lib/jdks")
local collection = daukle.require("lib/collection")
local documents = daukle.require("lib/documents")
local homes = daukle.require("lib/homes")
local published = daukle.require("lib/published")
local succession = daukle.require("lib/succession")
local web = daukle.require("lib/web")

local TABLE = "jdk_releases.lua"
local TABLE_ARCHIVE = "jdk_releases.tar"
local LIST = "supported.md"
local REPORT = "refresh.txt"
local REPORT_ARCHIVE = "refresh.tar"

--- Where the workflow puts the two files of a pull request, as data, and the
--- names of all the files it changes.
local PROPOSED = "proposed/"
local PROPOSED_FILES = PROPOSED .. "files.txt"

daukle.toolchain{ name = "jdks", generate = function() return {} end }

local function refuse(problem, entries)
  if #entries == 0 then return end
  error(problem .. ":\n" .. table.concat(entries, "\n"), 0)
end

local function refuse_untrustworthy(committed, now)
  refuse("a vendor publishes another digest for a download that is already committed, so its bytes were replaced;"
         .. " find out why before anything is pinned to them", collection.changed_digests(committed, now))
  refuse("a vendor's pages list far less of what is committed than they did, so they are broken or half empty; look at"
         .. " them before anything is marked as withdrawn", collection.shrunken_vendors(committed, now))
end

--- Puts the table beside the plugin's other modules.
---
--- @implNote through tar, because daukle.write writes a committed file below
--- daukle/ alone, and only plugin.lua and lib/ are staged, published and loaded
--- as a plugin everywhere.
local function write_table(root, text)
  local tar = daukle.tool("tar")
  daukle.write{ path = TABLE, text = text }
  daukle.exec(tar, { "-cf", TABLE_ARCHIVE, TABLE })
  daukle.exec(tar, { "-xf", TABLE_ARCHIVE, "-C", root .. "/lib" })
end

--- Prints what a refresh did.
---
--- @implNote through tar as well: a plugin has no verb that prints, and tar is
--- the one program every refresh has that writes a file to the terminal.
local function print_report(lines)
  local tar = daukle.tool("tar")
  daukle.write{ path = REPORT, text = table.concat(lines, "\n") .. "\n" }
  daukle.exec(tar, { "-cf", REPORT_ARCHIVE, REPORT })
  daukle.exec(tar, { "-xOf", REPORT_ARCHIVE, REPORT })
end

local function report_of(marked, moves, added)
  local lines = { added .. " new rows" }
  local function append(title, entries)
    if #entries > 0 then lines[#lines + 1] = "\n" .. title .. ":\n" .. table.concat(entries, "\n") end
  end
  append("Marked as withdrawn, because their vendors list them no longer", marked)
  append("Bare versions that move, for the release's notes", succession.move_lines(moves))
  return lines
end

local function homes_of(archives)
  local known = {}
  for _, archive in ipairs(archives) do known[archive.url] = archive.home end
  return known
end

local RETREAT = "a feature release would move backwards, because its newest build is no longer listed"

daukle.task{
  name = "jdks:refresh",
  run = function(context)
    local committed, now = jdks.archives(), published.archives(web)
    refuse_untrustworthy(committed, now)
    homes.add(now, homes_of(committed))
    local merged = collection.merged(committed, now, jdks.is_newer)
    local moves = succession.moves(committed, merged, jdks.is_newer)
    refuse(RETREAT .. "; look at the vendor's page, and if the build was withdrawn, name it, as in"
           .. ' DAUKLE_JDKS_WITHDRAWN="temurin 21.0.13.1"',
           succession.move_lines(succession.retreats(moves, daukle.env("DAUKLE_JDKS_WITHDRAWN") or "")))
    local vendors = documents.table_of(merged)
    daukle.write{ path = LIST, text = documents.list_text(jdks.rows(vendors), jdks.default_vendor), committed = true }
    write_table(context.root, documents.table_text(vendors))
    print_report(report_of(collection.newly_withdrawn(committed, merged), moves, #merged - #committed))
  end,
}

--- The rows of a table and its list. Raises unless both files are what this
--- plugin writes for the rows they hold, so neither a program in the table nor
--- a list that hides a row passes.
local function checked_rows(table_path, list_path)
  local text = daukle.read(table_path)
  local rows = jdks.archives(documents.read_table(text))
  local vendors = documents.table_of(rows)
  local function require_text(path, held, expected)
    if held == expected then return end
    error(path .. " is not what daukle jdks:refresh writes for the rows in it: run daukle jdks:refresh --resolve", 0)
  end
  require_text(table_path, text, documents.table_text(vendors))
  require_text(list_path, daukle.read(list_path), documents.list_text(jdks.rows(vendors), jdks.default_vendor))
  return rows
end

local function check()
  return checked_rows("lib/" .. TABLE, "daukle/jdks/" .. LIST)
end

daukle.task{ name = "jdks:check", run = function() check() end }

local UNPUBLISHED = "the table is not what the vendors publish; where a vendor changed its list since the last refresh,"
  .. " run daukle jdks:refresh --resolve"

local function unjudged_files(names)
  local judged, unjudged = { ["lib/" .. TABLE] = true, ["daukle/jdks/" .. LIST] = true }, {}
  for name in string.gmatch(names, "[^\n]+") do
    if not judged[name] then unjudged[#unjudged + 1] = name end
  end
  return unjudged
end

daukle.task{
  name = "jdks:review",
  run = function()
    refuse("A change to the table comes alone, and every other file is read by a person, because this check cannot"
           .. " judge it", unjudged_files(daukle.read(PROPOSED_FILES)))
    local before, after = check(), checked_rows(PROPOSED .. TABLE, PROPOSED .. LIST)
    refuse("the proposed table does not follow from this one, whose rows stay as they are, in their order, but for the"
           .. " mark of a withdrawn build", succession.breaches(before, after, jdks.is_newer))
    local moves = succession.moves(before, after, jdks.is_newer)
    refuse(RETREAT, succession.move_lines(succession.retreats(moves, "")))
    local changed = succession.changed(before, after)
    if #changed == 0 then return end

    local now = published.archives(web)
    refuse_untrustworthy(before, now)
    refuse(UNPUBLISHED, succession.omissions(before, after, now, jdks.is_newer))
    local listed = collection.listed(collection.additions(before, changed, jdks.is_newer), now)
    homes.add(listed, {})
    refuse(UNPUBLISHED, collection.differences(changed, now))
  end,
}

daukle.task{
  name = "jdks:verify",
  run = function()
    local committed, now = check(), published.archives(web)
    refuse_untrustworthy(committed, now)
    refuse(UNPUBLISHED, collection.absences(committed, now, jdks.is_newer))
    refuse(UNPUBLISHED, collection.differences(committed, now))
    homes.add(now, {})
    refuse(UNPUBLISHED, collection.differences(committed, now))
  end,
}

daukle.task{
  name = "jdks:news",
  run = function()
    refuse("vendors have released newer Java versions: run daukle jdks:refresh --resolve and release this plugin",
           collection.newer_versions(jdks.archives(), published.archives(web), jdks.is_newer))
  end,
}
