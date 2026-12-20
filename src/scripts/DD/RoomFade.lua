-- A blackout ends room access immediately. Only the last picture lingers.
if DD_GUI.RoomFade then DD_GUI.RoomFade:reset() end
local fade = {panels = {}}
DD_GUI.RoomFade = fade

local function stop(panel)
        if panel.timer then pcall(killTimer, panel.timer) end
        panel.timer, panel.run, panel.finish = nil, nil, nil
end

local function remove(panel)
        stop(panel)
        if panel.layer then
                panel.layer:hide()
                if panel.layer.delete then panel.layer:delete() end
        end
end

function fade:reset()
        DD_GUI.camping = nil
        if DD_GUI.camp_visible and EnemyTPConsoleTop then EnemyTPConsoleTop:hide() end
        DD_GUI.camp_visible = nil
        for _, panel in pairs(self.panels) do
                if panel.run and panel.finish then panel.finish() end
                remove(panel)
        end
        self.panels = {}
        if DD_GUI.camp_frame then DD_GUI.camp_frame(false) end
end

function fade:cancel(name)
        local panel = self.panels[name]
        if not panel then return end
        stop(panel)
        panel.alpha, panel.target = 0, 0
        if panel.layer then panel.layer:hide() end
end

function fade:raise()
        for _, panel in pairs(self.panels) do
                if panel.run and panel.layer then panel.layer:raise() end
        end
        if DD_GUI.Inspection and DD_GUI.Inspection.displayed then DD_GUI.Inspection:raise() end
end

local function makeLayer(name, parent)
        local map = name == "map"
        local layer = Geyser.Label:new({
                name = "DD_GUI.RoomFade." .. name,
                x = map and "2%" or "4%", y = map and "2%" or "6%",
                width = map and "96%" or "92%", height = map and "96%" or "91%",
        }, parent)
        layer:hide()
        return layer
end

local function paint(panel)
        -- Mudlet's Qt style parser treats an alpha of 1 as fully opaque.
        -- Skip that value or the last nearly clear frame flashes black.
        local alpha = math.floor(panel.alpha * 255 + 0.5)
        if alpha == 1 then alpha = 0 end
        panel.layer:setStyleSheet(("background-color: rgba(0,0,0,%d); border: 0px; margin: 0px;")
                :format(alpha))
        panel.layer:raise()
        if DD_GUI.Inspection and DD_GUI.Inspection.displayed then DD_GUI.Inspection:raise() end
end

local function transition(name, target, finish)
        local parent = DD_GUI[name == "map" and "MapBox" or "EnemyBox"]
        local panel = fade.panels[name]
        if panel and panel.parent ~= parent then
                remove(panel)
                fade.panels[name], panel = nil, nil
        end
        if not panel then
                if target == 0 then return end
                panel = {alpha = 0, parent = parent}
                fade.panels[name] = panel
        end
        if panel.target == target then
                if panel.run then
                        if finish then panel.finish = finish end
                        fade:raise()
                elseif finish then
                        finish()
                end
                return
        end

        stop(panel)
        panel.target, panel.finish = target, finish
        local function complete()
                local ready = panel.finish
                panel.run, panel.timer, panel.finish, panel.alpha = nil, nil, nil, target
                if panel.layer then panel.layer:hide() end
                if ready then ready() end
        end
        if not (parent and Geyser and Geyser.Label and tempTimer and getEpoch) then
                complete()
                return
        end
        if not panel.layer then
                local ok, layer = pcall(makeLayer, name, parent)
                if not ok or not layer then complete() return end
                panel.layer = layer
        end

        local from = panel.alpha
        local duration = (target == 1 and 0.36 or 0.45) * math.abs(target - from)
        if duration == 0 then complete() return end
        -- A quick wake or second blackout reverses from the current shade.
        local start, run = getEpoch(), {}
        panel.run = run
        local function frame()
                if panel.run ~= run then return end
                local t = math.max(0, math.min(1, (getEpoch() - start) / duration))
                panel.alpha = from + (target - from) * t * t * (3 - 2 * t)
                paint(panel)
                if t >= 1 then
                        complete()
                else
                        panel.timer = tempTimer(1 / 30, frame)
                end
        end
        panel.layer:show()
        frame()
end

function fade:darken(name, finish)
        transition(name, 1, finish)
end

function fade:reveal(name)
        transition(name, 0)
end
