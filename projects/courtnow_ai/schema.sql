CREATE EXTENSION IF NOT EXISTS pgcrypto;

CREATE TABLE IF NOT EXISTS gyms (
    id text PRIMARY KEY DEFAULT gen_random_uuid()::text,
    data jsonb NOT NULL DEFAULT '{}'::jsonb,
    created_at timestamptz NOT NULL DEFAULT now(),
    updated_at timestamptz NOT NULL DEFAULT now()
);

CREATE TABLE IF NOT EXISTS queue_items (
    id text PRIMARY KEY DEFAULT gen_random_uuid()::text,
    gym_id text NOT NULL REFERENCES gyms(id) ON DELETE CASCADE,
    data jsonb NOT NULL DEFAULT '{}'::jsonb,
    created_at timestamptz NOT NULL DEFAULT now(),
    updated_at timestamptz NOT NULL DEFAULT now()
);

CREATE INDEX IF NOT EXISTS queue_items_gym_id_idx ON queue_items(gym_id);
CREATE INDEX IF NOT EXISTS queue_items_status_idx ON queue_items((data->>'status'));
CREATE INDEX IF NOT EXISTS queue_items_ticket_idx ON queue_items((data->>'ticketNumber'));

