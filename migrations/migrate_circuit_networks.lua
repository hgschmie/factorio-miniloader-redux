-- #54. Only the loader retained the wire selections made in the GUI.
This, Framework = require('lib.init')()

for _, ml_entity in pairs(This.MiniLoader:entities()) do
    if ml_entity.main.valid and ml_entity.loader.valid then
        local control = assert(ml_entity.loader.get_or_create_control_behavior())
        local config = ml_entity.config
        config.input_networks = control.input_networks or { red = true, green = true }
        config.output_networks = control.output_networks or { red = true, green = true }

        for _, inserter in pairs(ml_entity.inserters) do
            if inserter.valid then
                local inserter_control = assert(inserter.get_or_create_control_behavior())
                inserter_control.input_networks = config.input_networks
                inserter_control.output_networks = config.output_networks
            end
        end
    end
end
