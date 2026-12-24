local registerCondition = require('src/glow').registerCondition
local sim = ac.getSim()
local data = require('src/data')

local function combo(values, cfg, key)
  key = key or 'target'
  ui.combo('##'..key, values[cfg[key]], function ()
    local sorted = table.map(values, function (item, index) return {index, item} end)
    table.sort(sorted, function (a, b) return a[1] > b[1] end)
    for _, v in ipairs(sorted) do
      if ui.selectable(v[2], v[1] == cfg[key]) then
        cfg[key] = v[1]
      end
    end
  end)
end

local cmpE = {'<', '≤', '=', '≥', '>'}
local cmpV = {'<', '≤', '≈', '≥', '>'}

local function roughlySame(v1, v2)
  return math.floor(v1 + 0.5) == math.floor(v2 + 0.5)
end

---@generic T : {cmp: integer, value: number}
---@param attributes GlowAttributes
---@param slider {mult: number, add: number, min: number, max: number, label: string, format: string, formatMap: table<integer, string>, exact: boolean, settings: fun(cfg: T)}
---@param defaults T
---@param accessor fun(cfg: T, info: CarInfo): number, nil|boolean|number
local function registerNumerical(attributes, slider, defaults, accessor)
  attributes.description = '%s高于或低于设定阈值，可切换比较方向' % attributes.description
  local cmpT = slider.exact and cmpE or cmpV
  slider = table.assign({ mult = 1, add = 0, label = '数值', format = '%.0f', min = 0, max = 100 }, slider)
  registerCondition(attributes, table.assign({ cmp = 4, value = 0 }, defaults),
  function (cfg)
    ui.setNextItemWidth(40)
    ui.combo('##a', cmpT[cfg.cmp], function ()
      for i = 1, #cmpT do
        if ui.selectable(cmpT[i], i == cfg.cmp) then cfg.cmp = i end
      end
    end)
    ui.sameLine(0, 0)
    ui.setNextItemWidth(120)
    local mapped = slider.formatMap and slider.formatMap[math.round(cfg.value)]
    cfg.value = ui.slider('##l', cfg.value or 0, slider.min, slider.max, mapped
      and string.format('%s: %s', slider.label, mapped)  
      or string.format('%s: %s', slider.label, slider.format))
    if slider.settings then
      slider.settings(cfg)
    end
  end,
  function (cfg, info)
    local c1, c2 = accessor(cfg, info)
    local actualV, targetV = c1 * slider.mult + slider.add, cfg.value or 0
    if c2 and slider.max == targetV and slider.formatMap[math.round(targetV)] then targetV = type(c2) == 'number' and c2 or actualV end
    if cfg.cmp == 1 then return actualV < targetV end
    if cfg.cmp == 2 then return actualV <= targetV or roughlySame(actualV, targetV) end
    if cfg.cmp == 4 then return actualV >= targetV or roughlySame(actualV, targetV) end
    if cfg.cmp == 5 then return actualV > targetV end
    return roughlySame(actualV, targetV)
  end,
  function (cfg)
    local mapped = slider.formatMap and slider.formatMap[math.round(cfg.value)]
    return string.format('%s %s', cmpT[cfg.cmp], mapped or slider.format % (cfg.value or 0))
  end)
end

-- Game switches

local inputMethods = {
  [ac.UserInputMode.Wheel] = '方向盘',
  [ac.UserInputMode.Gamepad] = '手柄',
  [ac.UserInputMode.Keyboard] = '键盘',
}
registerCondition({ key = 'online', group = '游戏', name = '在线比赛', description = '当前为在线比赛' },
  {}, nil, function () return sim.isOnlineRace end)
registerCondition({ key = 'replay', group = '游戏', name = '正在播放回放', description = '游戏正在播放回放' },
  {}, nil, function () return sim.isReplayActive end)
registerCondition({ key = 'mainMenu', group = '游戏', name = '在主菜单中', description = '主菜单已打开' },
  {}, nil, function () return sim.isInMainMenu end)
registerCondition({ key = 'paused', group = '游戏', name = '已暂停', description = '游戏已暂停' },
  {}, nil, function () return sim.isPaused end)
registerCondition({ key = 'results', group = '游戏', name = '正在查看成绩', description = '场次已结束，正在显示成绩' },
  {}, nil, function () return sim.isLookingAtSessionResults end)
registerCondition({ key = 'input', group = '游戏', name = '输入设备是…', description = '当前输入设备' },
  { target = ac.UserInputMode.Wheel }, function (cfg) combo(inputMethods, cfg) end,
  function (cfg) print(sim.inputMode) return sim.inputMode == cfg.target end, function (cfg) return inputMethods[cfg.target] end)
registerCondition({ key = 'mouseSteering', group = '游戏', name = '鼠标转向', description = '正在使用鼠标转向' },
  {}, nil, function () return sim.isMouseSteeringActive end)
registerNumerical({ key = 'ping', group = '游戏', name = '网络延迟…', description = '你的网络延迟' },
  { label = '延迟', format = '%.0f ms', max = 100 }, {}, function (cfg, info) return info.state.ping end)
registerCondition({ key = 'chat', group = '游戏', name = '有未读聊天消息', description = '有未读聊天消息时触发' },
  {}, nil, function () return ac.getUnreadChatMessages() > 0 end)

-- Session switches

local sessionTypes = {
  [ac.SessionType.Practice] = '练习',
  [ac.SessionType.Qualify] = '排位赛',
  [ac.SessionType.Race] = '正赛',
  [ac.SessionType.Hotlap] = '热圈',
  [ac.SessionType.TimeAttack] = '计时挑战',
  [ac.SessionType.Drift] = '漂移',
  [ac.SessionType.Drag] = '直线竞速',
  [ac.SessionType.Undefined] = '未知',
}
local flagTypes = {
  [ac.FlagType.None] = '无',
  [ac.FlagType.Start] = '发车',
  [ac.FlagType.Caution] = '警告',
  [ac.FlagType.Slippery] = '路面湿滑',
  [ac.FlagType.PitLaneClosed] = '维修区关闭',
  [ac.FlagType.Stop] = '停车',
  [ac.FlagType.SlowVehicle] = '慢车',
  [ac.FlagType.Ambulance] = '救护车',
  [ac.FlagType.ReturnToPits] = '返回维修区',
  [ac.FlagType.MechanicalFailure] = '机械故障',
  [ac.FlagType.Unsportsmanlike] = '违反体育精神',
  [ac.FlagType.StopCancel] = '解除停车',
  [ac.FlagType.FasterCar] = '后方快车',
  [ac.FlagType.Finished] = '比赛结束',
  [ac.FlagType.OneLapLeft] = '最后一圈',
  [ac.FlagType.SessionSuspended] = '场次暂停',
  [ac.FlagType.Code60] = 'Code 60 限速',
}
registerCondition({ key = 'session', group = '场次', name = '场次类型是…', description = '当前场次类型' },
  { target = ac.SessionType.Race }, function (cfg) combo(sessionTypes, cfg) end,
  function (cfg) return sim.raceSessionType == cfg.target end, function (cfg) return sessionTypes[cfg.target] end)
registerCondition({ key = 'started', group = '场次', name = '场次已开始', description = '当前场次已经开始' },
  {}, nil, function () return sim.isSessionStarted end)
registerCondition({ key = 'ended', group = '场次', name = '场次已结束', description = '当前场次已经结束' },
  {}, nil, function () return sim.isSessionFinished end)
registerCondition({ key = 'flag', group = '场次', name = '赛旗是…', description = '当前赛旗类型' },
  { target = ac.FlagType.FasterCar }, function (cfg) combo(flagTypes, cfg) end,
  function (cfg) return sim.raceFlagType == cfg.target end, function (cfg) return flagTypes[cfg.target] end)
registerNumerical({ key = 'timeToStart', group = '场次', name = '距开始的时间…', description = '距当前场次开始的时间' },
  { label = '时间', format = '%.1f s', max = 60 }, { value = 5 }, function () return math.max(0, sim.timeToSessionStart / 1e3) end)
registerNumerical({ key = 'timeSinceStart', group = '场次', name = '开始后经过的时间…', description = '当前场次已进行的时间' },
  { label = '时间', format = '%.1f s', max = 60 }, { value = 5 }, function () return math.max(0, -sim.timeToSessionStart / 1e3) end)
registerNumerical({ key = 'timeToEnd', group = '场次', name = '距结束的时间…', description = '距当前场次结束的时间' },
  { label = '时间', format = '%.1f s', max = 60 }, { value = 5 }, function () return math.max(0, sim.sessionTimeLeft / 1e3) end)

-- Condition switches

local weatherTypes = {
  [ac.WeatherType.LightThunderstorm] = '弱雷暴',
  [ac.WeatherType.Thunderstorm] = '雷暴',
  [ac.WeatherType.HeavyThunderstorm] = '强雷暴',
  [ac.WeatherType.LightDrizzle] = '微毛毛雨',
  [ac.WeatherType.Drizzle] = '毛毛雨',
  [ac.WeatherType.HeavyDrizzle] = '强毛毛雨',
  [ac.WeatherType.LightRain] = '小雨',
  [ac.WeatherType.Rain] = '下雨',
  [ac.WeatherType.HeavyRain] = '大雨',
  [ac.WeatherType.LightSnow] = '小雪',
  [ac.WeatherType.Snow] = '下雪',
  [ac.WeatherType.HeavySnow] = '大雪',
  [ac.WeatherType.LightSleet] = '小雨夹雪',
  [ac.WeatherType.Sleet] = '雨夹雪',
  [ac.WeatherType.HeavySleet] = '大雨夹雪',
  [ac.WeatherType.Clear] = '晴朗',
  [ac.WeatherType.FewClouds] = '少云',
  [ac.WeatherType.ScatteredClouds] = '零散云',
  [ac.WeatherType.BrokenClouds] = '多云',
  [ac.WeatherType.OvercastClouds] = '阴天',
  [ac.WeatherType.Fog] = '雾',
  [ac.WeatherType.Mist] = '薄雾',
  [ac.WeatherType.Smoke] = '烟',
  [ac.WeatherType.Haze] = '霾',
  [ac.WeatherType.Sand] = '扬沙',
  [ac.WeatherType.Dust] = '浮尘',
  [ac.WeatherType.Squalls] = '飑风',
  [ac.WeatherType.Tornado] = '龙卷风',
  [ac.WeatherType.Hurricane] = '飓风',
  [ac.WeatherType.Cold] = '寒冷',
  [ac.WeatherType.Hot] = '炎热',
  [ac.WeatherType.Windy] = '大风',
  [ac.WeatherType.Hail] = '冰雹',
}
registerCondition({ key = 'weather', group = '天气', name = '天气是…', description = '当前天气类型' },
  { target = ac.WeatherType.Clear }, function (cfg) combo(weatherTypes, cfg) end,
  function (cfg) return sim.weatherType == cfg.target end, function (cfg) return weatherTypes[cfg.target] end)
registerNumerical({ key = 'rain', group = '天气', name = '降雨量…', description = '降雨强度' },
  { label = '降雨', format = '%.0f', mult = 100 }, {}, function () return sim.rainIntensity end)
registerNumerical({ key = 'wetness', group = '天气', name = '赛道湿度…', description = '赛道湿度' },
  { label = '湿度', format = '%.0f', mult = 100 }, {}, function () return sim.rainWetness end)
registerNumerical({ key = 'water', group = '天气', name = '赛道积水…', description = '赛道的积水程度' },
  { label = '积水', format = '%.0f', mult = 100 }, {}, function () return sim.rainWater end)

-- View switches

registerCondition({ key = 'vr', group = '视角', name = '使用 VR', description = '正在使用 VR 渲染' },
  {}, nil, function () return sim.isVRMode end)
registerCondition({ key = 'interior', group = '视角', name = '车内视角', description = '当前镜头位于车内' },
  {}, nil, function () return sim.isFocusedOnInterior end)
registerCondition({ key = 'focusedcar', group = '视角', name = '附近有当前关注的车辆', description = '附近有当前关注的车辆，赛道镜头下不生效' },
  {}, nil, function () return sim.closelyFocusedCar ~= -1 end)

local cameraModes = {
  [ac.CameraMode.Cockpit] = '第一人称视角',
  [ac.CameraMode.Drivable] = '驾驶视角',
  [ac.CameraMode.OnBoardFree] = 'F5 镜头',
  [ac.CameraMode.Car] = 'F6 镜头',
  [ac.CameraMode.Track] = '赛道镜头',
  [ac.CameraMode.Free] = '自由镜头',
  [ac.CameraMode.Start] = '起步镜头',
}
registerCondition({ key = 'camera', group = '视角', name = '镜头类型是…', description = '当前镜头模式与所选模式一致' },
  { target = ac.CameraMode.Cockpit }, function (cfg) combo(cameraModes, cfg) end,
  function (cfg) return sim.cameraMode == cfg.target end, function (cfg) return cameraModes[cfg.target] end)

-- Car switches

local helperState = {
  [1] = '已配备',
  [2] = '已启用',
  [3] = '有配备但已停用',
  [4] = '正在工作',
}
local drsState = {
  [1] = '已配备',
  [2] = '有配备且可用',
  [3] = '有配备但不可用',
  [4] = '正在生效',
}
registerCondition({ key = 'pitstop', group = '车辆', name = '在维修位', description = '车辆目前位于维修位' },
  {}, nil, function (cfg, info) return info.state.isInPit end)
registerCondition({ key = 'pitlane', group = '车辆', name = '在维修区通道', description = '车辆目前位于维修区通道' },
  {}, nil, function (cfg, info) return info.state.isInPitlane end)
registerCondition({ key = 'ai', group = '车辆', name = '由 AI 驾驶', description = '车辆正由 AI 驾驶' },
  {}, nil, function (cfg, info) return info.state.isAIControlled end)
registerCondition({ key = 'lights', group = '车辆', name = '前照灯已开启', description = '前照灯已开启' },
  {}, nil, function (cfg, info) return info.state.headlightsActive end)
registerCondition({ key = 'horn', group = '车辆', name = '正在鸣笛', description = '正在鸣笛' },
  {}, nil, function (cfg, info) return info.state.hornActive end)
registerCondition({ key = 'hazards', group = '车辆', name = '双闪已开启', description = '双闪已开启' },
  {}, nil, function (cfg, info) return info.state.hazardLights end)
registerCondition({ key = 'limiter', group = '车辆', name = '达到转速限制', description = '发动机转速限制已触发' },
  {}, nil, function (cfg, info) return info.state.isEngineLimiterOn end)
registerCondition({ key = 'gearGrinding', group = '车辆', name = '变速箱打齿', description = '变速箱正在打齿' },
  {}, nil, function (cfg, info) return info.state.isGearGrinding end)
registerCondition({ key = 'flames', group = '车辆', name = '排气喷火', description = '车辆排气正在喷火' },
  {}, nil, function (cfg, info) return info.state.anyFlamesActive end)
registerCondition({ key = 'kersCharging', group = '车辆', name = 'KERS 正在充电', description = 'KERS 正在回收能量' },
  {}, nil, function (cfg, info) return info.state.kersCharging end)
registerCondition({ key = 'kersButtonPressed', group = '车辆', name = '已按下 KERS 按钮', description = 'KERS 按钮当前按下' },
  {}, nil, function (cfg, info) return info.state.kersButtonPressed end)
registerCondition({ key = 'collision', group = '车辆', name = '正在碰撞', description = '车辆正在发生碰撞' },
  {}, nil, function (cfg, info) return info.state.collisionDepth > 0 end)
registerCondition({ key = 'abs', group = '车辆', name = 'ABS 状态…', description = 'ABS 处于指定状态' },
  { target = 2 }, function (cfg) combo(helperState, cfg) end,
  function (cfg, info)
    if cfg.target == 1 then return info.state.absModes ~= 0 end
    if cfg.target == 2 then return info.state.absMode ~= 0 end
    if cfg.target == 3 then return info.state.absMode == 0 and info.state.absModes ~= 0 end
    if cfg.target == 4 then return info.state.absInAction end
    return false
  end, 
  function (cfg) return helperState[cfg.target] end)
registerCondition({ key = 'tc', group = '车辆', name = '牵引力控制状态…', description = '牵引力控制处于指定状态' },
  { target = 2 }, function (cfg) combo(helperState, cfg) end,
  function (cfg, info)
    if cfg.target == 1 then return info.state.tractionControlModes ~= 0 end
    if cfg.target == 2 then return info.state.tractionControlMode ~= 0 end
    if cfg.target == 3 then return info.state.tractionControlMode == 0 and info.state.tractionControlModes ~= 0 end
    if cfg.target == 4 then return info.state.tractionControlInAction end
    return false
  end, 
  function (cfg) return helperState[cfg.target] end)
registerCondition({ key = 'drs', group = '车辆', name = 'DRS 状态…', description = 'DRS 处于指定状态' },
  { target = 2 }, function (cfg) combo(drsState, cfg) end,
  function (cfg, info)
    if cfg.target == 1 then return info.state.drsPresent end
    if cfg.target == 2 then return info.state.drsPresent and info.state.drsAvailable end
    if cfg.target == 3 then return info.state.drsPresent and not info.state.drsAvailable end
    if cfg.target == 4 then return info.state.drsActive end
    return false
  end, 
  function (cfg) return drsState[cfg.target] end)
registerNumerical({ key = 'engineLife', group = '车辆', name = '发动机损伤…', description = '发动机损伤' },
  { mult = -0.1, add = 100, label = '损伤', format = '%.0f%%' }, {}, function (cfg, info) return info.state.engineLifeLeft end)
registerNumerical({ key = 'speed', group = '车辆', name = '车速…', description = '车辆速度' },
  { label = '速度', format = '%.0f km/h', max = 300 }, {}, function (cfg, info) return info.state.speedKmh end)
registerNumerical({ key = 'gear', group = '车辆', name = '挡位…', description = '当前挡位' },
  { label = '挡位', format = '%.0f', formatMap = {[-1] = 'R', [0] = 'N', [9] = '最高挡'}, min = -1, max = 9, exact = true }, {}, function (cfg, info) return info.state.gear, info.state.gear == info.state.gearCount end)
registerNumerical({ key = 'fuel', group = '车辆', name = '油量…', description = '油量' },
  { label = '油量', format = '%.0f L', max = 100, formatMap = {[100] = '警告'} }, {}, function (cfg, info) return info.state.fuel, info.fuelWarning end)
registerNumerical({ key = 'plankWear', group = '车辆', name = '底板磨损…', description = '底板相对磨损程度' },
  { label = '磨损', format = '%.0f%%', mult = 100 }, {}, function (cfg, info) return info.state.maxRelativePlankWear end)
registerNumerical({ key = 'tyreWear', group = '车辆', name = '轮胎磨损…', description = '磨损最严重的轮胎的磨损程度' },
  { label = '磨损', format = '%.0f%%', mult = 100 }, {},
  function (cfg, info)
    local w = info.state.wheels
    return math.max(w[0].tyreWear, w[1].tyreWear, w[2].tyreWear, w[3].tyreWear)
  end)
registerNumerical({ key = 'brakeTemperature', group = '车辆', name = '刹车温度…', description = '温度最高的刹车温度' },
  { label = '温度', format = '%.0f°', mult = 999 }, {},
  function (cfg, info) 
    local w = info.state.wheels 
    return math.max(w[0].brakeTemperature, w[1].brakeTemperature, w[2].brakeTemperature, w[3].brakeTemperature) 
  end)
registerNumerical({ key = 'wheelsBlown', group = '车辆', name = '爆胎数量…', description = '完全爆胎的车轮数量' },
  { label = '车轮', format = '%.0f', formatMap = {[0] = '无'}, min = 0, max = 4, exact = true }, {}, 
  function (cfg, info)
    return (info.state.wheels[0].isBlown and 1 or 0) + (info.state.wheels[1].isBlown and 1 or 0) 
      + (info.state.wheels[2].isBlown and 1 or 0) + (info.state.wheels[3].isBlown and 1 or 0)
  end)
registerNumerical({ key = 'wheelsLocked', group = '车辆', name = '抱死车轮数量…', description = '行驶时抱死的车轮数量' },
  { label = '车轮', format = '%.0f', formatMap = {[0] = '无'}, min = 0, max = 4, exact = true }, {}, 
  function (cfg, info)
    local r = 0
    for i = 0, 3 do
      if math.abs(info.state.wheels[i].angularSpeed) < 0.1 and math.abs(info.state.wheels[i].speedDifference) > 50 then
        r = r + 1
      end
    end
    return r
  end)
registerNumerical({ key = 'bodyDirt', group = '车辆', name = '车身污渍…', description = '车身外部的污渍程度' },
  { label = '污渍', format = '%.0f%%', mult = 100 }, {}, function (cfg, info) return info.state.dirt end)
registerNumerical({ key = 'splinePosition', group = '车辆', name = '赛道进度…', description = '车辆在赛道样条线上的位置' },
  { label = '进度', format = '%.0f%%', mult = 100 }, {}, function (cfg, info) return info.state.splinePosition end)
registerNumerical({ key = 'gas', group = '车辆', name = '油门…', description = '油门踏板开度' },
  { label = '数值', format = '%.0f%%', mult = 100 }, {}, function (cfg, info) return info.state.gas end)
registerNumerical({ key = 'brake', group = '车辆', name = '刹车…', description = '刹车踏板行程' },
  { label = '数值', format = '%.0f%%', mult = 100 }, {}, function (cfg, info) return info.state.brake end)
registerNumerical({ key = 'handbrake', group = '车辆', name = '手刹…', description = '手刹拉动程度' },
  { label = '数值', format = '%.0f%%', mult = 100 }, {}, function (cfg, info) return info.state.handbrake end)
registerNumerical({ key = 'blindSpot', group = '车辆', name = '盲区…', description = '盲区内最近车辆的距离' },
  { label = '距离', format = '%.1f m', min = 1, max = 20, settings = function (cfg)
    cfg.side = ui.combo('##side', cfg.side, ui.ComboFlags.None, {'两侧', '左', '右'})
  end }, { side = 1 }, function (cfg, info) 
    local bl, br = ac.getCarBlindSpot(info.state.index)
    if cfg.side == 1 then bl = math.min(bl or math.huge, br or math.huge) end
    if cfg.side == 3 then bl = br end
    return bl or math.huge
  end)

-- Timing switches

registerNumerical({ key = 'wheelsOutside', group = '计时', name = '出界车轮…', description = '超出赛道允许范围的车轮数量' },
  { label = '车轮', format = '%.0f', formatMap = {[0] = '无'}, min = 0, max = 4, exact = true }, {}, function (cfg, info) return info.state.wheelsOutside end)
registerNumerical({ key = 'racePlace', group = '计时', name = '比赛名次…', description = '当前场次在排行榜上的名次' },
  { label = '名次', format = '%.0f', formatMap = {[1] = '第一名', [100] = '最后一名'}, min = 1, max = 100, exact = true }, {}, function (cfg, info) return info.state.racePosition, info.state.racePosition == sim.carsCount end)
registerCondition({ key = 'lapvalid', group = '计时', name = '当前圈有效', description = '当前圈有效' },
  {}, nil, function (cfg, info) return info.state.isLapValid end)
registerCondition({ key = 'lastlapvalid', group = '计时', name = '上一圈有效', description = '上一圈有效' },
  {}, nil, function (cfg, info) return info.state.isLastLapValid end)
registerCondition({ key = 'lastlapbest', group = '计时', name = '上一圈刷新个人最佳', description = '上一圈为个人最快圈' },
  {}, nil, function (cfg, info) return info.state.previousLapTimeMs > 0 and info.state.bestLapTimeMs == info.state.previousLapTimeMs end)
registerCondition({ key = 'lastlapbestest', group = '计时', name = '上一圈刷新全场最佳', description = '上一圈为全场最快圈' },
  {}, nil, function (cfg, info) return info.state.previousLapTimeMs > 0 and sim.bestLapTimeMs == info.state.previousLapTimeMs end)
registerCondition({ key = 'personalbest', group = '计时', name = '个人最佳即全场最佳', description = '个人最快圈也是全场最快圈' },
  {}, nil, function (cfg, info) return info.state.bestLapTimeMs > 0 and info.state.bestLapTimeMs == sim.bestLapTimeMs end)
registerCondition({ key = 'lastlap', group = '计时', name = '最后一圈', description = '当前为本场次的最后一圈' },
  {}, nil, function (cfg, info) 
    local s = ac.getSession(sim.currentSessionIndex)
    if not s then return false end
    if s.type == ac.SessionType.Race then
      if s.isTimedRace then
        return s.isOver
      else
        return info.state.lapCount >= s.laps - 1
      end
    else
      return s.isOver
    end
  end)