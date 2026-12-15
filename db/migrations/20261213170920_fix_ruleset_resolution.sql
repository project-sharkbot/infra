-- migrate:up

ALTER TABLE ruleset_overrides
DROP CONSTRAINT ruleset_overrides_server_fk_channel_id_role_id_user_id_rule_key,
ADD UNIQUE NULLS NOT DISTINCT (platform, server_fk, channel_id, role_id, user_id),
ALTER COLUMN ruleset_id SET NOT NULL
;

CREATE OR REPLACE FUNCTION get_active_ruleset_for_context(
    p_server_fk character varying,
    p_channel_id character varying,
    p_user_id character varying,
    p_role_ids text[],
    p_platform public.platform_type
)
    RETURNS TABLE(ruleset_id uuid, ruleset_name character varying, is_server_wide boolean, override_priority integer)
    LANGUAGE plpgsql
AS $$
BEGIN
    RETURN QUERY
        SELECT
            r.id,
            r.ruleset_name,
            (ro.channel_id IS NULL AND ro.role_id IS NULL AND ro.user_id IS NULL) as is_server_wide, -- can only be false
            COALESCE(ro.priority, 0) as override_priority
        FROM ruleset_overrides ro
                 INNER JOIN rulesets r ON ro.ruleset_id = r.id
        WHERE
            ro.server_fk = p_server_fk
          AND ro.override_enabled = true
          AND (
            (ro.user_id IS NOT NULL AND ro.user_id = p_user_id)
                OR (ro.user_id IS NULL AND ro.role_id IS NULL AND ro.channel_id IS NOT NULL AND ro.channel_id = p_channel_id)
                OR (ro.user_id IS NULL AND ro.role_id IS NOT NULL AND p_role_ids IS NOT NULL AND ro.role_id = ANY(p_role_ids))
            )
          AND ro.platform = p_platform
        ORDER BY
            CASE
                WHEN ro.user_id IS NOT NULL THEN 4
                WHEN ro.role_id IS NOT NULL THEN 3
                WHEN ro.channel_id IS NOT NULL THEN 2
                END DESC,
            COALESCE(ro.priority, 0) DESC,
            ro.id DESC
        LIMIT 1;
    IF NOT FOUND THEN RETURN QUERY
        SELECT
            gar.ruleset_id,
            r.ruleset_name,
            true as is_server_wide,
            0 as override_priority
        FROM guild_active_ruleset gar INNER JOIN rulesets r ON gar.ruleset_id = r.id
        WHERE gar.platform_guild_id = p_server_fk
          AND gar.platform = p_platform;
    END IF;
END;
$$;



-- migrate:down
CREATE OR REPLACE FUNCTION get_active_ruleset_for_context(
    IN p_server_fk VARCHAR(255),
    IN p_channel_id VARCHAR(255),
    IN p_user_id VARCHAR(255),
    IN p_role_ids TEXT[],
    IN p_platform platform_type
) RETURNS TABLE(
    ruleset_id UUID,
    ruleset_name VARCHAR,
    is_server_wide BOOLEAN,
    override_priority INT
)
LANGUAGE plpgsql
AS $$
BEGIN
    RETURN QUERY
    SELECT 
        r.id,
        r.ruleset_name,
        (ro.channel_id IS NULL AND ro.role_id IS NULL AND ro.user_id IS NULL) as is_server_wide,
        COALESCE(ro.priority, 0) as override_priority
    FROM ruleset_overrides ro
    INNER JOIN rulesets r ON ro.ruleset_id = r.id
    WHERE 
        ro.server_fk = p_server_fk
        AND ro.override_enabled = true
        AND (
            (ro.user_id IS NOT NULL AND ro.user_id = p_user_id)
            OR (ro.user_id IS NULL AND ro.role_id IS NULL AND ro.channel_id IS NOT NULL AND ro.channel_id = p_channel_id)
            OR (ro.user_id IS NULL AND ro.role_id IS NOT NULL AND p_role_ids IS NOT NULL AND ro.role_id = ANY(p_role_ids))
            OR (ro.user_id IS NULL AND ro.role_id IS NULL AND ro.channel_id IS NULL)
        )
    ORDER BY 
        CASE 
            WHEN ro.user_id IS NOT NULL THEN 4
            WHEN ro.role_id IS NOT NULL THEN 3
            WHEN ro.channel_id IS NOT NULL THEN 2
            ELSE 1
        END DESC,
        COALESCE(ro.priority, 0) DESC
    LIMIT 1;
END;
$$;



ALTER TABLE ruleset_overrides
DROP CONSTRAINT ruleset_overrides_platform_server_fk_channel_id_role_id_use_key,
    ADD CONSTRAINT ruleset_overrides_server_fk_channel_id_role_id_user_id_rule_key UNIQUE (server_fk, channel_id, role_id, user_id, ruleset_id),
    ALTER COLUMN ruleset_id DROP NOT NULL;

