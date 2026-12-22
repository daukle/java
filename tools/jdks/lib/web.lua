local downloads = daukle.require("lib/downloads")

--- What a vendor's reader may ask the network. A reader is handed it, so that
--- a test can hand it recorded pages instead.
local web = {}

--- What stands at each url, in the same order.
function web.texts(urls)
  local texts = {}
  for index, file in ipairs(downloads.files(urls)) do texts[index] = downloads.text(file) end
  return texts
end

function web.text(url)
  return web.texts({ url })[1]
end

return web
