-- migrate:up
ALTER TABLE moderation_logs
	ADD COLUMN required_actions moderation_action[] NOT NULL DEFAULT '{}';

-- migrate:down
ALTER TABLE moderation_logs
	DROP COLUMN required_actions;
