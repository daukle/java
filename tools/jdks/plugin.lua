--- Maintains daukle/jdks/, the committed table of JDKs this repository ships
--- and the list of them the docs show. It is not part of the released plugin.
daukle.plugin{
  api = 1,
  uses = { "fetch", "json_parse", "read", "write", "env", "tool", "exec" },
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

local TABLE = "releases.lua"
local LIST = "supported.md"

daukle.toolchain{ name = "jdks", generate = function() return {} end }

local function refuse(problem, entries)
  if #entries == 0 then return end
  error(problem .. ":\n" .. table.concat(entries, "\n"), 0)
end

local CHANGED = "a vendor publishes another digest for a download that is already committed, so its bytes"
  .. " were replaced; find out why before anything is pinned to them"

daukle.task{
  name = "jdks:refresh",
  run = function()
    local committed, committed_homes = collection.committed(jdks.releases)
    local vendors = published.vendors()
    refuse(CHANGED, collection.changed_digests(committed, vendors))
    homes.add(collection.archives_of(vendors), committed_homes)
    daukle.write{ path = TABLE, text = documents.table_text(vendors, jdks.is_newer), committed = true }
    daukle.write{ path = LIST, text = documents.list_text(jdks.rows(vendors), jdks.default_vendor), committed = true }
  end,
}

daukle.task{
  name = "jdks:verify",
  run = function()
    local committed = collection.committed(jdks.releases)
    local vendors, listed = published.vendors()
    refuse(CHANGED, collection.changed_digests(committed, vendors))
    refuse("a vendor no longer lists a committed download: run daukle jdks:refresh --resolve",
           collection.withdrawn(committed, listed))
  end,
}

daukle.task{
  name = "jdks:check",
  run = function()
    local expected = documents.list_text(jdks.rows(), jdks.default_vendor)
    if daukle.read("daukle/jdks/" .. LIST) ~= expected then
      error("daukle/jdks/" .. LIST .. " does not say what daukle/jdks/" .. TABLE
            .. " holds: run daukle jdks:refresh --resolve", 0)
    end
  end,
}
