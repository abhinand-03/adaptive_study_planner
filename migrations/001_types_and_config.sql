-- =============================================================================
-- Migration 001: Migration Tracking, Configurable Level Thresholds & Helpers
-- Source of truth: schema.mmd (PostgreSQL 13+, built-in gen_random_uuid())
-- =============================================================================

BEGIN;

CREATE TABLE IF NOT EXISTS schema_migrations (
    version     TEXT        PRIMARY KEY,
    description TEXT        NOT NULL,
    applied_at  TIMESTAMPTZ NOT NULL DEFAULT now()
);

-- Configurable mastery level bands (weak < 50%, moderate 50-75%, strong > 75%).
-- Kept as table data (not a hardcoded enum) so thresholds can be tuned anytime.
CREATE TABLE mastery_thresholds (
    code                   TEXT         PRIMARY KEY CHECK (code ~ '^[a-z0-9_]{2,30}$'),
    display_name           TEXT         NOT NULL CHECK (btrim(display_name) <> ''),
    min_percent            NUMERIC(5,2) NOT NULL CHECK (min_percent >= 0 AND min_percent <= 100),
    max_percent            NUMERIC(5,2) NOT NULL CHECK (max_percent >= 0 AND max_percent <= 100),
    min_inclusive          BOOLEAN      NOT NULL DEFAULT true,
    max_inclusive          BOOLEAN      NOT NULL DEFAULT false,
    time_weight_multiplier NUMERIC(4,2) NOT NULL DEFAULT 1.00
                                        CHECK (time_weight_multiplier > 0 AND time_weight_multiplier <= 5),
    revision_interval_days INTEGER      NOT NULL DEFAULT 7
                                        CHECK (revision_interval_days >= 1 AND revision_interval_days <= 90),
    sort_order             SMALLINT     NOT NULL UNIQUE,
    is_active              BOOLEAN      NOT NULL DEFAULT true,
    updated_at             TIMESTAMPTZ  NOT NULL DEFAULT now(),
    CONSTRAINT chk_mastery_threshold_order CHECK (
        min_percent < max_percent
        OR (min_percent = max_percent AND min_inclusive AND max_inclusive)
    )
);

-- Seed default configurable bands:
--   weak     : [0, 50)
--   moderate : [50, 75]
--   strong   : (75, 100]
INSERT INTO mastery_thresholds (
    code, display_name, min_percent, max_percent, min_inclusive, max_inclusive,
    time_weight_multiplier, revision_interval_days, sort_order
) VALUES
    ('weak',     'Weak',     0.00,  50.00, true,  false, 1.50, 2, 1),
    ('moderate', 'Moderate', 50.00, 75.00, true,  true,  1.00, 5, 2),
    ('strong',   'Strong',   75.00, 100.00, false, true, 0.50, 7, 3);

-- Optional key/value tuning table (e.g. EWMA weight for mastery updates).
CREATE TABLE app_settings (
    key         TEXT          PRIMARY KEY CHECK (key ~ '^[a-z0-9_.]{3,60}$'),
    value_num   NUMERIC(10,4),
    value_text  TEXT,
    description TEXT          NOT NULL,
    updated_at  TIMESTAMPTZ   NOT NULL DEFAULT now()
);

INSERT INTO app_settings (key, value_num, description) VALUES
    ('mastery.recent_attempt_weight', 0.3000,
     'EWMA weight (0..1] applied to latest attempt accuracy when updating topic_mastery.');

INSERT INTO schema_migrations (version, description)
VALUES ('001', 'schema_migrations, mastery_thresholds, and app_settings')
ON CONFLICT (version) DO NOTHING;

COMMIT;
