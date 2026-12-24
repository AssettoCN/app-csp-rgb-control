local registerGlow = require('src/glow').registerGlow
local sim = ac.getSim()
local data = require('src/data')
local Utils = require('src/utils')

local colorBlack = rgb(0.1, 0.1, 0.1)
registerGlow(
  {
    name = '赛旗',
    description = '响应黄旗（警告）、蓝旗（后方快车）或黑旗（处罚）',
    condition = '赛旗状态'
  },
  { yellow = true, blue = true, black = true, start = true, finish = true }, function(cfg)
    if ui.checkbox('发车灯', cfg.start) then cfg.start = not cfg.start end
    if ui.checkbox('黄旗（警告）', cfg.yellow) then cfg.yellow = not cfg.yellow end
    if ui.checkbox('蓝旗（后方快车）', cfg.blue) then cfg.blue = not cfg.blue end
    if ui.checkbox('黑旗（处罚）', cfg.black) then cfg.black = not cfg.black end
    if ui.checkbox('场次已结束', cfg.finish) then cfg.finish = not cfg.finish end
  end, function(cfg, info)
    if cfg.yellow and sim.raceFlagType == ac.FlagType.Caution then return rgb.colors.yellow end
    if cfg.blue and sim.raceFlagType == ac.FlagType.FasterCar then return rgb.colors.blue end
    if cfg.black and sim.raceFlagType == ac.FlagType.Stop then return colorBlack end
    if cfg.start and sim.timeToSessionStart > -1e3 then
      if sim.timeToSessionStart > 0 then
        return sim.timeToSessionStart < 6.7e3 and rgb.colors.red or rgb.colors.black
      else
        return os.preciseClock() * 3 % 1 > 0.5 and rgb.colors.green or rgb.colors.black
      end
    end
    if cfg.finish and info.state.isRaceFinished then
      return info.state.racePosition == 1
          and hsv(os.preciseClock() % 1 * 360, 1, 1):rgb()
          or rgb.new(math.abs(1 - 2 * (os.preciseClock() % 1)))
    end
  end)

registerGlow({
    name = '车辆状态',
    description = '显示倒车灯、双闪等车辆状态',
    condition = '倒车、双闪、转向灯、喇叭或排气喷火'
  },
  { horn = true, flames = true }, function(cfg)
    if ui.checkbox('喇叭', cfg.horn) then cfg.horn = not cfg.horn end
    if ui.checkbox('排气喷火', cfg.flames) then cfg.flames = not cfg.flames end
  end, function(cfg, info)
    if info.state.anyFlamesActive and cfg.flames then return rgb.colors.yellow end
    if info.state.hornActive and cfg.horn then return rgb(1, 0.5, 0.5) end
    local damaged = info.state.engineLifeLeft < 1
    if damaged or info.state.turningLeftLights or info.state.turningRightLights then
      if not info.state.turningLightsActivePhase then return rgb.colors.black end
      if info.state.hazardLights or damaged then return rgb.colors.orange end
      if info.state.turningLeftLights then return rgb.colors.black, rgb.colors.orange, rgb.colors.black end
      if info.state.turningRightLights then return rgb.colors.black, rgb.colors.black, rgb.colors.orange end
    end
    if info.state.gear < 0 then return rgb.colors.white end
  end)

registerGlow(
  { name = 'RPM', description = '转速灯', condition = '转速超过降挡阈值' },
  { smooth = false }, function(cfg)
    if ui.checkbox('平滑过渡颜色', cfg.smooth) then cfg.smooth = not cfg.smooth end
  end, function(cfg, info)
    local rpm = math.lerpInvSat(info.state.rpm, info.rpmDown, info.rpmUp)
    if rpm <= 0 then return nil end
    if rpm > 0.9 and (os.preciseClock() * 3 % 1 > 0.5) then return rgb.colors.black, nil, nil, 0 end
    local mix = math.saturateN(rpm * 2 + 1)
    if mix <= 0 then return nil end
    local colorShifting = cfg.smooth
        and hsv(90 * math.saturateN(1 - rpm), 1, 1):rgb()
        or (rpm > 0.6 and rgb.colors.red or rpm > 0.2 and rgb.colors.yellow or rgb.colors.lime)
    return colorShifting, nil, nil, rpm
  end)

local perfGradient = { rgb(1, 0, 0), rgb(1, 1, 1), rgb(0.5, 1, 0.5) }
registerGlow(
  {
    name = '圈速表现',
    description = '圈速提升时偏绿，变慢时偏红',
    condition = '有上一圈可供比较'
  },
  { fullSaturation = 1 }, function(cfg)
    cfg.fullSaturation = ui.slider('##0', cfg.fullSaturation, 0, 5, '达到最大饱和度的时间差 %.1f 秒')
  end, function(cfg, info)
    return Utils.sampleGradient(perfGradient,
      math.lerpInvSat(info.state.performanceMeter / math.max(cfg.fullSaturation, 0.001), -1, 1))
  end)

local lapsListenerSet = false
local lastLap, lastIllegal
local purple = rgb(1, 0.5, 1)
registerGlow(
  {
    name = '上一圈圈速提示色',
    description = '上一圈刷新最佳圈速时闪绿光或紫光，圈速无效时闪红光',
    condition = '刚完成一圈'
  },
  { invalidation = true }, function(cfg)
    if ui.checkbox('圈速无效时闪烁', cfg.invalidation) then
      cfg.invalidation = not cfg.invalidation
    end
  end, function(cfg, info)
    if not lapsListenerSet then
      lapsListenerSet = true
      ac.onLapCompleted(0, function (carIndex, lapTime, valid)
        if valid then
          lastLap = {lapTime, os.preciseClock() + 1}
        else
          lastLap = nil
        end
      end)
      ac.onMessage(function (title, description, type, time)
        if type == 'illegal' then
          lastIllegal = os.preciseClock() + 1
        end
      end)
    end
    if lastLap and lastLap[2] > os.preciseClock() then
      if lastLap[1] == sim.bestLapTimeMs then
        return purple
      end
      if lastLap[1] == info.state.bestLapTimeMs then
        return rgb.colors.lime
      end
    end
    if lastIllegal and lastIllegal > os.preciseClock() then
      return rgb.colors.red
    end
  end)

local hitsListenerSet
local recentHit
registerGlow(
  {
    name = '碰撞',
    description = '碰撞时短暂闪红光',
    condition = '刚发生碰撞'
  },
  {}, nil, function(cfg, info)
    if not hitsListenerSet then
      hitsListenerSet = true
      ac.onCarCollision(0, function ()
        recentHit = os.preciseClock() + 0.3
      end)
      ac.onMessage(function (title, description, type, time)
        if type == 'illegal' then
          lastIllegal = os.preciseClock() + 3
        end
      end)
    end
    if recentHit and recentHit > os.preciseClock() then
      return rgb.colors.red
    end
  end)

registerGlow(
  {
    name = '盲区',
    description = '盲区内有车辆时闪黄光',
    condition = '盲区内有车辆'
  },
  { threshold = 20 }, function(cfg)
    cfg.threshold = ui.slider('##0', cfg.threshold, 1, 20, '阈值 %.0f 米')
  end, function(cfg, info)
    local bl, br = ac.getCarBlindSpot(info.state.index)
    local min = math.min(bl or math.huge, br or math.huge)
    if min >= cfg.threshold then return nil end
    if os.preciseClock() * 3 % 1 > 0.5 then return rgb.colors.black end
    return rgb.colors.yellow,
        (bl or math.huge) == min and rgb.colors.orange or rgb.colors.yellow,
        (br or math.huge) == min and rgb.colors.orange or rgb.colors.yellow
  end)

registerGlow(
  {
    name = '条件颜色',
    description = '根据单个条件切换颜色',
    condition = '满足条件或设置了备用颜色'
  },
  { color = rgb(1, 1, 1), color1 = nil, conds = Utils.emptyConds(), _name = '条件：<未设置>' },
  function(cfg)
    Utils.colorSelector('颜色', cfg.color)
    cfg.color1 = Utils.colorSelectorOpt('备用颜色', cfg.color1)
    if ui.button('条件：%s' % Utils.getConditionLabel(cfg.conds), vec2(200, 0)) then
      Utils.conditionPopupEditor(true, cfg, function (arg)
        Utils.assignCondition(cfg, arg)
        cfg._name = '条件：' .. Utils.getConditionLabel(arg.conds)
      end)
    end
    cfg.flashing = Utils.flashingOut('闪烁', cfg.flashing)
  end, function(cfg)
    if cfg.flashing and (os.preciseClock() / cfg.flashing.time % 1 > cfg.flashing.active) then
      return nil
    end
    if Utils.isConditionPassing(cfg.conds, cfg.hold, cfg.stop) then
      return cfg.color
    else
      return cfg.color1
    end
  end)

local rgb1, rgb2, rgb3 = rgb(), rgb(), rgb()
registerGlow(
  { name = '场景', description = '根据反射立方体贴图估算镜头周围的场景颜色' },
  { saturation = 2, direction = 1, gradient = true }, function(cfg)
    cfg.saturation = ui.slider('##s', cfg.saturation * 100, 0, 300, '饱和度 %.0f%%') / 100
    cfg.direction = select(1, ui.combo('##d', cfg.direction, ui.ComboFlags.None,
      { '前', '后', '左', '右', '上', '下', '上（世界坐标）', '下（世界坐标）' }))
    if cfg.direction < 5 and ui.checkbox('渐变', cfg.gradient) then
      cfg.gradient = not cfg.gradient
    end
  end, function(cfg)
    local scene = data.getSceneColors()
    local cm = rgb1:set(scene.scene[cfg.direction].rgb):adjustSaturation(cfg.saturation)
    if cfg.direction < 5 and cfg.gradient then
      return cm,
          rgb2:set(scene.scene[5].rgb):adjustSaturation(cfg.saturation),
          rgb3:set(scene.scene[6].rgb):adjustSaturation(cfg.saturation)
    end
    return cm
  end)

registerGlow(
  {
    name = '后视镜',
    description = '根据后视镜纹理估算后视镜画面颜色',
    condition = '后视镜纹理可用'
  },
  { saturation = 2, side = 0, gradient = true }, function(cfg)
    cfg.saturation = ui.slider('##s', cfg.saturation * 100, 0, 300, '饱和度 %.0f%%') / 100
    if ui.checkbox('渐变', cfg.gradient) then
      cfg.gradient = not cfg.gradient
    end
    if not cfg.gradient then
      cfg.side = ui.slider('##2', cfg.side, -1, 1, '位置 %.1f')
    end
  end, function(cfg)
    if ac.getSim().closelyFocusedCar == -1 then return nil end
    local scene = data.getSceneColors()
    local cm = rgb1:set(scene.mirror[2].rgb)
    if cfg.gradient then
      return cm,
          rgb2:set(scene.mirror[1].rgb):adjustSaturation(cfg.saturation),
          rgb3:set(scene.mirror[3].rgb):adjustSaturation(cfg.saturation)
    end
    if cfg.side < -0.05 then
      cm = rgb2:setLerp(cm, scene.mirror[1].rgb, -cfg.side)
    elseif cfg.side > 0.05 then
      cm = rgb2:setLerp(cm, scene.mirror[3].rgb, cfg.side)
    end
    return cm:adjustSaturation(cfg.saturation)
  end)

registerGlow(
  { name = '纯色', description = '固定纯色', condition = '自定义闪烁（默认常亮）' },
  { color = rgb(1, 1, 1), color1 = nil, color2 = nil }, function(cfg)
    Utils.colorSelector('颜色', cfg.color)
    cfg.color1 = Utils.colorSelectorOpt('渐变 A', cfg.color1, cfg.color)
    if cfg.color1 then
      cfg.color2 = Utils.colorSelectorOpt('渐变 B', cfg.color2, cfg.color1)
    end
    cfg.flashing = Utils.flashingOut('闪烁', cfg.flashing)
  end, function(cfg)
    if cfg.flashing and (os.preciseClock() / cfg.flashing.time % 1 > cfg.flashing.active) then
      return nil
    end
    return cfg.color, cfg.color1, cfg.color2
  end)

registerGlow(
  { name = '循环变色', description = '随时间变化颜色', condition = '自定义闪烁（默认常亮）' },
  { colors = { rgb(1, 1, 1), rgb(1, 0.5, 0) }, period = 1 }, function(cfg)
    Utils.gradientEditor('颜色', cfg.colors)
    ui.setNextItemWidth(260)
    cfg.period = ui.slider('##0', cfg.period, 0.1, 30, '周期 %.1f 秒')
    cfg.flashing = Utils.flashingOut('闪烁', cfg.flashing)
  end, function(cfg)
    if cfg.flashing and (os.preciseClock() / cfg.flashing.time % 1 > cfg.flashing.active) then
      return nil
    end
    return Utils.sampleGradient(cfg.colors, os.preciseClock() / math.max(cfg.period, 0.1) % 1, true)
  end)

registerGlow(
  { name = '场次颜色', description = '按场次类型显示不同颜色' },
  {
    practice = rgb.from0255(22, 198, 12),
    qualifying = rgb.from0255(136, 108, 228),
    race = rgb.from0255(232, 18, 36),
    other = rgb.from0255(255, 255, 255)
  }, function(cfg)
    Utils.colorSelector('练习', cfg.practice)
    Utils.colorSelector('排位赛', cfg.qualifying)
    Utils.colorSelector('正赛', cfg.race)
    cfg.other = Utils.colorSelectorOpt('其他', cfg.other)
  end, function(cfg)
    local t = sim.raceSessionType
    if t == ac.SessionType.Practice then return cfg.practice end
    if t == ac.SessionType.Qualify then return cfg.qualifying end
    if t == ac.SessionType.Race then return cfg.race end
    return cfg.other
  end)

registerGlow(
  {
    name = '涂装颜色',
    description = '取自车辆涂装的颜色',
    condition = '附近有当前关注的车辆，或启用了赛道镜头模式'
  },
  { trackCamera = false }, function(cfg)
    if ui.checkbox('使用赛道镜头时生效', cfg.trackCamera) then
      cfg.trackCamera = not cfg.trackCamera
    end
  end, function(cfg, info)
    local i = sim.closelyFocusedCar
    if i == -1 and cfg.trackCamera and sim.cameraMode == ac.CameraMode.Track then
      i = sim.focusedCar
    end
    return data.getCarColor(i)
  end)

registerGlow({ name = '赛道进度', description = '随赛道进度在两种或多种颜色之间变化' },
  { colors = { rgb(0, 0, 0.5), rgb(1, 0.8, 0) }, max = 5 }, function(cfg)
    Utils.gradientEditor('颜色', cfg.colors)
  end, function(cfg, info)
    local normalized = info.state.splinePosition
    return Utils.sampleGradient(cfg.colors, normalized), nil, nil, normalized
  end)

registerGlow({ name = '横向加速度', description = '随横向加速度在两种或多种颜色之间变化' },
  { colors = { rgb(0, 0, 0.5), rgb(1, 0.8, 0) }, max = 5 }, function(cfg)
    Utils.gradientEditor('颜色', cfg.colors)
    cfg.max = ui.slider('##1', cfg.max, 1, 10, '最大值 %.0f G')
  end, function(cfg, info)
    local normalized = math.lerpInvSat(math.abs(info.state.acceleration.x), 0, cfg.max)
    return Utils.sampleGradient(cfg.colors, normalized), nil, nil, normalized
  end)

registerGlow(
  { name = '纵向加速度', description = '随纵向加速度在两种或多种颜色之间变化' },
  { colors = { rgb(0, 0, 0.5), rgb(1, 0.8, 0) }, max = 5 }, function(cfg)
    Utils.gradientEditor('颜色', cfg.colors)
    cfg.max = ui.slider('##1', cfg.max, 1, 10, '最大值 %.0f G')
  end, function(cfg, info)
    local normalized = math.lerpInvSat(math.abs(info.state.acceleration.z), 0, cfg.max)
    return Utils.sampleGradient(cfg.colors, normalized), nil, nil, normalized
  end)

local peakMaxAvg, peakUpdated = 0.5, -1
registerGlow({ name = '音频响应', description = '随音频峰值在两种或多种颜色之间变化' },
  { colors = { rgb(0, 0.5, 1), rgb(1, 0.5, 0) } }, function(cfg)
    Utils.gradientEditor('颜色', cfg.colors)
  end, function(cfg, info)
    local peak = ac.mediaCurrentPeak()
    local peakMax = math.max(peak.x, peak.y)
    if peakUpdated ~= sim.frame then
      peakUpdated = sim.frame
      peakMaxAvg = math.applyLag(peakMaxAvg, peakMax, peakMax > peakMaxAvg and 0.8 or 0.9995, ac.getDeltaT())
    end
    local normalized = math.lerpInvSat(peakMax, 0, peakMaxAvg)
    return Utils.sampleGradient(cfg.colors, normalized),
        Utils.sampleGradient(cfg.colors, math.lerpInvSat(peak.x, 0, peakMaxAvg)),
        Utils.sampleGradient(cfg.colors, math.lerpInvSat(peak.y, 0, peakMaxAvg)),
        normalized
  end)

registerGlow({ name = '太阳高度', description = '随太阳高度在两种或多种颜色之间变化' },
  { colors = { rgb(0, 0, 0.5), rgb(1, 0.8, 0) } }, function(cfg)
    Utils.gradientEditor('颜色', cfg.colors)
  end, function(cfg, info)
    local normalized = math.max(1 - ac.getSunAngle() / 90, 0)
    return Utils.sampleGradient(cfg.colors, normalized), nil, nil, normalized
  end)

registerGlow(
  { name = '环境温度', description = '随环境温度在两种或多种颜色之间变化' },
  { colors = { rgb(0, 0, 0.5), rgb(1, 0.8, 0) }, min = 0, max = 30 }, function(cfg)
    Utils.gradientEditor('颜色', cfg.colors)
    cfg.min = ui.slider('##0', cfg.min, 0, cfg.max, '最低 %.0f °C')
    cfg.max = ui.slider('##1', cfg.max, cfg.min, 50, '最高 %.0f °C')
  end, function(cfg, info)
    local normalized = math.lerpInvSat(sim.ambientTemperature, cfg.min, cfg.max)
    return Utils.sampleGradient(cfg.colors, normalized), nil, nil, normalized
  end)
