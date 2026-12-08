-- migrate:up
CREATE TYPE moderation_action AS ENUM (
	'delete_message',
	'warn',
	'timed_ban',
	'perma_ban',
	'kick'
);

CREATE TYPE action_outcome AS ENUM (
	'applied',
	'failed_missing_permissions',
	'failed_role_hierarchy',
	'failed_user_unreachable',
	'failed_other'
);

CREATE TABLE moderation_action_results (
	log_id uuid NOT NULL,
	action moderation_action NOT NULL,
	outcome action_outcome NOT NULL,
	detail TEXT,
	reported_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),

	CONSTRAINT moderation_action_results_log_id_fkey FOREIGN KEY (log_id) REFERENCES moderation_logs(id) ON DELETE CASCADE,
	CONSTRAINT moderation_action_results_pkey PRIMARY KEY (log_id, action),
	CONSTRAINT moderation_action_results_detail_length_check CHECK (LENGTH(detail) <= 1000)
);

-- migrate:down
DROP TABLE moderation_action_results;
DROP TYPE action_outcome;
DROP TYPE moderation_action;
