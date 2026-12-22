local PAGE = 100

--- Every entry of a paged GitHub listing, such as `repos/<owner>/<repository>/releases`.
return function(web, path)
  local entries = {}
  local page = 1
  while true do
    local listed = daukle.json_parse(web.text(string.format("https://api.github.com/%s?per_page=%d&page=%d", path, PAGE,
                                                            page)))
    for index = 1, #listed do entries[#entries + 1] = listed[index] end
    if #listed < PAGE then return entries end
    page = page + 1
  end
end
