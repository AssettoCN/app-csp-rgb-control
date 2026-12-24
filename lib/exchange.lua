--[[
  Client for exchange services (Setup Exchange, Rally Exchange, RGB Exchange, …): a list of shared items with
  sorting, search, likes and comments. One server (SetupExchange/server) runs all of them with different configs.

  The same file is used by several apps. Master copy: SetupExchange/lib/exchange.lua, `pack.jsh` copies it to the
  other apps (RallyCopilot, RGBControl, PPFilterExchange: lib/exchange.lua). Edit the master copy only.

  Needs CSP 3050 or newer. Usage:

    local Exchange = require('lib/exchange')
    local exchange = Exchange.new({ endpoint = 'https://…', storage = ac.storage{ userName = '', setupsOrder = 1 }, … })
    exchange:window() -- draws the whole thing in the current window

  See `ExchangeParams` for the rest. Callbacks doing something that takes time (`apply`, `download`, share `data` and
  `export`) can return `Exchange.async` and call the callback passed as their last argument once done.
]]

---@class ExchangeItem
---@field setupID integer
---@field carID string
---@field trackID string
---@field name string
---@field userID string
---@field userName string
---@field createdDate integer
---@field statDownloads integer
---@field statLikes integer
---@field statDislikes integer
---@field statComments integer
---@field tags string? @Only from servers computing tags: `;tag1;tag2;`.

---@class ExchangeShareEntry
---@field name string
---@field export fun(name: string, callback: fun(err: string?, data: string?)): string @Data to share under the given name (or `Exchange.async`), can throw.
---@field describe (fun(): string?)? @Notes shown when it’s selected (like what will be uploaded with it), can throw.

---@class ExchangeShareParams
---@field label string @Button label (and title of the dialog with a list).
---@field icon ui.Icons?
---@field data (fun(callback: fun(err: string?, data: string?)): string)? @Either data of something to share (or `Exchange.async`, a user is asked to name it)…
---@field list (fun(): ExchangeShareEntry[])? @…or a list of things to pick from.
---@field selectText string? @For `list`: “Select a … to share:”.
---@field emptyText string? @For `list`: message shown if the list is empty.

---@class ExchangeTexts
---@field listHeader (string|fun(count: integer, noun: string): string)? @Header with %d and %s for a count and a noun, default is '%d fitting %s:'.
---@field empty (string|fun(): string)? @Shown if nothing is shared yet.
---@field applyTooltip (string|fun(item: ExchangeItem): string)?
---@field downloadTooltip (string|fun(item: ExchangeItem): string)? @For items that can’t be applied.

---@class ExchangeParams
---@field endpoint string
---@field storage {userName: string, setupsOrder: integer} @Usually an `ac.storage` table: user name and sorting order.
---@field noun {[1]: string, [2]: string} @Singular and plural, lowercase: `{'setup', 'setups'}`.
---@field icons string? @4×1 atlas with like, dislike, comments and download icons, default is 'res/ui.png'.
---@field sessionCarID string? @Car ID sent when creating a session, default is the current car.
---@field sessionTrackID string? @Track ID sent when creating a session, default is the current track.
---@field scopeKey string? @Item field sent with likes, default is 'carID'.
---@field filter (fun(): table)? @Query parameters for the main list (like `{carID = …}`), not used when listing items of an author.
---@field shareFields fun(): table @`carID` and `trackID` of newly shared items.
---@field canApply fun(item: ExchangeItem): boolean
---@field apply fun(item: ExchangeItem, data: string, callback: fun(err: string?, revert: fun()?)): fun()? @Apply an item, return a function to revert it (or nothing, or `Exchange.async`). Can throw.
---@field download fun(item: ExchangeItem, data: string, callback: fun(err: string?, message: string?, undo: fun()?)): string?, fun()? @Save an item for later, return a message and an undo function (or `Exchange.async`). Can throw.
---@field itemRows (fun(item: ExchangeItem, byAuthor: boolean): {[1]: string, [2]: string, [3]: boolean?}[]?)? @Extra rows (label, value, highlight) above “Posted”.
---@field itemTooltip (fun(item: ExchangeItem, data: string): string)? @Tooltip for an item, called once its data is loaded (doesn’t count as a download). Can throw.
---@field menu fun(exchange: Exchange)? @Extra controls above sorting options.
---@field texts ExchangeTexts?
---@field share ExchangeShareParams

local Exchange = {}

---Increases with API changes, so apps could check it if needed. 2: async callbacks, share notes, `:rest()`, tags.
Exchange.version = 2

---Returned by callbacks that finish later, calling the callback they were given.
Exchange.async = setmetatable({}, {__tostring = function () return 'Exchange.async' end})

---Runs `fn(…, callback)`, either synchronous (returning results or throwing) or returning `Exchange.async`.
---@param callback fun(err: string?, ...)
local function runMaybeAsync(callback, fn, ...)
  local done = false
  local function finish(err, ...)
    if done then return end
    done = true
    callback(err ~= nil and tostring(err) or nil, ...)
  end
  local args = {n = select('#', ...) + 1, ...}
  args[args.n] = finish
  local ret = (function (...) return {n = select('#', ...), ...} end)(pcall(fn, unpack(args, 1, args.n)))
  if not ret[1] then
    finish(ret[2])
  elseif ret[2] ~= Exchange.async then
    finish(nil, unpack(ret, 2, ret.n))
  end
end

local trackNames

---Human-readable track name for a track ID (or the ID itself if the name is unknown).
---@param trackID string
---@return string
function Exchange.trackName(trackID)
  if not trackNames then
    trackNames = {}
    local cfg = ac.INIConfig.load(ac.getFolder(ac.FolderID.ExtCfgSys)..'/data_track_params.ini', ac.INIFormat.Extended)
    for k, v in pairs(cfg.sections) do
      if v.NAME then
        trackNames[k] = v.NAME[1]
      end
    end
  end
  return trackNames[trackID] or trackID
end

if not string.urlEncode then
  string.urlEncode = function (str)
    str = string.gsub(str, '([^%w%.%- ])', function (c)
      return string.format('%%%02X', string.byte(c))
    end)
    return (string.gsub(str, ' ', '+'))
  end
end

local function capitalize(s)
  return s:sub(1, 1):upper()..s:sub(2)
end

local function textOf(value, item)
  if type(value) == 'function' then return value(item) end
  return value
end

local sortOrders = {
  {'热门', '(statDislikes*200-statLikes*20-statDownloads-statComments*2)*1e6/sqrt(max(60.0,@now-createdDate)/60)'},
  {'下载最多', '-statDownloads'},
  {'好评优先', 'statDislikes-statLikes*2'},
  {'最新', '-createdDate'},
  {'标题', 'name'},
}

local pageSize = 40
local ownColor = rgbm(1, 1, 0, 1)
local iconSize = vec2(10, 10)
local iconAlign = vec2(0, 0.6)
local iconLikeAlign = vec2(0, 0)
local iconDislikeAlign = vec2(0, 1)

---@param params ExchangeParams
---@return Exchange
function Exchange.new(params)
  local endpoint = params.endpoint
  local storage = params.storage
  local nounOne, nounMany = params.noun[1], params.noun[2]
  local texts = params.texts or {}
  local share = params.share
  local scopeKey = params.scopeKey or 'carID'

  local function nounFor(count)
    return count == 1 and nounOne or nounMany
  end

  if #storage.userName == 0 then
    storage.userName = ac.getDriverName(0) or 'User'
  end

  local icons = ui.atlasIcons(params.icons or 'res/ui.png', 4, 1, {
    Like = {1, 1},
    Dislike = {1, 2},
    Comments = {1, 3},
    Download = {1, 4},
  })

  ---@param callback fun(err: string?, sessionData: {sessionID: string, userID: string, likes: string, dislikes: string}?)
  local function createSession(callback)
    ac.uniqueMachineKeyAsync(function (err, data)
      if err then
        callback(err)
        return
      end

      local userID = ac.checksumSHA256('LB83XurHhTPhpmTc'..data)
      web.request('POST', endpoint..'/session', {['X-Session-ID'] = '0'}, JSON.stringify{userID = userID}, function (err, response)
        if err then
          callback(err)
          return
        end
        local parsed = JSON.parse(response.body)
        if type(parsed) ~= 'table' or not parsed.key then
          callback('服务器异常')
          return
        end
        require('shared/utils/signing').blob('{UniqueMachineKeyChecksum}', parsed.key, function (signature, header)
          web.request('PATCH', endpoint..'/session', {['X-Session-ID'] = '0'}, JSON.stringify{
            userID = userID,
            header = ac.encodeBase64(header),
            signature = ac.encodeBase64(signature),
            carID = params.sessionCarID or ac.getCarID(0),
            carName = ac.getCarName(0),
            trackID = params.sessionTrackID or ac.getTrackID(),
            trackName = ac.getTrackName()
          }, function (err, response)
            if err then
              callback(err)
              return
            end
            local parsed = JSON.parse(response.body)
            if type(parsed) == 'table' and parsed.sessionID and parsed.userID then
              callback(nil, parsed)
            else
              callback('服务器异常')
            end
          end)
        end)
      end)
    end)
  end

  local ownUserID
  local likedItems, dislikedItems = {}, {}

  ---@type string?, string?, number
  local sessionID, sessionError, sessionCooldown = nil, nil, 0
  local function tryRecreateSession()
    if os.preciseClock() < sessionCooldown then
      return
    end
    sessionCooldown = os.preciseClock() + 2
    createSession(function (err, session)
      if err or not session then
        sessionError, sessionID = tostring(err), nil
        ac.error('Failed to create a session: '..tostring(err))
      else
        sessionError, sessionID, ownUserID = nil, session.sessionID, session.userID
        ac.log('New session: '..session.sessionID..', user ID: '..ownUserID)
        table.clear(likedItems)
        table.clear(dislikedItems)
        for i, v in ipairs(session.likes:split(';', nil, false, true)) do
          likedItems[i] = tonumber(v, 36)
        end
        for i, v in ipairs(session.dislikes:split(';', nil, false, true)) do
          dislikedItems[i] = tonumber(v, 36)
        end
      end
    end)
  end

  tryRecreateSession()

  local function rest(method, url, data, callback, errorHandler)
    if not sessionID and (method ~= 'GET' or url ~= 'setups') then
      setTimeout(function ()
        rest(method, url, data, callback, errorHandler)
      end, 0.5)
      return
    end

    if method == 'GET' and data then
      local f = true
      for k, v in pairs(data) do
        url = url..(f and '?' or '&')..k..'='..string.urlEncode(v)
        f = false
      end
    end

    if not callback then callback = function (response) ac.log('Successfully executed: '..url..', response: '..stringify(response)) end end
    if not errorHandler then errorHandler = function (err) ac.warn(err) end end

    local start = os.preciseClock()
    web.request(method, endpoint..'/'..url, {
      ['Content-Type'] = 'application/json',
      ['X-Session-ID'] = sessionID or '0',
    }, method ~= 'GET' and JSON.stringify(data) or nil, function (err, response)
      ac.log('Request: %s, %.1f ms' % {endpoint..'/'..url, 1e3 * (os.preciseClock() - start)})
      if err then
        return errorHandler(tostring(err))
      end

      if response.status >= 400 then
        local parsed = try(function ()
          return JSON.parse(response.body)
        end, function () end)
        if parsed and parsed.error then err = parsed.error else err = response.body end
        err = tostring(err)
        if err:sub(1, 7) == 'Error: ' then err = err:sub(8) end
        if err == '会话标识无效' then
          tryRecreateSession()
        end
        return errorHandler(err)
      end

      try(function ()
        callback(JSON.parse(response.body), response.headers)
      end, errorHandler)
    end)
  end

  local function refreshGenList(uniqueKey, url, query, callback, continuationState)
    rest('GET', url, table.chain(query, {offset = continuationState and #continuationState[3] or 0, limit = pageSize}), function (response, headers)
      local totalCount = tonumber(headers['x-total-count']) or #response
      if callback then
        local continuationState = {#response < totalCount, totalCount, response, table.map(response, function (item) return true, item[uniqueKey] end)}
        callback(response, continuationState[1] and function ()
          if continuationState[1] then
            continuationState[1] = false
            refreshGenList(uniqueKey, url, query, nil, continuationState)
          end
        end, totalCount)
      elseif continuationState and #response > 0 then
        for _, v in ipairs(response) do
          if not continuationState[4][v[uniqueKey]] then
            continuationState[4][v[uniqueKey]] = true
            table.insert(continuationState[3], v)
          end
        end
        continuationState[2] = totalCount
        continuationState[1] = #continuationState[3] < continuationState[2]
      end
    end, function (err)
      ac.warn('Failed to get list of '..url..': '..err)
      if callback then callback(err) end
    end)
  end

  local authorUsernameFilter = ''
  local searchFilter = ''
  local listOfItems, listOfComments
  local listOfItemsPrev, listOfCommentsPrev
  local likedComments, dislikedComments = {}, {}
  local downloadedItems = {}
  local currentlyApplying = false
  local currentlySubmittingComment = false
  local itemSize = vec2(100, 110)
  local commentSize = vec2(100, 130) -- y is set per comment below
  local commentDefaultHeight = 130 -- until a comment is drawn and measured
  local commentHeights = {} ---@type table<integer, number> @Measured heights by comment ID: wrapping makes them differ, and a shared value would shift the list while scrolling.
  local discussingItem
  local discussingComments = {}
  local itemTooltips = {}
  local downloadedAsFiles = {}

  local function getItemData(item, incrementDownloads, callback)
    local cached = downloadedItems[item.setupID]
    if cached and (cached.data or cached.err) then
      if incrementDownloads and not cached.incremented then
        cached.incremented = true
        item.statDownloads = item.statDownloads + 1
        rest('POST', 'setup-download-counts/'..item.setupID)
      end
      callback(cached.err, cached.data)
    elseif cached then
      table.insert(cached, callback)
    else
      downloadedItems[item.setupID] = {callback}
      rest('GET', 'setups/'..item.setupID, nil, function (response)
        if incrementDownloads then
          item.statDownloads = item.statDownloads + 1
          rest('POST', 'setup-download-counts/'..item.setupID)
        end
        local list = downloadedItems[item.setupID]
        downloadedItems[item.setupID] = {data = response.data, incremented = incrementDownloads}
        for _, v in ipairs(list) do
          v(nil, response.data)
        end
      end, function (err)
        local list = downloadedItems[item.setupID]
        downloadedItems[item.setupID] = {err = err, incremented = true}
        for _, v in ipairs(list) do
          v(err, nil)
        end
      end)
    end
  end

  local function downloadItem(item)
    if currentlyApplying or downloadedAsFiles[item.setupID] then return end
    currentlyApplying = true
    getItemData(item, true, function (err, data)
      if err then
        currentlyApplying = false
        ui.toast(ui.Icons.Warning, '下载%s失败：%s' % {nounOne, err})
        return
      end
      runMaybeAsync(function (err, message, undo)
        currentlyApplying = false
        if err then
          ui.toast(ui.Icons.Warning, '下载%s失败：%s' % {nounOne, err})
          return
        end
        downloadedAsFiles[item.setupID] = true
        ui.toast(ui.Icons.Confirm, message or capitalize(nounOne)..'已加载', function ()
          if undo then undo() end
          downloadedAsFiles[item.setupID] = false
        end)
      end, params.download, item, data)
    end)
  end

  local function applyItem(item)
    currentlyApplying = true
    getItemData(item, true, function (err, data)
      if err then
        currentlyApplying = false
        ui.toast(ui.Icons.Warning, '加载%s失败：%s' % {nounOne, err})
        return
      end
      runMaybeAsync(function (err, revert)
        currentlyApplying = false
        if err then
          ui.toast(ui.Icons.Warning, '加载%s失败：%s' % {nounOne, err})
          return
        end
        ui.toast(ui.Icons.Confirm, capitalize(nounOne)..'已加载', revert and function ()
          ui.toast(ui.Icons.Confirm, '已恢复上一个%s' % nounOne)
          revert()
        end or nil)
      end, params.apply, item, data)
    end)
  end

  local function getItemTooltip(item)
    local known = itemTooltips[item.setupID]
    if known == nil then
      itemTooltips[item.setupID] = false
      getItemData(item, false, function (err, data)
        if err then
          itemTooltips[item.setupID] = '获取%s数据失败：%s' % {nounOne, err}
        else
          itemTooltips[item.setupID] = try(function ()
            return params.itemTooltip(item, data)
          end, function (e) return '读取%s数据失败：%s' % {nounOne, e} end) or false
        end
      end)
    end
    return itemTooltips[item.setupID]
  end

  local listOfItemsContinuation
  local itemsTotalCount = 0
  local function refreshItems()
    if not listOfItems then
      local key = math.random()
      listOfItems, listOfItemsContinuation = key, nil
      local query = {}
      if authorUsernameFilter ~= '' then
        query.userName = authorUsernameFilter
      else
        if params.filter then
          for k, v in pairs(params.filter()) do query[k] = v end
        end
        if searchFilter ~= '' then query.search = searchFilter end
      end
      query.orderBy = (sortOrders[storage.setupsOrder] or sortOrders[1])[2]
      refreshGenList('setupID', 'setups', query, function (ret, continuation, totalCount)
        if listOfItems == key then
          listOfItems = ret
          listOfItemsPrev = ret
          listOfItemsContinuation = continuation and {ret, continuation}
          itemsTotalCount = totalCount or 0
        end
      end)
    end
    return (type(listOfItems) == 'table' or type(listOfItems) == 'string') and listOfItems or listOfItemsPrev
  end

  local function loadMoreItems()
    if type(listOfItems) == 'table' and listOfItemsContinuation and listOfItemsContinuation[1] == listOfItems then
      listOfItemsContinuation[2]()
    end
  end

  local listOfCommentsContinuation
  local commentsTotalCount = 0
  local scrollCommentsDown = false
  local function refreshComments()
    if not listOfComments then
      local key = math.random()
      listOfComments = key
      refreshGenList('commentID', 'comments', {setupID = discussingItem.setupID}, function (ret, continuation, totalCount)
        if listOfComments == key then
          listOfComments = ret
          listOfCommentsPrev = ret
          scrollCommentsDown = true
          listOfCommentsContinuation = continuation and {ret, continuation}
          commentsTotalCount = totalCount or 0
        end
      end)
      table.clear(likedComments)
      table.clear(dislikedComments)
      rest('GET', 'comment-likes', {setupID = discussingItem.setupID}, function (data)
        for _, v in ipairs(data) do
          table.insert(v.direction == 1 and likedComments or dislikedComments, v.commentID)
        end
      end)
    end
    return (type(listOfComments) == 'table' or type(listOfComments) == 'string') and listOfComments or listOfCommentsPrev
  end

  local function loadMoreComments()
    if type(listOfComments) == 'table' and listOfCommentsContinuation and listOfCommentsContinuation[1] == listOfComments then
      listOfCommentsContinuation[2]()
    end
  end

  local removingIDs = {}

  local function removeItem(id, withUndo)
    if removingIDs[id] then return end
    removingIDs[id] = true
    rest('DELETE', 'setups/'..id, nil, function ()
      ui.toast(ui.Icons.Delete, '已移除共享的%s' % nounOne, withUndo and function ()
        rest('POST', 'setups-restore/'..id, nil, function ()
          listOfItems = nil
        end, function (err)
          ui.toast(ui.Icons.Warning, '恢复%s失败：%s' % {nounOne, err})
        end)
      end or nil)
      listOfItems = nil
      removingIDs[id] = nil
    end, function (err)
      ui.toast(ui.Icons.Warning, '移除%s失败：%s' % {nounOne, err})
      removingIDs[id] = nil
    end)
  end

  local function removeComment(id, withUndo)
    rest('DELETE', 'comments/'..id, nil, function ()
      ui.toast(ui.Icons.Warning, '已移除评论', withUndo and function ()
        rest('POST', 'comments-restore/'..id, nil, function ()
          listOfComments = nil
        end, function (err)
          ui.toast(ui.Icons.Warning, '恢复评论失败：'..err)
        end)
      end or nil)
      listOfComments = nil
    end, function (err)
      ui.toast(ui.Icons.Warning, '移除评论失败：'..err)
    end)
  end

  local currentlySharing = false

  ---@param name string
  ---@param getData fun(callback: fun(err: string?, data: string?)): string
  local function shareItem(name, getData)
    currentlySharing = true
    runMaybeAsync(function (err, data)
      if err or type(data) ~= 'string' then
        currentlySharing = false
        ui.toast(ui.Icons.Warning, '分享%s失败：%s' % {nounOne, err or '无数据'})
        return
      end
      local body = {}
      for k, v in pairs(params.shareFields()) do body[k] = v end
      body.name = name
      body.userName = storage.userName
      body.data = data
      rest('POST', 'setups', body, function (response)
        currentlySharing = false
        ui.toast(share.icon or ui.Icons.ListAlt, capitalize(nounOne)..'已分享', function ()
          removeItem(response.setupID)
        end)
        listOfItems = nil
      end, function (err)
        currentlySharing = false
        ui.toast(ui.Icons.Warning, '分享%s失败：%s' % {nounOne, err})
      end)
    end, getData)
  end

  local function openShareDialog()
    if share.data then
      ui.modalPrompt('分享'..nounOne, '命名'..nounOne..':', nil, '分享', '取消', nil, nil, function (name)
        if name and #name:trim() > 0 then
          shareItem(name:trim(), share.data)
        end
      end)
      return
    end

    local shareable = share.list and share.list() or {} ---@type ExchangeShareEntry[]
    local selected ---@type ExchangeShareEntry?
    local selectedNotes ---@type string?
    local name
    local search = ''
    ui.modalDialog(share.label, #shareable == 0 and function ()
      ui.textWrapped(share.emptyText or '暂无内容可分享。')
      ui.newLine()
      ui.offsetCursorY(4)
      return ui.modernButton('确定', vec2(-0.1, 40), ui.ButtonFlags.None, ui.Icons.Confirm)
    end or function ()
      if selected then
        ui.text('分享“%s”时使用的名称' % selected.name)
        name = ui.inputText('名称', name, bit.bor(ui.InputTextFlags.Placeholder, ui.InputTextFlags.CtrlEnterForNewLine))
        ui.setItemDefaultFocus()
        if selectedNotes then
          ui.pushFont(ui.Font.Small)
          ui.textWrapped(selectedNotes)
          ui.popFont()
          ui.offsetCursorY(4)
        end
        if ui.modernButton('分享', vec2(ui.availableSpaceX() / 2 - 4, 40), name:trim() == '' and ui.ButtonFlags.Disabled or ui.ButtonFlags.Confirm, ui.Icons.Confirm) then
          local entry, finalName = selected, name:trim()
          shareItem(finalName, function (callback) return entry.export(finalName, callback) end)
          return true
        end
        ui.sameLine(0, 8)
        if ui.modernButton('返回', vec2(-0.1, 40), ui.ButtonFlags.None, ui.Icons.ArrowLeft) then
          selected = nil
        end
      else
        ui.text(share.selectText or '选择要分享的%s' % nounOne)
        if #shareable > 10 then
          ui.setNextItemWidth(ui.availableSpaceX())
          search = ui.inputText('搜索', search, ui.InputTextFlags.Placeholder)
          if ui.isWindowAppearing() then ui.setKeyboardFocusHere(-1) end
        end
        local query = search:trim():lower()
        ui.childWindow('##list', vec2(0, 200), function ()
          for i, v in ipairs(shareable) do
            if (query == '' or v.name:lower():find(query, 1, true)) and ui.selectable('• %s##%s' % {v.name, i}) then
              selected = v
              name = v.name
              selectedNotes = nil
              if v.describe then
                local ok, notes = pcall(v.describe)
                selectedNotes = ok and notes or '无法分享：%s' % tostring(notes)
              end
            end
          end
        end)
        return ui.modernButton('取消', vec2(-0.1, 40), ui.ButtonFlags.Cancel, ui.Icons.Cancel)
      end
    end, true)
  end

  local function likeButtons(path, item, likedList, dislikedList, itemID, contextTable)
    local liked = table.contains(likedList, itemID)
    local disliked = table.contains(dislikedList, itemID)
    if ui.button(string.format('     %d##likes', item.statLikes)) then
      if liked then
        item.statLikes = item.statLikes - 1
        table.removeItem(likedList, itemID)
        rest('PATCH', path..'/'..itemID, contextTable)
      else
        item.statLikes = item.statLikes + 1
        table.insert(likedList, itemID)
        rest('PATCH', path..'/'..itemID, table.chain(contextTable, {direction = 1}))
        if disliked then
          item.statDislikes = item.statDislikes - 1
          table.removeItem(dislikedList, itemID)
        end
      end
    end
    ui.addIcon(icons.Like, iconSize, iconLikeAlign, liked and rgbm.colors.lime or rgbm.colors.white)
    if ui.itemHovered() then ui.setTooltip(string.format('赞 %d', item.statLikes)) end

    ui.sameLine(0, 4)
    if ui.button(string.format('     %d##dislikes', item.statDislikes)) then
      if disliked then
        item.statDislikes = item.statDislikes - 1
        table.removeItem(dislikedList, itemID)
        rest('PATCH', path..'/'..itemID, contextTable)
      else
        item.statDislikes = item.statDislikes + 1
        table.insert(dislikedList, itemID)
        rest('PATCH', path..'/'..itemID, table.chain(contextTable, {direction = -1}))
        if liked then
          item.statLikes = item.statLikes - 1
          table.removeItem(likedList, itemID)
        end
      end
    end
    ui.addIcon(icons.Dislike, iconSize, iconDislikeAlign, disliked and rgbm.colors.red or rgbm.colors.white)
    if ui.itemHovered() then ui.setTooltip(string.format('踩 %d', item.statDislikes)) end
  end

  local function commentsBlock()
    local item = discussingItem
    local comment = discussingComments[item.setupID] or ''
    local comments = refreshComments()
    if not comments then
      ui.drawLoadingSpinner(ui.windowSize() / 2 - 20, ui.windowSize() / 2 + 20)
      return
    end

    if type(comments) == 'string' then
      ui.text('无法加载评论')
      ui.text(comments)
      return
    end

    ui.childWindow('commentsScroll', ui.availableSpace():sub(vec2(0, 40)), function ()
      ui.offsetCursorY(8)
      if #comments == 0 then
        ui.textDisabled('暂无评论')
      end
      for i, v in ipairs(comments) do
        commentSize.y = commentHeights[v.commentID] or commentDefaultHeight
        if ui.areaVisible(commentSize) then
          if i == #comments then
            loadMoreComments()
          end
          local y = ui.getCursorY()
          ui.pushID(v.commentID)
          local disliked = v.statDislikes > v.statLikes + 1
          if disliked then ui.pushStyleVarAlpha(0.5) end
          ui.pushFont(ui.Font.Small)
          if v.userID == ownUserID then ui.pushStyleColor(ui.StyleColor.Text, ownColor) end
          ui.text(v.userName)
          if v.userID == ownUserID then ui.popStyleColor() end
          ui.sameLine(0, 0)
          ui.text(string.format(' • %s', os.date('%Y/%m/%d %H:%M', v.createdDate)))
          ui.popFont()
          ui.offsetCursorY(-2)

          local mention = string.find(v.data, '@'..storage.userName, 1, true)
          if mention then
            ui.setNextTextSpanStyle(mention, mention + 1 + #storage.userName, ownColor, true)
          end
          ui.textWrapped(v.data)

          ui.pushFont(ui.Font.Small)
          if ui.button('     回复') then
            comment = '@'..v.userName..' '..comment
          end
          ui.addIcon(ui.Icons.Undo, iconSize, iconAlign)

          ui.sameLine(0, 4)
          likeButtons('comment-likes', v, likedComments, dislikedComments, v.commentID, {setupID = item.setupID})

          if v.userID == ownUserID then
            ui.sameLine(0, 4)
            if ui.button('     删除') then
              removeComment(v.commentID, true)
              item.statComments = item.statComments - 1
            end
            ui.addIcon(ui.Icons.Delete, iconSize, iconAlign)
          end
          ui.popFont()

          if disliked then ui.popStyleVar() end
          ui.popID()
          ui.offsetCursorY(12)
          commentHeights[v.commentID] = ui.getCursorY() - y
        else
          ui.offsetCursorY(commentSize.y)
        end
      end
      if scrollCommentsDown then
        ui.setScrollY(1e9, false, true)
      end
    end)

    local _, submitted
    comment, _, submitted = ui.inputText('写评论…', comment, ui.InputTextFlags.Placeholder)
    if ui.isWindowAppearing() or scrollCommentsDown then
      ui.setKeyboardFocusHere(-1)
      if #comments == commentsTotalCount or ui.windowScrolling() then
        scrollCommentsDown = false
      end
    end
    ui.sameLine(0, 4)
    local canSend = #comment:trim() > 0 and not currentlySubmittingComment and sessionID ~= nil
    if (ui.button('发送', vec2(ui.availableSpaceX(), 0), canSend and 0 or ui.ButtonFlags.Disabled) or submitted) and canSend then
      currentlySubmittingComment = true
      rest('POST', 'comments', {setupID = item.setupID, userName = storage.userName, data = comment:trim()}, function (response)
        currentlySubmittingComment = false
        ui.toast(ui.Icons.Settings, '已发布评论', function ()
          removeComment(response.commentID)
          item.statComments = item.statComments - 1
        end)
        listOfComments = nil
        discussingComments[item.setupID] = ''
        item.statComments = item.statComments + 1
      end, function (err)
        currentlySubmittingComment = false
        ui.toast(ui.Icons.Warning, '发布评论失败：'..err)
      end)
    end
    if ui.itemHovered() and sessionID == nil then
      ui.setTooltip(sessionError or '正在连接…')
    end
    discussingComments[item.setupID] = comment
  end

  ---@class Exchange
  local instance = {}

  ---Reload the list (for example, after changing something `params.filter` depends on).
  function instance:refresh()
    listOfItems = nil
  end

  ---Sends a request to the server with the session (waits for one if needed): JSON in and out, errors as strings.
  ---@param method string
  ---@param url string @Relative to the endpoint, like 'tags'.
  ---@param data table?
  ---@param callback fun(response: any, headers: table)?
  ---@param errorHandler fun(err: string)?
  function instance:rest(method, url, data, callback, errorHandler)
    rest(method, url, data, callback, errorHandler)
  end

  ---True once a session is ready.
  function instance:ready()
    return sessionID ~= nil
  end

  ---Draws the list in the current window.
  function instance:window()
    local items = refreshItems()
    if not items then
      ui.drawLoadingSpinner(ui.windowSize() / 2 - 20, ui.windowSize() / 2 + 20)
      return
    end

    if type(items) == 'string' then
      ui.pushAlignment(true)
      ui.text('加载列表失败')
      ui.text(items)
      ui.setNextItemIcon(ui.Icons.Restart)
      if ui.button('重试', vec2(-0.1, 0)) then
        listOfItems = nil
      end
      ui.popAlignment()
      return
    end

    ui.alignTextToFramePadding()
    if authorUsernameFilter ~= '' then
      if ui.button('    返回') then
        authorUsernameFilter = ''
        listOfItems = nil
        return
      end
      ui.addIcon(ui.Icons.ArrowLeft, iconSize, iconAlign, rgbm.colors.white)
      ui.sameLine()
      local n = string.format('共 %d 份%s，作者 %s', itemsTotalCount, nounFor(itemsTotalCount), authorUsernameFilter)
      if authorUsernameFilter == storage.userName then
        local f = string.find(n, authorUsernameFilter, 1, true)
        if f then
          ui.setNextTextSpanStyle(f, f + #authorUsernameFilter, ownColor)
        end
      end
      ui.header(n)
    elseif searchFilter ~= '' then
      if ui.button('    返回') then
        searchFilter = ''
        listOfItems = nil
        return
      end
      ui.addIcon(ui.Icons.ArrowLeft, iconSize, iconAlign, rgbm.colors.white)
      ui.sameLine()
      ui.header(string.format('共 %d 份%s匹配“%s”', itemsTotalCount, nounFor(itemsTotalCount), searchFilter))
    else
      ui.header(type(texts.listHeader) == 'function' and texts.listHeader(itemsTotalCount, nounFor(itemsTotalCount))
        or string.format(texts.listHeader or '共 %d 份适用的%s', itemsTotalCount, nounFor(itemsTotalCount)))
    end

    ui.pushFont(ui.Font.Small)
    ui.sameLine(0, 0)
    if ui.availableSpaceX() < 144 then
      ui.newLine(0)
    end
    ui.offsetCursorX(ui.availableSpaceX() - 144)
    ui.setNextItemWidth(120)
    ui.combo('##sort', (sortOrders[storage.setupsOrder] or sortOrders[1])[1], ui.ComboFlags.HeightLarge, function ()
      ui.pushFont(ui.Font.Main)
      if params.menu then
        params.menu(instance)
        ui.offsetCursorY(12)
      end
      ui.header('排序')
      ui.offsetCursorY(4)
      for i, v in ipairs(sortOrders) do
        if ui.selectable(v[1], i == storage.setupsOrder) then
          storage.setupsOrder = i
          listOfItems = nil
        end
      end
      ui.offsetCursorY(12)
      ui.header('搜索')
      local updated, _, enter = ui.inputText('名称或作者', searchFilter, bit.bor(ui.InputTextFlags.Placeholder, ui.InputTextFlags.CtrlEnterForNewLine))
      if enter then
        searchFilter = updated
        listOfItems = nil
      end
      ui.popFont()
    end)
    ui.sameLine(0, 4)
    if ui.button('…') then
      ui.popup(function ()
        ui.text('你的名称：'..storage.userName)
        if ui.selectable('修改名称', false) then
          ui.modalPrompt('修改名称', '新名称', storage.userName, function (newName)
            if not newName or #newName:trim() == 0 then return end
            rest('POST', 'user', { userName = newName:trim() }, function ()
              ui.toast(ui.Icons.Confirm, '已更改名称')
              storage.userName = newName:trim()
              listOfItems = nil
            end, function (err)
              ui.toast(ui.Icons.Warning, '更名失败：'..err)
            end)
          end)
        end
        if ui.itemHovered() then
          ui.setTooltip('更名后，你已发布内容的署名也会一并更新')
        end
        ui.separator()
        if ui.selectable('我的%s…' % nounMany) then
          authorUsernameFilter = storage.userName
          listOfItems = nil
        end
      end, {position = ui.windowPos() + ui.itemRectMin() + vec2(0, 20)})
    end
    ui.popFont()

    ui.childWindow('scroll', ui.availableSpace():sub(vec2(0, 40)), function ()
      ui.offsetCursorY(8)
      if #items == 0 then
        ui.textDisabled(textOf(texts.empty) or '暂无适用的%s。' % nounMany)
        return
      end
      local f = 1 + math.floor(ui.getScrollY() / itemSize.y)
      local t = 1 + math.floor((ui.getScrollY() + ui.windowHeight()) / itemSize.y)
      if t > #items then
        loadMoreItems()
      end
      for i = f, math.min(t, #items) do
        local v = items[i] ---@type ExchangeItem
        if v then
          ui.setCursorY(itemSize.y * (i - 1))
          local y = ui.getCursorY()
          ui.pushID(v.setupID)

          local disliked = v.statDislikes > v.statLikes + 1
          if disliked then ui.pushStyleVarAlpha(0.5) end

          ui.beginGroup()

          ui.pushFont(ui.Font.Title)
          ui.text(v.name:trim())
          ui.popFont()
          ui.pushFont(ui.Font.Small)

          if authorUsernameFilter == '' then
            ui.sameLine(0, 0)
            ui.offsetCursorY(10)
            ui.text(' 作者 ')
            ui.sameLine(0, 0)
            if v.userID == ownUserID then ui.pushStyleColor(ui.StyleColor.Text, ownColor) end
            ui.text(v.userName)
            if ui.itemHyperlink(v.userID == ownUserID and ownColor or rgbm.colors.white) then
              authorUsernameFilter = v.userName
              listOfItems = nil
            end
            if v.userID == ownUserID then ui.popStyleColor() end
            ui.offsetCursorY(-10)
          end

          local rows = params.itemRows and params.itemRows(v, authorUsernameFilter ~= '')
          if rows then
            for _, row in ipairs(rows) do
              ui.text(row[1])
              ui.sameLine(80)
              if row[3] then ui.pushStyleColor(ui.StyleColor.Text, ownColor) end
              ui.textWrapped(row[2])
              if row[3] then ui.popStyleColor() end
            end
          end

          ui.text('发布时间')
          ui.sameLine(80)
          ui.text(tostring(os.date('%Y/%m/%d %H:%M', v.createdDate)))

          ui.text('下载次数')
          ui.sameLine(80)
          ui.text(v.statDownloads)

          ui.endGroup()
          if params.itemTooltip and ui.itemHovered() then
            local tooltip = getItemTooltip(v)
            ui.pushStyleVar(ui.StyleVar.Alpha, 1)
            ui.setTooltip(tooltip and v.name:trim()..'\n\n'..tooltip or v.name:trim())
            ui.popStyleVar()
          end

          if params.canApply(v) then
            if ui.button('     应用', not currentlyApplying and 0 or ui.ButtonFlags.Disabled) then
              applyItem(v)
            end
            ui.addIcon(icons.Download, iconSize, iconAlign)
            if ui.itemHovered() then
              ui.pushStyleVar(ui.StyleVar.Alpha, 1)
              ui.setTooltip(textOf(texts.applyTooltip, v)
                or '%s会立即应用，也可撤销。可通过右键菜单下载%s。' % {capitalize(nounOne), nounOne})
              ui.popStyleVar()
            end
            ui.pushStyleVar(ui.StyleVar.Alpha, 1)
            if ui.itemClicked(ui.MouseButton.Right, true) then
              ui.popup(function ()
                if ui.selectable('下载', downloadedAsFiles[v.setupID]) then
                  downloadItem(v)
                end
              end)
            end
            ui.popStyleVar()
          else
            if ui.button('下载', downloadedAsFiles[v.setupID] and ui.ButtonFlags.Active or not currentlyApplying and 0 or ui.ButtonFlags.Disabled) then
              downloadItem(v)
            end
            local tooltip = textOf(texts.downloadTooltip, v)
            if tooltip and ui.itemHovered() then
              ui.pushStyleVar(ui.StyleVar.Alpha, 1)
              ui.setTooltip(tooltip)
              ui.popStyleVar()
            end
          end

          ui.sameLine(0, 4)
          likeButtons('likes', v, likedItems, dislikedItems, v.setupID, {[scopeKey] = v[scopeKey]})

          ui.sameLine(0, 4)
          if ui.button(string.format('     %d##comments', v.statComments)) then
            if discussingItem == v then
              discussingItem = nil
            else
              discussingItem = v
              listOfComments = nil
              listOfCommentsPrev = nil
              local closeCounter = 0
              ui.popup(function ()
                if discussingItem ~= v or closeCounter > 1 then
                  ui.closePopup()
                  return
                end
                -- With children: pressing the list's scrollbar or a button in it focuses that child window
                if not ui.windowFocused(ui.FocusedFlags.ChildWindows) then
                  closeCounter = closeCounter + 1
                else
                  closeCounter = 0
                end
                commentsBlock()
              end, {
                size = {initial = vec2(400, 280)},
                position = ui.itemRectMin() + ui.windowPos() + vec2(0, 20 - ui.getScrollY()),
                padding = vec2(12, 0),
                title = '评论（'..v.name:trim()..' 作者 '..v.userName..')',
                backgroundColor = ui.styleColor(ui.StyleColor.PopupBg),
                flags = ui.WindowFlags.NoCollapse,
                onClose = function ()
                  if discussingItem == v then
                    discussingItem = nil
                  end
                end
              })
            end
          end
          ui.addIcon(icons.Comments, iconSize, iconAlign)
          if ui.itemHovered() then
            ui.pushStyleVar(ui.StyleVar.Alpha, 1)
            ui.setTooltip(string.format('评论 %d', v.statComments))
            ui.popStyleVar()
          end

          if v.userID == ownUserID then
            ui.sameLine(0, 4)
            if ui.button('     删除') then
              removeItem(v.setupID, true)
            end
            ui.addIcon(ui.Icons.Delete, iconSize, iconAlign)
          end

          ui.popFont()

          if disliked then ui.popStyleVar() end

          ui.offsetCursorY(12)
          ui.popID()
          itemSize.y = ui.getCursorY() - y
        end
      end
      ui.setMaxCursorY(8 + math.max(itemsTotalCount, #items) * itemSize.y)
    end)

    ui.offsetCursorY(12)
    ui.setNextItemIcon(share.icon or ui.Icons.ListAlt)
    if ui.button(share.label, vec2(ui.availableSpaceX(), 0), sessionID ~= nil and not currentlySharing and 0 or ui.ButtonFlags.Disabled) then
      openShareDialog()
    end
    if ui.itemHovered() and (sessionID == nil or currentlySharing) then
      ui.setTooltip(currentlySharing and '正在分享…' or sessionError or '正在连接…')
    end
  end

  return instance
end

return Exchange
