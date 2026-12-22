------------------------------------------------------------------------
-- controller
------------------------------------------------------------------------
---@cast script +?
assert(script)

local util = require('util')

local Is = require('stdlib.utils.is')
local Math = require('stdlib.utils.math')
local Direction = require('stdlib.area.direction')
local Position = require('stdlib.area.position')

require('stdlib.utils.string')

local const = require('lib.constants')

local DEBUG_MODE = Framework.settings:get_debug_level() >= 1

---@class miniloader.Controller
---@field positions table<defines.direction, MapPosition[]>
---@field spoiling boolean
local Controller = {
    spoiling = script.feature_flags.spoiling,
}

-- position calculation
--
--   8  6  4  2   +-- entity --+
--                |            |
--   7  5  3  1   +------------+
--
--   x  0.375  0.125  -0.125 -0.375  y -0.25
--                                   y  0.25
--
-- dropoff is 0/0.25 and 0/-0.25

Controller.positions = {
    [defines.direction.north] = {},
    [defines.direction.east] = {},
    [defines.direction.south] = {},
    [defines.direction.west] = {},
}

---@type integer
local positions = 8 -- number of "outside" positions
---@type double
local step = 0.25 -- increment per step
---@type double
local shift = 0.25 -- shift for the position (either left/right or up/down, depending on orientation)

local count = 0 -- goes 0 .. 3 to choose the four sets of data
for direction in pairs(Controller.positions) do
    local v = bit32.band(count, 1) == 1
    local h = (bit32.band(count, 2) == 2) and 1 or -1
    ---@type double
    local pos = -0.375 -- first start position

    for index = 1, positions, 2 do
        local offset = pos * h
        local x = v and shift or offset
        local y = v and offset or shift

        Controller.positions[direction][index] = Position.new { x = x, y = y }
        Controller.positions[direction][index + 1] = Position { x = v and -x or x, y = v and y or -y }
        pos = pos + step
    end

    count = count + 1
end

------------------------------------------------------------------------

--- Called when the mod is initialized
function Controller:init()
    ---@type miniloader.Storage
    storage.ml_data = storage.ml_data
        or {
            count = 0,
            by_main = {},
            open_guis = {},
        }
end

------------------------------------------------------------------------
-- attribute getters/setters
------------------------------------------------------------------------

--- Returns the registered total count
---@return integer count The total count of miniloaders
function Controller:entityCount()
    return storage.ml_data.count
end

--- Returns data for all miniloaders.
---@return table<integer, miniloader.Data> entities
function Controller:entities()
    return storage.ml_data.by_main
end

--- Returns data for a given miniloader
---@param entity_id uint64? main unit number (== entity id)
---@return miniloader.Data? entity
function Controller:getEntity(entity_id)
    assert(entity_id)
    return storage.ml_data.by_main[entity_id]
end

--- Sets or clears a miniloader entity.
---@param entity_id uint64? The unit_number of the primary
---@param ml_entity miniloader.Data?
function Controller:setEntity(entity_id, ml_entity)
    assert(entity_id)

    assert((ml_entity ~= nil and storage.ml_data.by_main[entity_id] == nil) or (ml_entity == nil and storage.ml_data.by_main[entity_id] ~= nil))

    if (ml_entity) then
        assert(Is.Valid(ml_entity.main) and ml_entity.main.unit_number == entity_id)
    end

    storage.ml_data.by_main[entity_id] = ml_entity
    storage.ml_data.count = storage.ml_data.count + ((ml_entity and 1) or -1)

    if storage.ml_data.count < 0 then
        storage.ml_data.count = table_size(storage.ml_data.by_main)
        Framework.logger.log(0, 'setEntity', 'Miniloader count got negative (bug), size is now: %d', function() return storage.ml_data.count end)
    end
end

------------------------------------------------------------------------
-- sub entity management
------------------------------------------------------------------------

---@param main LuaEntity
---@param config miniloader.Config
---@return LuaEntity? loader
local function create_loader(main, config)
    local name = const.loader_name(main.name, config.turbo_mode, config.lane_filter and config.turbo_mode)

    -- create the loader with the same orientation as the inserter. Then look in front of the
    -- loader and snap the direction for it.
    local loader = main.surface.create_entity {
        name = name,
        position = main.position,
        direction = This.Snapping:compute_loader_direction(config),
        force = main.force,
    }

    if not loader then return nil end

    loader.minable_flag = false
    loader.destructible = false
    loader.operable = true

    local main_wire_connectors = main.get_wire_connectors(true)
    local loader_wire_connectors = loader.get_wire_connectors(true)

    for wire_connector_id, wire_connector in pairs(loader_wire_connectors) do
        wire_connector.connect_to(assert(main_wire_connectors[wire_connector_id]), false, defines.wire_origin.script)
    end

    return loader
end

---@param main LuaEntity
---@param speed_config miniloader.SpeedConfig
---@param config miniloader.Config
---@return LuaEntity[] inserters
---@return boolean success
function Controller:createInserters(main, speed_config, config)
    local inserter_count = speed_config.inserter_pairs * 2
    assert(inserter_count <= 8)

    ---@type LuaEntity[]
    local inserters = { main }

    local main_wire_connectors = main.get_wire_connectors(true)

    assert(#inserters <= inserter_count)

    while #inserters < inserter_count do
        local inserter = main.surface.create_entity {
            name = const.inserter_name(main.name),
            position = main.position,
            direction = config.direction,
            force = main.force,
        }

        if not inserter then return inserters, false end

        inserter.minable_flag = false
        inserter.destructible = false
        inserter.operable = false

        local inserter_wire_connectors = inserter.get_wire_connectors(true)

        for wire_connector_id, wire_connector in pairs(inserter_wire_connectors) do
            wire_connector.connect_to(assert(main_wire_connectors[wire_connector_id]), false, defines.wire_origin.script)
        end

        inserters[#inserters + 1] = inserter
    end

    return inserters, true
end

------------------------------------------------------------------------
-- rotate/move
------------------------------------------------------------------------

---@param ml_entity miniloader.Data
---@param reverse boolean
function Controller:rotate(ml_entity, reverse)
    if ml_entity.config.loader_type == (reverse and const.loader_direction.input or const.loader_direction.output) then
        ml_entity.config.direction = Direction.opposite(ml_entity.config.direction)
    end
    ml_entity.config.loader_type = This.Snapping:reverse_loader_type(ml_entity.config.loader_type)
    self:reconfigure(ml_entity)
end

---@param main LuaEntity
function Controller:move(main)
    if not const.supported_types[main.name] then return end

    local ml_entity = self:getEntity(main.unit_number)
    if not ml_entity then return end

    self:reconfigure(ml_entity)
end

------------------------------------------------------------------------
-- blueprinting
------------------------------------------------------------------------

--- Serializes the configuration suitable for blueprinting and tombstone management.
---
---@param entity LuaEntity
---@return Tags?
function Controller:serializeConfiguration(entity)
    local ml_entity = self:getEntity(entity.unit_number)
    if not ml_entity then return end

    return {
        [const.config_tag_name] = ml_entity.config,
        [const.no_snapping_tag_name] = 'true',
    }
end

---@param tags Tags?
---@return miniloader.Config? ml_config
---@return boolean no_snapping
function Controller:deserializeConfiguration(tags)
    if not (tags and tags[const.config_tag_name]) then return nil, false end

    ---@type miniloader.Config
    local ml_config = This.Config:readConfigFromTag(tags[const.config_tag_name] --[[@as table<string, Any> ]])
    return ml_config, tostring(tags[const.no_snapping_tag_name]) == 'true'
end

--- Add tag to entities to not snap miniloaders when built from blueprint.
---
---@param _entity LuaEntity
---@return table<string, any>?
function Controller:addSnappingTag(_entity)
    return {
        [const.no_snapping_tag_name] = 'true',
    }
end

------------------------------------------------------------------------
-- create/destroy
------------------------------------------------------------------------

---@param ml_entity miniloader.Data
---@return boolean True if entity was destroyed
local function entity_destroy(ml_entity)
    ml_entity.main = nil
    ml_entity.inserters[1] = nil -- do not add to the loop below, game needs to manage the main inserter

    if (ml_entity.loader and ml_entity.loader.valid) then ml_entity.loader.destroy() end
    ml_entity.loader = nil

    for i = 2, #ml_entity.inserters do
        if (ml_entity.inserters[i] and ml_entity.inserters[i].valid) then ml_entity.inserters[i].destroy() end
        ml_entity.inserters[i] = nil
    end

    return true
end

---@param main LuaEntity
---@param config miniloader.Config?
---@param player_index integer?
---@return miniloader.Data?
function Controller:setup(main, config, player_index)
    local entity_id = main.unit_number

    local inserter_data = assert(prototypes.mod_data[const.name]).data[main.name]
    ---@cast inserter_data miniloader.ModData

    -- if tags were passed in and they contain a config, use that.
    config = This.Config:createConfiguration(main, config, player_index, inserter_data.nerf_mode)
    config.direction = config.direction or main.direction
    config.loader_type = config.loader_type or 'output'

    local loader = create_loader(main, config)

    local inserters, success = self:createInserters(main, inserter_data.speed_config, config)

    ---@type miniloader.Data
    local ml_entity = {
        main = main,
        loader = loader --[[@as LuaEntity ]], -- if the loader is nil, the next block will destroy the entity
        inserters = inserters,
        config = util.copy(config),
        state = This.Config:createState(),
    }

    if not (loader and success) then
        entity_destroy(ml_entity)
        main.destroy()
        return nil
    end

    ml_entity.state.status = loader.status

    self:setEntity(entity_id, ml_entity)

    return ml_entity
end

--- Creates a new entity from the main entity, registers with the mod
--- and configures it.
---@param main LuaEntity
---@param config miniloader.Config?
---@param no_snapping boolean? If true, don't snap to neighbors
---@param player_index integer? Player whose default mode should be used for a new loader
---@return miniloader.Data?
function Controller:create(main, config, no_snapping, player_index)
    if not Is.Valid(main) then return nil end

    local ml_entity = self:setup(main, config, player_index)
    if not ml_entity then return nil end

    if config then
        -- support blueprint parameters. In this case, there is a config but the
        -- inserter also has filters set. Reset the filters from the config and read
        -- the actual filter values out of the inserter
        This.Config:updateFiltersFromInserter(ml_entity.config, main, true)
    else
        This.Config:updateConfigFromInserter(ml_entity.config, main)
    end

    if not no_snapping then
        This.Snapping:snapToNeighbor(ml_entity)
    end

    self:reconfigure(ml_entity)

    return ml_entity
end

--- Destroys a Miniloader and all its sub-entities
---@param entity_id integer? main unit number (== entity id)
---@return boolean True if entity was destroyed
function Controller:destroy(entity_id)
    if not (entity_id and Is.Number(entity_id)) then return false end

    local ml_entity = self:getEntity(entity_id)
    if not ml_entity then return false end

    self:setEntity(entity_id, nil)

    return entity_destroy(ml_entity)
end

------------------------------------------------------------------------
-- manage internal state
------------------------------------------------------------------------

---@param ml_entity miniloader.Data
---@param position MapPosition
---@param color Color
---@param index number
local function draw_position(ml_entity, position, color, index)
    if ml_entity.inserters[index] and not ml_entity.inserters[index].active then
        color = { r = 0.3, g = 0.3, b = 0.3 }
    end

    local area = Position(position):expand_to_area(0.1)
    rendering.draw_rectangle {
        color = color,
        surface = ml_entity.main.surface,
        left_top = area.left_top,
        right_bottom = area.right_bottom,
        time_to_live = const.debug_lifetime,
    }
    rendering.draw_text {
        text = tostring(index),
        surface = ml_entity.main.surface,
        target = position,
        color = color,
        scale = 0.5,
        alignment = 'center',
        vertical_alignment = 'middle',
        time_to_live = const.debug_lifetime,
    }
end

--- Rebuild the loader entity and reconfigure it.
---@param ml_entity miniloader.Data
---@return integer[]
local function rebuild_loader(ml_entity)
    local player_guis = {}

    for _, gui in pairs(Framework.gui_manager:findGuisByEntityId(ml_entity.main.unit_number)) do
        player_guis[#player_guis + 1] = gui.player_index
    end

    -- flush entities, otherwise items on the loader are lost
    This.Config:flushEntities(ml_entity)

    assert(ml_entity.loader.destroy())
    ml_entity.loader = assert(create_loader(ml_entity.main, ml_entity.config))
    ml_entity.state.filters = {}
    ml_entity.state.filter_mode = 'none'

    return player_guis
end

---@param ml_entity miniloader.Data
local function configure_regular_mode(ml_entity)
    local config = ml_entity.config

    -- connect inserters and loader
    local back_position = Position(ml_entity.main.position):translate(config.direction, -1)
    local front_position = Position(ml_entity.main.position)                                -- position is limited to 240 items/sec
    local hs_front_position = Position(ml_entity.main.position):translate(config.direction, 0.375)

    for inserter_index, inserter in pairs(ml_entity.inserters) do
        -- non-turbo mode uses the inserters
        inserter.disabled_by_script = false

        local index = config.highspeed and (9 - inserter_index) or inserter_index

        -- normal speed: even inserters right
        -- high speed: even inserters left
        local right_lane = (inserter_index % 2) == (config.highspeed and 0 or 1)

        inserter.pickup_from_left_lane = not right_lane
        inserter.pickup_from_right_lane = right_lane

        -- either pickup or drop position

        local eight_mod = Math.one_mod(index, 8)
        local direction_shift = assert(assert(Controller.positions[config.direction])[eight_mod])
        ---@type MapPosition
        local outside_position = back_position + direction_shift
        ---@type MapPosition
        local inside_position = front_position + direction_shift
        ---@type MapPosition
        local hs_inside_position = hs_front_position + direction_shift

        local pickup_position = config.highspeed and hs_inside_position or inside_position
        local drop_position = outside_position

        -- loader gets items, inserter drop them off
        if config.loader_type == const.loader_direction.input then
            inserter.pickup_target = ml_entity.loader

            inserter.drop_target = nil
        else
            -- inserter gets items, loader sends them down the belt
            pickup_position = outside_position
            drop_position = inside_position

            -- see if there is a perpendicular belt
            local entities = ml_entity.main.surface.find_entities_filtered {
                type = { 'transport-belt', 'underground-belt' },
                area = Position(back_position):expand_to_area(0.5),
                force = ml_entity.main.force,
            }
            if #entities > 0 then
                if This.Snapping:is_horizontal(entities[1].direction) ~= This.Snapping:is_horizontal(ml_entity.loader.direction) then
                    local belt_direction = Direction.next(entities[1].direction)
                    inserter.pickup_from_left_lane = belt_direction ~= ml_entity.loader.direction
                    inserter.pickup_from_right_lane = belt_direction == ml_entity.loader.direction
                end
            end

            inserter.pickup_target = nil
            inserter.drop_target = ml_entity.loader
        end

        inserter.pickup_position = pickup_position
        inserter.drop_position = drop_position

        if DEBUG_MODE then
            draw_position(ml_entity, inserter.drop_position, { r = 1, g = 0, b = 0 }, inserter_index)
            draw_position(ml_entity, inserter.pickup_position, { r = 0, g = 1, b = 0 }, inserter_index)
            draw_position(ml_entity, inserter.position, { r = 0, g = 0, b = 1 }, inserter_index)
        end
    end
end

---@param ml_entity miniloader.Data
---@return boolean closed_gui True if reconfiguration closed the GUI
function Controller:reconfigure(ml_entity)
    assert(ml_entity.loader.valid)

    local config = ml_entity.config

    local state = ml_entity.state
    local change_mode = (config.turbo_mode ~= state.turbo_mode) or (config.lane_filter ~= state.lane_filter)

    ---@type integer[]
    local player_guis = {}

    if change_mode or Position(ml_entity.main.position) ~= Position(ml_entity.loader.position) then
        -- miniloader was moved or mode was changed.
        player_guis = rebuild_loader(ml_entity)
    end

    -- reorient loader
    ---@diagnostic disable-next-line: assign-type-mismatch
    ml_entity.loader.loader_type = config.loader_type
    ml_entity.loader.direction = This.Snapping:compute_loader_direction(config)

    -- (re-)connect loader to belt if needed
    ml_entity.loader.update_connections()

    for _, inserter in pairs(ml_entity.inserters) do
        -- reorient inserter
        inserter.direction = config.direction
        inserter.teleport(ml_entity.main.position)
        inserter.disabled_by_script = config.turbo_mode
    end

    if not config.turbo_mode then
        configure_regular_mode(ml_entity)
    end

    state.turbo_mode = config.turbo_mode
    state.lane_filter = config.lane_filter

    This.Config:resyncEntities(ml_entity)

    -- we changed the loader which closed the GUI. Reopen them for the new
    -- entity. This needs to happen after updating the state, otherwise it
    -- is an endless recursion.
    for _, player_index in pairs(player_guis) do
        This.Gui.openGui(ml_entity.main, player_index)
    end

    return #player_guis > 0
end

------------------------------------------------------------------------

return Controller
