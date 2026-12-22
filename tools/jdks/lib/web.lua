local web = {}

function web.text(url, headers)
  return daukle.fetch(url, headers)
end

function web.json(url, headers)
  return daukle.json_parse(web.text(url, headers))
end

--- A file of `size` bytes or less, asked for in parts, because daukle.fetch
--- refuses a body over 8 MiB.
function web.text_in_parts(url, part_size)
  local parts = {}
  local position = 0
  while true do
    local range = string.format("bytes=%d-%d", position, position + part_size - 1)
    local part = web.text(url, { Range = range })
    parts[#parts + 1] = part
    if #part < part_size then return table.concat(parts) end
    position = position + part_size
  end
end

local LARGEST_GITHUB_PAGE = 100

--- @implNote the token is optional: 60 anonymous requests an hour cover a
--- refresh, but not one whose address other builds share.
local function github_headers()
  local token = daukle.env("GITHUB_TOKEN")
  if token == nil or token == "" then return {} end
  return { Authorization = "Bearer " .. token }
end

--- Every entry of a paged GitHub listing, such as `repos/<owner>/<repository>/releases`.
--- A smaller `page_size` keeps long entries under the 8 MiB daukle.fetch takes.
function web.github_listing(path, page_size)
  page_size = page_size or LARGEST_GITHUB_PAGE
  local entries = {}
  local page = 1
  while true do
    local url = string.format("https://api.github.com/%s?per_page=%d&page=%d", path, page_size, page)
    local listed = web.json(url, github_headers())
    for index = 1, #listed do entries[#entries + 1] = listed[index] end
    if #listed < page_size then return entries end
    page = page + 1
  end
end

return web
