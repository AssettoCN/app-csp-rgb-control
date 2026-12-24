--[[
  RGB Exchange: zone presets for Setup Exchange’s shared client (lib/exchange.lua, copied from SetupExchange by
  pack.jsh, don’t edit it here).
]]

local Exchange = require('lib/exchange')

local mainTrackID = '_'
local storage = ac.storage { userName = '', setupsOrder = 1 }

---@type {targetName: string?, dstDir: string, callbacks: {list: fun(): {filename: string, name: string}[], current: fun(): string, load: fun(data: string, name: string?), valid: fun(): boolean}}
local target

---Saves a downloaded preset to the exchange folder.
---@return string filename
---@return string serializedPreset
---@return string name
local function savePreset(data)
  local parsed = stringify.tryParse(data)
  if type(parsed) ~= 'table' or not parsed.name or not parsed.data or not io.isFileNameAcceptable(parsed.name) then
    error('预设已损坏')
  end
  local serialized = stringify(parsed.data)
  local filename = target.dstDir..'/'..parsed.name..'.lon'
  io.createDir(target.dstDir)
  io.save(filename, serialized, true)
  return filename, serialized, parsed.name
end

local instance ---@type Exchange?

local function getInstance()
  if not instance then
    instance = Exchange.new({
      endpoint = 'https://rgb.acstuff.club',
      storage = storage,
      noun = {'预设', '预设'},
      sessionTrackID = mainTrackID,
      scopeKey = 'trackID',
      filter = function ()
        return {trackID = mainTrackID}
      end,
      shareFields = function ()
        return {carID = ac.getCarID(0), trackID = mainTrackID}
      end,
      canApply = function (item)
        return item.trackID == mainTrackID and target.targetName ~= nil
      end,
      apply = function (item, data)
        local callbacks = target.callbacks
        local previous = callbacks.current()
        local filename, serialized, name = savePreset(data)
        callbacks.load(serialized, name)
        return function ()
          callbacks.load(previous)
          io.deleteFile(filename)
        end
      end,
      download = function (item, data)
        local filename = savePreset(data)
        return '已加载预设', function ()
          io.deleteFile(filename)
        end
      end,
      texts = {
        listHeader = '%d %s',
        empty = '暂无共享预设。',
        applyTooltip = function ()
          return '预设会立即应用到“%s”，也可撤销。可通过右键菜单下载预设。' % target.targetName
        end,
        downloadTooltip = '这些预设适用于其他赛道，可先下载，留待下次比赛使用。',
      },
      share = {
        label = '分享预设',
        icon = ui.Icons.ListAlt,
        selectText = '选择要分享的预设',
        emptyText = '没有可分享的预设。可用内置编辑器创建并保存预设。',
        list = function ()
          return table.map(target.callbacks.list(), function (item)
            return {
              name = item.name,
              export = function (name)
                local e = stringify.tryParse(io.load(item.filename))
                if type(e) ~= 'table' then
                  error('预设已损坏')
                end
                return stringify({data = e, name = name}, true)
              end
            }
          end)
        end,
      },
    })
  end
  return instance
end

local exchange = {}

function exchange.open(targetName, dstDir, callbacks)
  target = {targetName = targetName, dstDir = dstDir, callbacks = callbacks}
  local ex = getInstance()
  ui.popup(function ()
    if not callbacks.valid() then
      ui.closePopup()
    end
    ex:window()
  end, {
    title = 'RGB 预设交换',
    size = { min = vec2(200, 240), initial = vec2(320, 400) },
  })
end

return exchange
