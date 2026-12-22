--------------------------------------------------------------------------------
-- custom commands
--------------------------------------------------------------------------------
---@cast script +?
assert(script)

local Event = require('stdlib.event.event')
local Is = require('stdlib.utils.is')
local Position = require('stdlib.area.position')

local const = require('lib.constants')

--------------------------------------------------------------------------------

---@class miniloader.Console
local Console = {}

---@param unit_number integer
---@param ml_entity miniloader.Data
local function check_valid(unit_number, ml_entity)
    if not (ml_entity and Is.Valid(ml_entity.main)) then return false end

    if unit_number ~= ml_entity.main.unit_number then return false end

    if not Is.Valid(ml_entity.loader) then return false end

    for _, inserter in pairs(ml_entity.inserters) do
        if not Is.Valid(inserter) then return false end
    end
    return true
end

---@alias InspectMiniLoaderType ('miniloader'|'loader'|'inserter')

---@class ml.InspectLoaderMap
---@field miniloader LuaEntity[]
---@field loader LuaEntity[]
---@field inserter LuaEntity[]

---@class ml.InspectLoaderCount
---@field miniloader integer
---@field loader integer
---@field inserter integer
---@field entity integer?


---@param data CustomCommandData
local function inspect_miniloaders(data)
    ---@type ml.InspectLoaderMap
    local all = {
        miniloader = {},
        loader = {},
        inserter = {},
    }

    ---@type ml.InspectLoaderCount
    local invalid = {
        miniloader = 0,
        loader = 0,
        inserter = 0,
    }

    ---@type ml.InspectLoaderCount
    local removed = {
        entity = 0,
        miniloader = 0,
        loader = 0,
        inserter = 0,
    }

    ---@param list LuaEntity[]
    ---@param entity_type InspectMiniLoaderType
    local function insert(list, entity_type)
        for _, entity in pairs(list) do
            if entity.valid then
                all[entity_type][entity.unit_number] = entity
            else
                invalid[entity_type] = invalid[entity_type] + 1
            end
        end
    end

    for _, surface in pairs(game.surfaces) do
        insert(surface.find_entities_filtered {
            name = const.supported_type_names,
        }, 'miniloader')

        insert(surface.find_entities_filtered {
            name = const.supported_loader_names,
        }, 'loader')

        insert(surface.find_entities_filtered {
            name = const.supported_inserter_names,
        }, 'inserter')
    end

    for unit_number, ml_entity in pairs(This.MiniLoader:entities()) do
        if not check_valid(unit_number, ml_entity) then
            This.MiniLoader:destroy(unit_number)
            if ml_entity.main and ml_entity.main.valid then
                ml_entity.main.destroy()
            end

            removed.entity = (removed.entity or 0) + 1
        else
            -- miniloader is valid. Remove innards from the the set of found entities
            all.miniloader[ml_entity.main.unit_number] = nil
            all.loader[ml_entity.loader.unit_number] = nil
            for i = 2, #ml_entity.inserters do
                all.inserter[ml_entity.inserters[i].unit_number] = nil
            end
        end
    end

    for _, type in pairs { 'miniloader', 'loader', 'inserter' } do
        for _, entity in pairs(all[type]) do
            entity.destroy()
            removed[type] = removed[type] + 1
        end
    end

    Framework.logger.console(function()
        return { const:locale('command_inspect_miniloaders_invalid'), invalid.miniloader, invalid.loader, invalid.inserter }
    end, data)
    Framework.logger.console(function()
        return { const:locale('command_inspect_miniloaders_removed'), removed.miniloader, removed.loader, removed.inserter, removed.entity }
    end, data)
end

---@param ml_entity miniloader.Data
---@return boolean container_interaction True if a container was found
function Console.checkContainerInteraction(ml_entity)
    if ml_entity.config.nerf_mode then return false end

    local back_area = Position(ml_entity.main.position):translate(ml_entity.config.direction, -1):expand_to_area(0.5)
    local entities = ml_entity.main.surface.find_entities_filtered {
        type = {
            'container',
            'infinity-container',
            'linked-container',
            'logistic-container',
            'assembling-machine',
        },
        area = back_area,
        force = ml_entity.main.force,
    }

    if table_size(entities) == 0 then return false end
    ml_entity.config.turbo_mode = true
    return true
end

---@param data CustomCommandData?
function Console.resyncMiniloaders(data)
    local mode

    if (not data) or #(data.parameter or '') == 0 then
        mode = false
    elseif data.parameter == 'speed' then
        mode = true
        Framework.logger.console(function()
            return { const:locale('command_resync_miniloaders_speed') }
        end, data)
    else
        Framework.logger.console(function()
            return { const:locale('command_resync_miniloaders_invalid'), data.parameter }
        end, data)
        return
    end

    local enabled_count = 0
    local ignored_count = 0

    for entity_id, ml_entity in pairs(This.MiniLoader:entities()) do
        if not (ml_entity.main.valid and ml_entity.loader.valid) then
            This.MiniLoader:destroy(entity_id)
        else
            ml_entity.state = ml_entity.state or This.Config:createState()
            ---@diagnostic disable-next-line: undefined-field
            ml_entity.state.status = ml_entity.config.status or ml_entity.loader.status

            ml_entity.config = This.Config:readConfigFromTag(ml_entity.config)
            This.Config:configureFromInserter(ml_entity.main, ml_entity.config)

            if mode then
                if Console.checkContainerInteraction(ml_entity) then
                    enabled_count = enabled_count + 1
                else
                    ignored_count = ignored_count + 1
                end
            end

            This.MiniLoader:reconfigure(ml_entity)
        end
    end
    if mode then
        Framework.logger.console(function()
            return { const:locale('check_speed_mode_result'), enabled_count, ignored_count }
        end, data)
    elseif data then
        Framework.logger.console(function()
            return { const:locale('command_resync_miniloaders_result') }
        end, data)
    end
end

---@param data CustomCommandData
local function inserter_control(data)
    local mode
    if data.parameter == 'on' then
        mode = true
    elseif data.parameter == 'off' then
        mode = false
    else
        Framework.logger.console(function()
            return { const:locale('command_control_miniloader_inserters_invalid'), data.parameter or '' }
        end, data)
        return
    end

    for _, entity in pairs(This.MiniLoader:entities()) do
        assert(entity.main.valid)
        for _, inserter in pairs(entity.inserters) do
            assert(inserter.valid)
            inserter.disabled_by_script = not mode
        end
    end

    Framework.logger.console(function()
        return { const:locale(mode and 'command_control_miniloader_inserters_on' or 'command_control_miniloader_inserters_off') }
    end, data)
end

---@param data CustomCommandData
local function rebuild_inserter(data)
    for entity_id, entity in pairs(This.MiniLoader:entities()) do
        if not (entity.main.valid and entity.loader.valid) then
            This.MiniLoader:destroy(entity_id)
        else
            for i = 2, #entity.inserters do
                if entity.inserters[i].valid then
                    entity.inserters[i].destroy()
                end
                entity.inserters[i] = nil
            end

            local inserter_data = assert(prototypes.mod_data[const.name]).data[entity.main.name]
            ---@cast inserter_data miniloader.ModData

            local speed_config = inserter_data.speed_config
            entity.config.highspeed = speed_config.items_per_second > 240
            local inserters, success = This.MiniLoader:createInserters(entity.main, speed_config, entity.config)
            if success then
                entity.inserters = inserters
                This.MiniLoader:reconfigure(entity)
            end
        end
    end
    Framework.logger.console(function()
        return { const:locale('command_rebuild_miniloader_inserters_result') }
    end, data)
end

function Console:register_commands()
    commands.add_command('inspect-miniloaders', { const:locale('command_inspect_miniloaders') }, inspect_miniloaders)
    commands.add_command('resync-miniloaders', { const:locale('command_resync_miniloaders') }, Console.resyncMiniloaders)
    commands.add_command('control-miniloader-inserters', { const:locale('command_control_miniloader_inserters') }, inserter_control)
    commands.add_command('rebuild-miniloader-inserters', { const:locale('command_rebuild_miniloader_inserters') }, rebuild_inserter)
end

--------------------------------------------------------------------------------
-- mod init/load code
--------------------------------------------------------------------------------

local function on_init()
    Console:register_commands()
end

local function on_load()
    Console:register_commands()
end

Event.on_init(on_init)
Event.on_load(on_load)

return Console
