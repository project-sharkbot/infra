-- migrate:up
ALTER TABLE economy_players
	ADD COLUMN community_id uuid NOT NULL REFERENCES community(id) ON DELETE CASCADE,
	ADD CONSTRAINT economy_players_id_community_key UNIQUE (id, community_id);

ALTER TABLE economy_connections
	ADD COLUMN community_id uuid NOT NULL,
	DROP CONSTRAINT economy_connections_platform_platform_user_id_key,
	DROP CONSTRAINT economy_connections_player_id_fkey,
	ADD CONSTRAINT economy_connections_player_community_fkey
                FOREIGN KEY (player_id, community_id) REFERENCES economy_players(id, community_id) ON DELETE CASCADE,
	ADD CONSTRAINT economy_connections_community_platform_user_key
		UNIQUE (community_id, platform, platform_user_id);

ALTER TABLE economy_transactions
	DROP CONSTRAINT economy_transactions_player_id_fkey,
	ADD CONSTRAINT economy_transactions_player_id_fkey 
		FOREIGN KEY (player_id) REFERENCES economy_players(id) ON DELETE CASCADE;

-- migrate:down
ALTER TABLE economy_transactions
	DROP CONSTRAINT economy_transactions_player_id_fkey,
	ADD CONSTRAINT economy_transactions_player_id_fkey 
		FOREIGN KEY (player_id) REFERENCES economy_players(id);

ALTER TABLE economy_connections
	DROP CONSTRAINT economy_connections_community_platform_user_key,
	DROP CONSTRAINT economy_connections_player_community_fkey,
	ADD CONSTRAINT economy_connections_platform_platform_user_id_key UNIQUE (platform, platform_user_id),
	ADD CONSTRAINT economy_connections_player_id_fkey FOREIGN KEY (player_id) REFERENCES economy_players(id) ON DELETE CASCADE,
	DROP COLUMN community_id;

ALTER TABLE economy_players 
	DROP CONSTRAINT economy_players_id_community_key,
	DROP COLUMN community_id;
