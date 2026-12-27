------------------------------------------------------------------------
-- Item generation code
------------------------------------------------------------------------

local meld = require('meld')
local util = require('util')
local collision_mask_util = require('collision-mask-util')

require 'circuit-connector-generated-definitions'
require 'circuit-connector-sprites'
require 'sound-util'

local const = require('lib.constants')

local FORMAT_STRING = '%.2fk%s'

---@diagnostic disable-next-line: call-non-callable
---@type data.CircuitConnectorDefinition[]
local inserter_connector_definitions = circuit_connector_definitions.create_vector(universal_connector_template, {
    { variation = 0, main_offset = util.by_pixel(5, -3), shadow_offset = util.by_pixel(9, 1), show_shadow = false },   -- North
    { variation = 6, main_offset = util.by_pixel(0, -2), shadow_offset = util.by_pixel(4, 3), show_shadow = false },   -- West
    { variation = 4, main_offset = util.by_pixel(-4, -5), shadow_offset = util.by_pixel(0, -1), show_shadow = false }, -- South
    { variation = 2, main_offset = util.by_pixel(1, -10), shadow_offset = util.by_pixel(5, -6), show_shadow = false }, -- East
})

--- Either returns '' or '<name>-'
local function compute_dash_prefix(name)
    if not (name and name:len() > 0) then return '' end
    return name .. '-'
end

---@param tint data.Color
---@param variant string?
---@param mask_variant string?
local function icon_gfx(tint, variant, mask_variant)
    if not mask_variant then mask_variant = '' end

    local name = compute_dash_prefix(variant)
    local mask_name = compute_dash_prefix(mask_variant)

    return {
        {
            icon = const:png('item/' .. name .. 'icon-base'),
            icon_size = 64,
        },
        {
            icon = const:png('item/' .. mask_name .. 'icon-mask'),
            icon_size = 64,
            tint = tint,
        },
    }
end

---@param tint data.Color
---@param variant string?
---@param offset integer?
---@return data.SpriteNWaySheet[]
local function entity_sheets_gfx(tint, variant, offset)
    local name = compute_dash_prefix(variant)

    return {
        -- Base
        {
            filename = const:png('entity/' .. name .. 'miniloader-structure-base'),
            height = 192,
            priority = 'extra-high',
            scale = 0.5,
            width = 192,
            y = offset or 0,
        },
        -- Mask
        {
            filename = const:png('entity/miniloader-structure-mask'),
            height = 192,
            priority = 'extra-high',
            scale = 0.5,
            width = 192,
            y = offset or 0,
            tint = tint,
        },
        -- Shadow
        {
            filename = const:png('entity/miniloader-structure-shadow'),
            draw_as_shadow = true,
            height = 192,
            priority = 'extra-high',
            scale = 0.5,
            width = 192,
            y = offset or 0,
        },
    }
end

---@param tint data.Color
---@param variant string?
---@return data.IconData[]
local function technology_gfx(tint, variant)
    local name = compute_dash_prefix(variant)

    return {
        {
            icon = const:png('technology/' .. name .. 'technology-base'),
            icon_size = 128,
        },
        {
            icon = const:png('technology/technology-mask'),
            icon_size = 128,
            tint = tint,
        },
    }
end

---@param params miniloader.LoaderTemplate
local function create_item(params)
    local stack_size = params.stack_size or 50

    local item = {
        -- PrototypeBase
        type = 'item',
        name = params.name,
        localised_name = params.localised_name,
        order = params.order,
        subgroup = params.subgroup,

        -- ItemPrototype
        stack_size = stack_size,
        ---@diagnostic disable-next-line: undefined-global
        weight = 1000 / stack_size * kg,
        icons = icon_gfx(params.tint, params.entity_gfx),

        place_result = params.name,
    }

    data:extend { item }
end

---@param loader data.LoaderPrototype
---@param name string
local function default_belt_color_selector(loader, name)
    if not (name and name:len() > 0) then return end
    local belt_source = data.raw['underground-belt'][compute_dash_prefix(name) .. 'underground-belt']
    if not belt_source then return end
    loader.belt_animation_set = util.copy(belt_source.belt_animation_set)
end

---@param params miniloader.LoaderTemplate
---@param prototype data.EntityWithOwnerPrototype
local function apply_prototype_processors(params, prototype)
    for _, processor in pairs(assert(params.global_prototype_processors)) do
        processor(prototype)
    end

    if params.prototype_processor then params.prototype_processor(prototype) end
end

---@param params miniloader.LoaderTemplate
local function create_entity(params)
    local entity_name = assert(params.name)
    local entity_prefix = assert(params.prefix)
    local speed_config = assert(params.speed_config)

    local loader_name = const.loader_name(entity_name)
    local inserter_name = const.inserter_name(entity_name)
    local corpse_gfx = params.corpse_gfx or entity_prefix
    local explosion_gfx = params.explosion_gfx or corpse_gfx
    local belt_gfx = params.belt_gfx or entity_prefix
    local belt_color_selector = params.belt_color_selector or default_belt_color_selector

    -- can not go faster than 0.5 (max half a rotation per tick - see https://wiki.factorio.com/inserters#Rotation_Speed)
    assert(speed_config.rotation_speed <= 0.5, ('Rotation speed: %.2f'):format(speed_config.rotation_speed))

    local stack_limit = assert(data.raw['utility-constants'].default).max_belt_stack_size
    local stacking = feature_flags.space_travel and stack_limit > 1 and params.stacking or const.stacking.none
    local normal_mode_stacking = stacking == const.stacking.always
    local speed_mode_stacking = normal_mode_stacking or stacking == const.stacking.speed_only
    local normal_stack_limit = normal_mode_stacking and stack_limit or 1
    assert(not normal_mode_stacking or speed_config.stack_size_bonus == 0, entity_name .. ' needs a single-item hand for Normal Mode stacking')

    local description = {
        '',
        { 'entity-description.' .. entity_name },
        '\n',
        '[font=default-semibold][color=255,230,192]',
        { 'description.belt-speed' },
        ':[/color][/font] ',
        tostring(speed_config.items_per_second),
        ' ',
        { 'description.belt-items' },
        { 'per-second-suffix' },
    }

    ---@type data.VoidEnergySource
    local void_energy = { type = 'void' }

    ---@type data.ElectricEnergySource|data.VoidEnergySource
    local primary_energy = {
        type = 'electric',
        usage_priority = 'secondary-input',
        render_no_power_icon = true,
        render_no_network_icon = true,
    }

    -- calculate loader power draw
    local per_item_amount = 1.5 * math.log(speed_config.items_per_second) / math.log(15)

    -- calculate inserter power draw
    -- normalize for slowest inserter (15 items/sec), then divide by rotation speed (and apply power correction if necessary)
    local per_rotation_amount = (per_item_amount * (speed_config.items_per_second / 15)) / (speed_config.rotation_speed * (speed_config.power_correction or 1))

    local drain_amount = math.ceil(speed_config.items_per_second / 15)

    local consumption_amount
    if Framework.settings:startup_setting(const.settings_names.no_power) then
        primary_energy = void_energy
        drain_amount = 0
    elseif params.energy_source then
        primary_energy, consumption_amount, drain_amount = params.energy_source()
    end

    local drain_primary_energy = util.copy(primary_energy)

    local drain = FORMAT_STRING:format(drain_amount, 'W')
    local per_item = FORMAT_STRING:format(per_item_amount, 'J')
    local per_rotation = FORMAT_STRING:format(per_rotation_amount, 'J')

    if drain_amount > 0 then drain_primary_energy.drain = drain end

    -- This is the entity that is used to represent the miniloader.
    -- - it can be rotated
    -- - it has four different pictures

    ---@type data.InserterPrototype
    local inserter = {
        -- Prototype Base
        type                    = 'inserter',
        name                    = entity_name,
        order                   = params.order,
        localised_name          = params.localised_name,
        localised_description   = description,
        subgroup                = params.subgroup,
        hidden                  = false,
        hidden_in_factoriopedia = false,

        -- InserterPrototype
        extension_speed = speed_config.rotation_speed * 5,
        rotation_speed  = speed_config.rotation_speed,
        insert_position = { 0, 0 },
        pickup_position = { 0, 0 },

        platform_picture = {
            sheets = entity_sheets_gfx(params.tint, params.entity_gfx),
        },

        hand_base_picture              = util.empty_sprite(),
        hand_open_picture              = util.empty_sprite(),
        hand_closed_picture            = util.empty_sprite(),
        hand_base_shadow               = util.empty_sprite(),
        hand_open_shadow               = util.empty_sprite(),
        hand_closed_shadow             = util.empty_sprite(),
        energy_source                  = primary_energy,
        energy_per_movement            = '0.0001J',
        energy_per_rotation            = per_rotation,
        uses_inserter_stack_size_bonus = false, -- otherwise does not match belt speed
        allow_custom_vectors           = true,
        draw_held_item                 = false,
        use_easter_egg                 = false,
        filter_count                   = params.nerf_mode and 0 or 5,

        -- handle stacking, settings match the stack inserter prototype
        bulk                                  = normal_mode_stacking,
        wait_for_full_hand                    = false,
        grab_less_to_match_belt_stack         = normal_mode_stacking,
        -- Keep the Space Age hand bonus. Final fixes raise it if a belt stack needs a larger hand.
        stack_size_bonus                      = normal_mode_stacking and 4 or speed_config.stack_size_bonus,
        max_belt_stack_size                   = normal_stack_limit,
        enter_drop_mode_if_held_stack_spoiled = normal_mode_stacking,

        ---@diagnostic disable-next-line: undefined-global
        circuit_wire_max_distance = (not params.nerf_mode) and default_circuit_wire_max_distance or 0,
        draw_inserter_arrow       = false,
        chases_belt_items         = false,
        circuit_connector         = (not params.nerf_mode) and inserter_connector_definitions or nil,

        -- EntityWitHealthPrototype
        max_health             = 170,
        damaged_trigger_effect = {
            type = 'create-entity',
            entity_name = 'spark-explosion',
            offset_deviation = { { -0.5, -0.5 }, { 0.5, 0.5 } },
            offsets = { { 0, 1 } },
            damage_type_filters = 'fire',
        },
        dying_explosion        = compute_dash_prefix(explosion_gfx) .. 'underground-belt-explosion',
        resistances            = {
            {
                type = 'fire',
                percent = 60,
            },
            {
                type = 'impact',
                percent = 30,
            },
        },
        corpse                 = compute_dash_prefix(corpse_gfx) .. 'underground-belt-remnants',

        -- EntityPrototype
        icons = icon_gfx(params.tint, params.entity_gfx),

        collision_box           = { { -0.4, -0.4 }, { 0.4, 0.4 } },
        collision_mask          = collision_mask_util.get_default_mask('inserter'),
        selection_box           = { { -0.5, -0.5 }, { 0.5, 0.5 } },
        flags                   = { 'placeable-neutral', 'placeable-player', 'player-creation' },
        minable                 = { mining_time = 0.1, result = entity_name },
        selection_priority      = 50,
        impact_category         = 'metal',
        open_sound              = { filename = '__base__/sound/open-close/inserter-open.ogg', volume = 0.6 },
        close_sound             = { filename = '__base__/sound/open-close/inserter-close.ogg', volume = 0.5 },
        working_sound           = {
            match_progress_to_activity = true,
            sound = {
                variations = sound_variations('__base__/sound/inserter-basic', 5, 0.5, {
                    volume_multiplier('main-menu', 2),
                    volume_multiplier('tips-and-tricks', 1.8),
                }),
                audible_distance_modifier = 0.3,
            },
        },
        fast_replaceable_group  = 'mini-loader',
        icon_draw_specification = {
            scale = 0.5,
            scale_for_many = 0.75,
        },
    }

    apply_prototype_processors(params, inserter)

    ---@type data.InserterPrototype
    local hidden_inserter = meld(util.copy(inserter), {
        name = inserter_name,
        icons = meld.overwrite(icon_gfx(params.tint, 'internal', 'internal')),
        localised_name = params.internal_localised_name,
        localised_description = params.internal_localised_description,

        hidden = true,
        hidden_in_factoriopedia = true,
        energy_per_movement = '0.0001J',
        energy_per_rotation = '0.0001J',
        platform_picture = meld.overwrite(util.empty_sprite()),
        collision_mask = meld.overwrite(collision_mask_util.new_mask()),
        selection_box = { { 0, 0 }, { 0, 0 } },
        flags = meld.overwrite {
            'placeable-neutral',
            'placeable-player',
            'not-on-map',
            'not-deconstructable',
            'not-blueprintable',
            'hide-alt-info',
            'not-flammable',
            'not-upgradable',
            'not-in-kill-statistics',
            'not-in-made-in',
        },
        minable = meld.delete(),
        selection_priority = 0,
        allow_copy_paste = false,
        selectable_in_game = false,
        fast_replaceable_group = meld.delete(),
    })

    ---@cast hidden_inserter.flags -?
    hidden_inserter.flags[#hidden_inserter.flags + 1] = 'placeable-off-grid'

    apply_prototype_processors(params, hidden_inserter)

    ---@type data.LoaderPrototype
    local loader = {
        -- Prototype Base
        name                    = loader_name,
        localised_name          = params.localised_name,
        localised_description   = description,
        type                    = 'loader-1x1',
        order                   = params.order,
        subgroup                = params.subgroup,
        hidden                  = true,
        hidden_in_factoriopedia = true,

        -- LoaderPrototype
        structure                   = {
            direction_in = {
                sheets = entity_sheets_gfx(params.tint, params.entity_gfx),
            },
            direction_out = {
                sheets = entity_sheets_gfx(params.tint, params.entity_gfx, 192),
            },
            back_patch = {
                sheet = {
                    filename = const:png('entity/miniloader-structure-back-patch'),
                    priority = 'extra-high',
                    width = 192,
                    height = 192,
                    scale = 0.5,
                },
            },
            front_patch = {
                sheet = {
                    filename = const:png('entity/miniloader-structure-front-patch'),
                    priority = 'extra-high',
                    width = 192,
                    height = 192,
                    scale = 0.5,
                },
            },
        },
        filter_count                = params.nerf_mode and 0 or 5,
        structure_render_layer      = 'object',
        container_distance          = 0,
        allow_rail_interaction      = false,
        allow_container_interaction = false,
        per_lane_filters            = false,
        energy_source               = drain_primary_energy,
        energy_per_item             = per_item,

        max_belt_stack_size        = normal_stack_limit,
        adjustable_belt_stack_size = normal_mode_stacking,
        wait_for_full_stack        = false,
        respect_insert_limits      = true,

        ---@diagnostic disable-next-line: undefined-global
        circuit_wire_max_distance = default_circuit_wire_max_distance,

        -- EntityWitHealthPrototype
        max_health = 10,

        -- TransportBeltConnectablePrototype
    ---@diagnostic disable-next-line: need-check-nil
        belt_animation_set          = util.copy(data.raw['underground-belt']['underground-belt'].belt_animation_set),
        animation_speed_coefficient = 32,
        speed                       = params.speed,

        -- EntityPrototype
        icons = icon_gfx(params.tint, 'internal', 'internal'),

        collision_box      = { { -0.4, -0.4 }, { 0.4, 0.4 } },
        collision_mask     = { layers = { transport_belt = true } },
        selection_box      = { { -0.5, -0.5 }, { 0.5, 0.5 } },
        flags              = {
            'placeable-neutral',
            'placeable-player',
            'not-on-map',
            'not-deconstructable',
            'not-blueprintable',
            'hide-alt-info',
            'not-flammable',
            'not-upgradable',
            'not-in-kill-statistics',
            'not-in-made-in',
        },
        minable            = nil,
        selection_priority = 0,
        allow_copy_paste   = false,
        selectable_in_game = false,
    }

    -- hack to get the belt color right
    belt_color_selector(loader, belt_gfx)

    apply_prototype_processors(params, loader)

    local turbo_loader = meld(util.copy(loader), {
        name                        = const.loader_name(entity_name, true, false),
        container_distance          = 1,
        allow_rail_interaction      = true,
        allow_container_interaction = true,
        max_belt_stack_size         = speed_mode_stacking and stack_limit or 1,
        adjustable_belt_stack_size  = speed_mode_stacking,
    })

    local lane_filter_loader = meld(util.copy(turbo_loader), {
        name = const.loader_name(entity_name, true, true),
        filter_count = 2,
        per_lane_filters = true,
    })

    data:extend { inserter, hidden_inserter, loader, turbo_loader, lane_filter_loader }

    -- Factorio fixes wait_for_full_stack on the prototype, so only stacking tiers need variants.
    if speed_mode_stacking then
        for _, source in ipairs { turbo_loader, lane_filter_loader } do
            local full_stack_loader = util.copy(source)
            full_stack_loader.name = const.loader_name(entity_name, true, source.per_lane_filters, true)
            full_stack_loader.wait_for_full_stack = true
            data:extend { full_stack_loader }
        end
    end
end

---@param params miniloader.LoaderTemplate
local function create_recipe(params)
    local double_recipe = Framework.settings:startup_setting(const.settings_names.double_recipes)

    local ingredients = util.copy(params.ingredients())
    local name = assert(params.name)

    if double_recipe then
        for _, ingredient in pairs(ingredients) do
            ingredient.amount = ingredient.amount * 2
        end
    end

    ---@type data.RecipePrototype
    local recipe = {
        type           = 'recipe',
        name           = name,
        localised_name = params.localised_name,
        ingredients    = ingredients,
        enabled        = false,
        results        = {
            {
                type = 'item',
                name = name,
                amount = double_recipe and 2 or 1,
            },
        },
    }

    local prerequisites = params.prerequisites()

    ---@type data.TechnologyPrototype
    local technology = {
        type                  = 'technology',
        name                  = name,
        order                 = params.order,
        icons                 = technology_gfx(params.tint, params.entity_gfx),
        prerequisites         = prerequisites,
        research_trigger      = params.research_trigger,
        visible_when_disabled = false,
        effects               = {
            {
                type = 'unlock-recipe',
                recipe = name,
            },
        },
    }

    if not (technology.unit or technology.research_trigger) then
        assert(prerequisites[1])
        local main_prereq = assert(data.raw['technology'][prerequisites[1]])

        if main_prereq.unit then
            technology.unit = util.copy(main_prereq.unit)
        else
            technology.research_trigger = util.copy(main_prereq.research_trigger)
        end
    end

    data:extend { recipe, technology }
end

return {
    create_item = create_item,
    create_entity = create_entity,
    create_recipe = create_recipe,
    compute_dash_prefix = compute_dash_prefix,
}
