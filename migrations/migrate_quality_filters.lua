-- #50. The cache recorded quality-only filters even when the inserters
-- never received them. Reapply manual filters once on affected Miniloaders.
This, Framework = require('lib.init')()

for _, ml_entity in pairs(This.MiniLoader:entities()) do
    if ml_entity.main.valid and ml_entity.loader.valid and not ml_entity.config.circuit_set_filters then
        for _, filter in pairs(ml_entity.config.filters or {}) do
            if not filter.name and filter.quality then
                ml_entity.state.filters = {}
                This.Config:resyncEntities(ml_entity)
                break
            end
        end
    end
end
