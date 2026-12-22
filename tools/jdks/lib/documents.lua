local jdks = daukle.require("java:lib/jdks")
local sources = daukle.require("lib/sources")

local documents = {}

--- daukle refuses a plugin member larger than this.
local LARGEST_MODULE = 1024 * 1024

local PLATFORMS = {
  { key = "linux/x86_64", title = "Linux x64" },
  { key = "linux/aarch64", title = "Linux arm64" },
  { key = "linux-musl/x86_64", title = "Linux musl x64" },
  { key = "linux-musl/aarch64", title = "Linux musl arm64" },
  { key = "macos/x86_64", title = "macOS x64" },
  { key = "macos/aarch64", title = "macOS arm64" },
  { key = "windows/x86_64", title = "Windows x64" },
  { key = "windows/aarch64", title = "Windows arm64" },
}

--- Whether what stands around a found text shows it to be the whole number or
--- word: not a part of a longer number, and not the `2B` of an escaped plus.
local function stands_alone(text, first, last, found)
  local before, after = string.sub(text, first - 1, first - 1), string.sub(text, last + 1)
  if string.match(before, "[%d%.%%]") ~= nil and first > 1 then return false end
  return string.match(found, "%d$") == nil or string.match(after, "^%.?%d") == nil
end

local function placeholder_at(text, position, list)
  local longest = nil
  for _, placeholder in ipairs(list) do
    local last = position + #placeholder.text - 1
    if placeholder.text ~= "" and string.sub(text, position, last) == placeholder.text
       and stands_alone(text, position, last, placeholder.text)
       and (longest == nil or #placeholder.text > #longest.text) then
      longest = placeholder
    end
  end
  return longest
end

--- An address or a folder with what changes from one release to the next put
--- into braces, so that every release of a vendor shares it.
local function template_of(text, list)
  local parts, position = {}, 1
  while position <= #text do
    local placeholder = placeholder_at(text, position, list)
    parts[#parts + 1] = placeholder ~= nil and "{" .. placeholder.name .. "}" or string.sub(text, position, position)
    position = position + (placeholder ~= nil and #placeholder.text or 1)
  end
  return table.concat(parts)
end

--- The number of a template in a vendor's list, which it joins if it is new.
local function number_of(templates, template)
  if templates.numbers[template] == nil then
    templates[#templates + 1] = template
    templates.numbers[template] = #templates
  end
  return templates.numbers[template]
end

local function platform_rank(archive)
  for rank, platform in ipairs(PLATFORMS) do
    if platform.key == archive.platform then return rank end
  end
end

--- Archives as releases, newest version first, the builds of one version in
--- the order of their first archive, and a release's archives by platform.
local function releases_of(archives)
  local releases, by_name = {}, {}
  for _, archive in ipairs(archives) do
    local name = archive.build ~= "" and archive.version .. "+" .. archive.build or archive.version
    if by_name[name] == nil then
      by_name[name] = { name = name, version = archive.version, order = #releases, archives = {} }
      releases[#releases + 1] = by_name[name]
    end
    table.insert(by_name[name].archives, archive)
  end
  table.sort(releases, function(left, right)
    if left.version ~= right.version then return jdks.is_newer(left.version, right.version) end
    return left.order < right.order
  end)
  for _, release in ipairs(releases) do
    table.sort(release.archives, function(left, right) return platform_rank(left) < platform_rank(right) end)
  end
  return releases
end

local function release_line(release, templates)
  local first = release.archives[1]
  local list = jdks.placeholders(first.version, first.build, first.written)
  local parts = { table.concat({ release.name, table.unpack(first.written) }, " ") }
  for _, archive in ipairs(release.archives) do
    local template = table.concat({ archive.platform, template_of(archive.url, list), template_of(archive.home, list) },
                                  " ")
    parts[#parts + 1] = string.format("|%d%s %s", number_of(templates, template), archive.withdrawn and "!" or "",
                                      archive.sha256)
  end
  return table.concat(parts)
end

local function append_strings(lines, strings)
  for _, text in ipairs(strings) do lines[#lines + 1] = string.format("%q,", text) end
end

local function vendor_table(archives)
  local templates, releases = { numbers = {} }, {}
  for index, release in ipairs(releases_of(archives)) do releases[index] = release_line(release, templates) end
  return { templates = { table.unpack(templates) }, releases = releases }
end

--- Archives as the table lib/jdks reads: for each vendor its templates and
--- one line per release.
function documents.table_of(archives)
  sources.require_sound(archives, sources.row_problem)
  local by_vendor, vendors = {}, {}
  for _, archive in ipairs(archives) do
    by_vendor[archive.vendor] = by_vendor[archive.vendor] or {}
    table.insert(by_vendor[archive.vendor], archive)
  end
  for vendor, of_vendor in pairs(by_vendor) do vendors[vendor] = vendor_table(of_vendor) end
  return vendors
end

local function append_vendor_text(lines, vendor, of_vendor)
  lines[#lines + 1] = vendor .. "={templates={"
  append_strings(lines, of_vendor.templates)
  lines[#lines + 1] = "},releases={"
  append_strings(lines, of_vendor.releases)
  lines[#lines + 1] = "}},"
end

--- The table as the text of its module, which is strings and nothing else.
function documents.table_text(vendors)
  local names = {}
  for vendor in pairs(vendors) do names[#names + 1] = vendor end
  table.sort(names)
  local lines = {
    "-- Written by `daukle jdks:refresh --resolve` from the vendors' own release indexes. Never edit it.",
    "return {",
  }
  for _, vendor in ipairs(names) do append_vendor_text(lines, vendor, vendors[vendor]) end
  lines[#lines + 1] = "}"
  local text = table.concat(lines, "\n") .. "\n"
  if #text > LARGEST_MODULE then
    error("the table of JDKs has outgrown the 1 MiB daukle allows one module: write its digests shorter, and do not"
          .. " split it, because daukle/gradle has no module to spare", 0)
  end
  return text
end

--- A table's text read back as data, never run, so that a table from
--- elsewhere can be judged. Raises on a line no refresh writes.
function documents.read_table(text)
  local vendors, vendor, strings = {}, nil, nil
  for line in string.gmatch(text, "[^\n]+") do
    local opened, held = string.match(line, "^(%l+)={templates={$"), string.match(line, '^"([^"\\]*)",$')
    if opened ~= nil and vendor == nil then
      vendor = { templates = {}, releases = {} }
      vendors[opened], strings = vendor, vendor.templates
    elseif line == "},releases={" and vendor ~= nil then
      strings = vendor.releases
    elseif line == "}}," and vendor ~= nil then
      vendor, strings = nil, nil
    elseif held ~= nil and strings ~= nil then
      strings[#strings + 1] = held
    elseif line ~= "return {" and line ~= "}" and string.sub(line, 1, 2) ~= "--" then
      error("the table of JDKs holds a line no refresh writes: " .. string.sub(line, 1, 80), 0)
    end
  end
  return vendors
end

local function platform_key(platform)
  return platform.os .. (platform.libc and "-" .. platform.libc or "") .. "/" .. platform.arch
end

local function withdrawal_of(row)
  local withdrawn = 0
  for _, platform in ipairs(row.platforms) do withdrawn = withdrawn + (platform.withdrawn and 1 or 0) end
  if withdrawn == 0 then return "" end
  return withdrawn == #row.platforms and " (withdrawn)" or " (partly withdrawn)"
end

--- Rows, newest first, as vendors with their features, a feature with its
--- versions and the newest of them for each platform.
local function grouped(rows)
  local vendors, features = {}, {}
  for _, row in ipairs(rows) do
    local name = row.vendor .. " " .. row.feature
    if vendors[#vendors] == nil or vendors[#vendors].name ~= row.vendor then
      vendors[#vendors + 1] = { name = row.vendor, features = {} }
    end
    if features[name] == nil then
      features[name] = { name = row.feature, versions = {}, newest = {} }
      table.insert(vendors[#vendors].features, features[name])
    end
    local feature = features[name]
    table.insert(feature.versions, row.version .. withdrawal_of(row))
    for _, platform in ipairs(row.platforms) do
      if platform.newest then feature.newest[platform_key(platform)] = row.version end
    end
  end
  return vendors
end

local function append_cells(lines, cells)
  lines[#lines + 1] = "| " .. table.concat(cells, " | ") .. " |"
end

local function append_vendor(lines, vendor)
  local titles, rule = { "Java" }, { "---" }
  for _, platform in ipairs(PLATFORMS) do
    titles[#titles + 1] = platform.title
    rule[#rule + 1] = "---"
  end
  append_cells(lines, titles)
  append_cells(lines, rule)
  for _, feature in ipairs(vendor.features) do
    local cells = { feature.name }
    for _, platform in ipairs(PLATFORMS) do cells[#cells + 1] = feature.newest[platform.key] or "-" end
    append_cells(lines, cells)
  end
  lines[#lines + 1] = ""
  lines[#lines + 1] = "Exact versions:"
  lines[#lines + 1] = ""
  for _, feature in ipairs(vendor.features) do
    lines[#lines + 1] = "- " .. feature.name .. ": " .. table.concat(feature.versions, ", ")
  end
  lines[#lines + 1] = ""
end

--- The page that lists what is supported, from the rows of lib/jdks.
function documents.list_text(rows, default_vendor)
  local lines = {
    "# The JDKs this plugin provides",
    "",
    "Written by `daukle jdks:refresh --resolve` with the table the plugin reads. Never edit it.",
    "",
    "`version` takes a feature release or an exact version, and `vendor` one of the names below. A",
    "feature release is the version its row shows for the host. Not every exact version has a build",
    "for every platform.",
    "",
  }
  for _, vendor in ipairs(grouped(rows)) do
    lines[#lines + 1] = "## " .. vendor.name .. (vendor.name == default_vendor and " (the default)" or "")
    lines[#lines + 1] = ""
    append_vendor(lines, vendor)
  end
  lines[#lines] = nil
  return table.concat(lines, "\n") .. "\n"
end

return documents
