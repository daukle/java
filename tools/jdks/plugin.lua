--- Maintains lib/jdk_releases.lua, the table of JDKs the plugin ships, and
--- daukle/jdks/supported.md, the list of them the docs show. It is not part of
--- the released plugin.
daukle.plugin{
  api = 1,
  uses = { "json_parse", "read", "write", "env", "tool", "exec" },
  env = { "GITHUB_TOKEN" },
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
local web = daukle.require("lib/web")

local TABLE = "jdk_releases.lua"
local TABLE_ARCHIVE = "jdk_releases.tar"
local LIST = "supported.md"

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

local function homes_of(archives)
  local known = {}
  for _, archive in ipairs(archives) do known[archive.url] = archive.home end
  return known
end

daukle.task{
  name = "jdks:refresh",
  run = function(context)
    local committed, now = jdks.archives(), published.archives(web)
    refuse_untrustworthy(committed, now)
    homes.add(now, homes_of(committed))
    local vendors = documents.table_of(collection.merged(committed, now, jdks.is_newer))
    daukle.write{ path = LIST, text = documents.list_text(jdks.rows(vendors), jdks.default_vendor), committed = true }
    write_table(context.root, documents.table_text(vendors))
  end,
}

--- Raises unless both files are what this plugin writes for the rows they
--- hold, so neither a program in the table nor a list that hides a row passes.
local function check()
  local vendors = documents.table_of(jdks.archives())
  for path, expected in pairs{
    ["lib/" .. TABLE] = documents.table_text(vendors),
    ["daukle/jdks/" .. LIST] = documents.list_text(jdks.rows(), jdks.default_vendor),
  } do
    if daukle.read(path) ~= expected then
      error(path .. " is not what daukle jdks:refresh writes for the rows in it: run daukle jdks:refresh --resolve", 0)
    end
  end
end

daukle.task{ name = "jdks:check", run = check }

daukle.task{
  name = "jdks:verify",
  run = function()
    check()
    local committed, now = jdks.archives(), published.archives(web)
    refuse_untrustworthy(committed, now)
    local problem = "the table is not what the vendors publish; where a vendor changed its list since the last refresh,"
      .. " run daukle jdks:refresh --resolve"
    refuse(problem, collection.absences(committed, now, jdks.is_newer))
    refuse(problem, collection.differences(committed, now))
    homes.add(now, {})
    refuse(problem, collection.differences(committed, now))
  end,
}

daukle.task{
  name = "jdks:news",
  run = function()
    refuse("vendors have released newer Java versions: run daukle jdks:refresh --resolve and release this plugin",
           collection.newer_versions(jdks.archives(), published.archives(web), jdks.is_newer))
  end,
}
