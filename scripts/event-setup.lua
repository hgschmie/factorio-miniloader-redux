--------------------------------------------------------------------------------
-- event setup for the mod
--------------------------------------------------------------------------------
---@cast script +?
assert(script)

local Direction = require('stdlib.area.direction')
local Event = require('stdlib.event.event')
local Position = require('stdlib.area.position')
local Area = require('stdlib.area.area')
local Player = require('stdlib.event.player')
local table = require('stdlib.utils.table')

local Matchers = require('framework.matchers')
local tools = require('framework.tools')

local const = require('lib.constants')

---@type miniloader.Migration?
local migration = require('scripts.migration')

--------------------------------------------------------------------------------
-- entity create / delete
--------------------------------------------------------------------------------

---@param event EventData.on_built_entity|EventData.on_robot_built_entity|EventData.on_space_platform_built_entity|EventData.script_raised_revive|EventData.script_raised_built
local function on_entity_created(event)
    local entity = event and event.entity
    if not (entity and entity.valid) then return end

    ---@type Tags?
    local tags = event.tags
    local player_index = event.player_index

    ---@type miniloader.Config?, boolean
    local config, no_snapping = nil, false

    -- see if a ghost (with tags) from a blueprint is replaced
    local entity_ghost = Framework.Ghost:findGhostForEntity(entity)
    if entity_ghost then
        tags = tags or entity_ghost.tags
        player_index = player_index or entity_ghost.player_index
    end

    if tags then
        config, no_snapping = This.MiniLoader:deserializeConfiguration(tags)
        if config then This.Config:updateFromBlueprintEntity(config, entity) end
    else
        -- Fast upgrades inherit the old loader's direction and can snap to neighbors.
        local tombstone = Framework.Tombstone:retrieveLatestTombstoneByType {
            position = entity.position,
            surface_index = entity.surface_index,
            type = tools.getType(entity),
        }
        if tombstone then
            config = This.MiniLoader:deserializeConfiguration(tombstone.data)
        end
    end

    -- this is a workaround for https://forums.factorio.com/viewtopic.php?t=133860
    if Framework.settings:startup_setting(const.settings_names.fix_blueprint_mods) then
        local entities = entity.surface.find_entities_filtered {
            area = Area(entity.prototype.selection_box):offset(entity.position),
            name = table.array_combine(const.supported_inserter_names, const.supported_loader_names),
            force = entity.force,
        }
        for _, found_entity in pairs(entities) do
            found_entity.destroy()
        end
    end

    This.MiniLoader:create(entity, config, no_snapping, player_index)
end

---@param event EventData.on_player_mined_entity|EventData.on_robot_mined_entity|EventData.on_space_platform_mined_entity|EventData.script_raised_destroy
local function on_entity_deleted(event)
    local entity = event and event.entity
    if not (entity and entity.valid) then return end
    assert(entity.unit_number)

    This.MiniLoader:destroy(entity.unit_number)
end

---@param event EventData.on_post_entity_died
local function on_post_entity_died(event)
    if not (event.unit_number) then return end

    This.MiniLoader:destroy(event.unit_number)
end

--------------------------------------------------------------------------------
-- Entity cloning
--------------------------------------------------------------------------------

---@param event EventData.on_entity_cloned
local function on_entity_cloned(event)
    if not (event and event.source and event.source.valid and event.destination and event.destination.valid) then return end

    local src_data = This.MiniLoader:getEntity(event.source.unit_number)
    if not src_data then return end

    local cloned_entities = event.destination.surface.find_entities(Position(event.destination.position):expand_to_area(0.5))
    for _, cloned_entity in pairs(cloned_entities) do
        if const.supported_inserters[cloned_entity.name] then
            cloned_entity.destroy()
        elseif const.supported_loaders[cloned_entity.name] then
            cloned_entity.destroy()
        end
    end

    This.MiniLoader:create(event.destination, src_data.config)
end

---@param event EventData.on_entity_cloned
local function on_internal_entity_cloned(event)
    if not (event.source and event.source.valid and event.destination and event.destination.valid) then return end

    -- delete the destination entity, it is not needed as the internal structure of the
    -- miniloader is recreated when the main entity is cloned
    event.destination.destroy()
end

--------------------------------------------------------------------------------
-- Entity settings pasting
--------------------------------------------------------------------------------

---@param event EventData.on_entity_settings_pasted
local function on_entity_settings_pasted(event)
    if not (event and event.source and event.source.valid and event.destination and event.destination.valid) then return end

    if event.source.force ~= event.destination.force then return end

    local src_entity = This.MiniLoader:getEntity(event.source.unit_number)
    local dst_entity = This.MiniLoader:getEntity(event.destination.unit_number)

    if not (src_entity and dst_entity) then return end

    This.Config:copyConfig(src_entity.config, dst_entity.config)
    This.MiniLoader:reconfigure(dst_entity)
end

--------------------------------------------------------------------------------
-- undo/redo
--------------------------------------------------------------------------------

---@param event EventData.on_undo_applied
local function on_undo_redo_applied(event)
    for _, action in pairs(event.actions) do
        if action.type == 'copy-entity-settings' and action.target and action.entity_with_previous_settings then
            local inserter = assert(game.surfaces[action.surface_index]).find_entity(action.target.name, action.target.position)
            if inserter and inserter.valid then
                local ml_entity = This.MiniLoader:getEntity(inserter.unit_number)
                if ml_entity then
                    This.Config:readConfigFromBlueprintInserter(ml_entity.config, action.entity_with_previous_settings --[[@as BlueprintEntity.inserter ]])
                    This.MiniLoader:reconfigure(ml_entity)
                end
            end
        end
    end
end

--------------------------------------------------------------------------------
-- serialization for Blueprinting and Tombstones
--------------------------------------------------------------------------------

---@param entity LuaEntity
---@return Tags?
local function serialize_config(entity)
    if not (entity and entity.valid) then return end

    return This.MiniLoader:serializeConfiguration(entity)
end

---@param entity LuaEntity
---@return table<string, any>?
local function add_snapping_tag(entity)
    if not (entity and entity.valid) then return end

    return This.MiniLoader:addSnappingTag(entity)
end

--------------------------------------------------------------------------------
-- Configuration changes (startup)
--------------------------------------------------------------------------------

local function on_configuration_changed()
    This.MiniLoader:init()

    -- Older Express loaders could save stacking settings before the prototype supported them.
    if script.feature_flags.space_travel then
        local express = const:name_from_prefix('express')
        for _, ml_entity in pairs(This.MiniLoader:entities()) do
            local config, loader = ml_entity.config, ml_entity.loader
            if config.turbo_mode and ml_entity.main.valid and ml_entity.main.name == express and loader.valid then
                local wait = config.loader_type == const.loader_direction.output and config.wait_for_full_stack == true
                if loader.loader_belt_stack_size_override ~= config.stack_size or loader.prototype.loader_wait_for_full_stack ~= wait then
                    This.MiniLoader:reconfigure(ml_entity)
                end
            end
        end
    end

    -- enable recipes if researched
    for _, force in pairs(game.forces) do
        for _, name in pairs(const.supported_type_names) do
            if force.recipes[name] and force.technologies[name] then
                force.recipes[name].enabled = force.technologies[name].researched
            end
        end
    end

    if Framework.settings:startup_setting(const.settings_names.check_speed_mode) then
        local enabled_count = 0
        local ignored_count = 0

        for _, ml_entity in pairs(This.MiniLoader:entities()) do
            if ml_entity.main.valid and ml_entity.loader.valid then
                if This.Console.checkContainerInteraction(ml_entity) then
                    enabled_count = enabled_count + 1
                    This.MiniLoader:reconfigure(ml_entity)
                else
                    ignored_count = ignored_count + 1
                end
            end
        end

        game.print { const:locale('check_speed_mode_result'), enabled_count, ignored_count }
    end

    if Framework.settings:startup_setting(const.settings_names.migrate_loaders) then
        assert(migration)
        migration:migrateMiniloaders()
        migration:migrateBlueprints()
        migration:migrateTechnologies()
    end
end

--------------------------------------------------------------------------------
-- Entity snapping
--------------------------------------------------------------------------------

---@param event EventData.on_built_entity|EventData.on_robot_built_entity|EventData.script_raised_revive|EventData.script_raised_built
local function on_snappable_entity_created(event)
    if not Framework.settings:runtime_setting(const.settings_names.loader_snapping) then return end

    local entity = event and event.entity
    if not (entity and entity.valid) then return end

    -- if this is an actual miniloader, don't snap it
    if const.supported_types[entity.name] then return end

    -- if the entity is marked as non-snapping, don't update loaders
    local no_snapping = event.tags and tostring(event.tags[const.no_snapping_tag_name]) == 'true' or false

    This.Snapping:updateLoaders(entity, no_snapping)
end

---@param event EventData.on_player_rotated_entity
local function on_snappable_entity_rotated(event)
    if not Framework.settings:runtime_setting(const.settings_names.loader_snapping) then return end

    local entity = event and event.entity
    if not (entity and entity.valid) then return end

    -- if this is an actual miniloader, don't snap it
    if const.supported_types[entity.name] then return end

    This.Snapping:updateLoaders(entity)
end

--------------------------------------------------------------------------------
-- Entity rotation
--------------------------------------------------------------------------------

---@param event EventData.on_player_rotated_entity
local function on_entity_rotated(event)
    local entity = event.entity
    if not (entity and entity.valid) then return end

    -- main entity rotated?
    local ml_entity = This.MiniLoader:getEntity(entity.unit_number)
    if not ml_entity then return end

    local reverse = Direction.next(event.previous_direction) ~= entity.direction

    This.MiniLoader:rotate(ml_entity, reverse)
end

--------------------------------------------------------------------------------
-- event registration and management
--------------------------------------------------------------------------------

local function register_events()
    local match_all_main_entities = Matchers:matchEventEntityName(const.supported_type_names)

    local match_internal_entities = Matchers:matchEventEntityName(table.array_combine(const.supported_inserter_names, const.supported_loader_names))
    local match_snap_entities = Matchers:matchEventEntity('type', const.snapping_type_names)
    local match_forward_snap_entities = Matchers:matchEventEntity('type', const.forward_snapping_type_names)

    -- entity create / delete
    Event.register(Matchers.CREATION_EVENTS, on_entity_created, match_all_main_entities)
    -- deletion events can not include on_entity_died because then the tombstone manager would not work.
    Event.register(Matchers.DELETION_EVENTS, on_entity_deleted, match_all_main_entities)
    -- register post_died to deal with dead entities
    Event.register(defines.events.on_post_entity_died, on_post_entity_died)

    -- other entities
    Event.register(Matchers.CREATION_EVENTS, on_snappable_entity_created, match_snap_entities)

    -- manage ghost building (robot building)
    Framework.Ghost:registerForName {
        names = const.supported_type_names,
    }

    -- Configuration changes (startup)
    Event.on_configuration_changed(on_configuration_changed)

    -- Undo/Redo
    Event.register(defines.events.on_undo_applied, on_undo_redo_applied)
    Event.register(defines.events.on_redo_applied, on_undo_redo_applied)

    -- manage blueprinting and copy/paste
    Framework.blueprint:registerCallbackForNames(const.supported_type_names, serialize_config)
    Framework.blueprint:registerCallbackForTypes(const.snapping_type_names, add_snapping_tag)

    -- manage tombstones for undo/redo and dead entities
    Framework.Tombstone:registerCallback(const.supported_type_names, {
        create_tombstone = serialize_config,
        apply_tombstone = Framework.Ghost.mapTombstoneToGhostTags,
    })

    -- Entity cloning
    Event.register(defines.events.on_entity_cloned, on_entity_cloned, match_all_main_entities)
    Event.register(defines.events.on_entity_cloned, on_internal_entity_cloned, match_internal_entities)

    -- Entity settings pasting
    Event.register(defines.events.on_entity_settings_pasted, on_entity_settings_pasted, match_all_main_entities)

    -- entity rotation
    Event.register(defines.events.on_player_rotated_entity, on_entity_rotated, match_all_main_entities)
    Event.register(defines.events.on_player_rotated_entity, on_snappable_entity_rotated, match_forward_snap_entities)
end

--------------------------------------------------------------------------------
-- mod init/load code
--------------------------------------------------------------------------------

local function on_init()
    This.MiniLoader:init()
    register_events()
end

local function on_load()
    register_events()
end

-- setup player management
Player.register_events(true)

Event.on_init(on_init)
Event.on_load(on_load)
