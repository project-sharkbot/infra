-- migrate:up
ALTER TABLE ruleset_overrides
    ADD COLUMN platform platform_type NOT NULL,
    ADD FOREIGN KEY (server_fk, platform) REFERENCES community_guilds(platform_guild_id, platform) ON DELETE CASCADE
;

DROP INDEX idx_ruleset_overrides_server_priority;
CREATE INDEX idx_ruleset_overrides_server_priority ON ruleset_overrides(platform, server_fk, priority);

DROP INDEX idx_logs_guild;
CREATE INDEX idx_logs_guild ON moderation_logs(platform, server_fk, created_at);

-- migrate:down

DROP INDEX idx_ruleset_overrides_server_priority;
CREATE INDEX idx_ruleset_overrides_server_priority ON public.ruleset_overrides USING btree (server_fk, priority);

ALTER TABLE ruleset_overrides
    DROP CONSTRAINT ruleset_overrides_server_fk_platform_fkey,
    DROP COLUMN platform;

DROP INDEX idx_logs_guild;
CREATE INDEX idx_logs_guild ON public.moderation_logs USING btree (server_fk, created_at);
