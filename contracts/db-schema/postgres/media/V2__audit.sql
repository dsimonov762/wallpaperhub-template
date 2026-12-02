-- media-service: the audit trail, written by the database itself (README 11: "media-service: database triggers writing audit rows";
-- account audits in the application, catalog in a Mongo collection). A trigger sees every change to media_asset whoever makes it:
-- the upload, the pipeline, the delete, the cleanup jobs, a person with psql.
-- The trigger knows the row but not the caller. A service that wants an actor and a trace id on the row sets them for the
-- transaction before it writes:
--     SELECT set_config('app.actor_id', '<keycloak sub>', true), set_config('app.trace_id', '<32 hex digits>', true);
-- (true = local to the transaction). Without them actor_id and trace_id are NULL, which is what a system action looks like
-- (the pipeline, the sweeps). A value that is not a uuid, or not 32 lower-case hex digits, is ignored: auditing must never fail the change.
-- Never edit this file once applied: the next change is V3.

CREATE TABLE audit_log (
    id           bigint      GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    actor_id     uuid,                                                      -- NULL for system actions
    action       text        NOT NULL,                                      -- 'ASSET_CREATED', 'ASSET_READY', 'ASSET_REJECTED', 'ASSET_UPDATED', 'ASSET_DELETED'
    entity_type  text        NOT NULL,                                      -- 'asset'
    entity_id    text        NOT NULL,                                      -- the asset id, 'ast_...'
    before       jsonb,
    after        jsonb,
    trace_id     text,                                                      -- W3C trace id, to jump to Tempo
    created_at   timestamptz NOT NULL DEFAULT now(),

    CONSTRAINT audit_action_format   CHECK (action ~ '^[A-Z][A-Z0-9_]*$'),
    CONSTRAINT audit_trace_id_format CHECK (trace_id IS NULL OR trace_id ~ '^[0-9a-f]{32}$')
);

CREATE INDEX audit_entity_idx ON audit_log (entity_type, entity_id, created_at DESC);
CREATE INDEX audit_actor_idx  ON audit_log (actor_id, created_at DESC) WHERE actor_id IS NOT NULL;

COMMENT ON TABLE audit_log IS 'Who changed what and when, written by the trigger on media_asset. before/after hold the changed columns, never object keys, hashes or the palette.';

-- ---------------------------------------------------------------------------------------------------------------------
-- The columns that say something to a reader of the trail. Left out on purpose: original_key (storage layout), phash, blurhash and
-- palette (derived from the picture), updated_at and version (bookkeeping that changes with every write).
CREATE FUNCTION media_asset_audit_snapshot(r media_asset) RETURNS jsonb
    LANGUAGE sql IMMUTABLE
    AS $$ SELECT to_jsonb(r) - ARRAY['original_key', 'phash', 'blurhash', 'palette', 'updated_at', 'version'] $$;

CREATE FUNCTION media_asset_audit() RETURNS trigger
    LANGUAGE plpgsql
    AS $$
DECLARE
    actor      text := nullif(current_setting('app.actor_id', true), '');
    trace      text := nullif(current_setting('app.trace_id', true), '');
    old_snap   jsonb;
    new_snap   jsonb;
    before_chg jsonb;
    after_chg  jsonb;
BEGIN
    IF actor IS NOT NULL AND actor !~ '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$' THEN
        actor := NULL;
    END IF;
    IF trace IS NOT NULL AND trace !~ '^[0-9a-f]{32}$' THEN
        trace := NULL;
    END IF;

    IF TG_OP = 'INSERT' THEN
        INSERT INTO audit_log (actor_id, action, entity_type, entity_id, before, after, trace_id)
        VALUES (actor::uuid, 'ASSET_CREATED', 'asset', NEW.id, NULL, media_asset_audit_snapshot(NEW), trace);
        RETURN NULL;
    ELSIF TG_OP = 'DELETE' THEN
        INSERT INTO audit_log (actor_id, action, entity_type, entity_id, before, after, trace_id)
        VALUES (actor::uuid, 'ASSET_DELETED', 'asset', OLD.id, media_asset_audit_snapshot(OLD), NULL, trace);
        RETURN NULL;
    END IF;

    -- UPDATE: only the columns that changed, and nothing at all when only the bookkeeping did.
    old_snap := media_asset_audit_snapshot(OLD);
    new_snap := media_asset_audit_snapshot(NEW);
    SELECT jsonb_object_agg(n.key, n.value), jsonb_object_agg(n.key, coalesce(old_snap -> n.key, 'null'::jsonb))
      INTO after_chg, before_chg
      FROM jsonb_each(new_snap) AS n
     WHERE old_snap -> n.key IS DISTINCT FROM n.value;
    IF after_chg IS NULL THEN
        RETURN NULL;
    END IF;

    INSERT INTO audit_log (actor_id, action, entity_type, entity_id, before, after, trace_id)
    VALUES (actor::uuid,
            CASE WHEN OLD.status <> NEW.status AND NEW.status IN ('READY', 'REJECTED') THEN 'ASSET_' || NEW.status ELSE 'ASSET_UPDATED' END,
            'asset', NEW.id, before_chg, after_chg, trace);
    RETURN NULL;
END;
$$;

CREATE TRIGGER media_asset_audit
    AFTER INSERT OR UPDATE OR DELETE ON media_asset
    FOR EACH ROW EXECUTE FUNCTION media_asset_audit();

COMMENT ON FUNCTION media_asset_audit() IS 'Writes one audit_log row per change of media_asset. Variants are not audited: they are made and removed with their asset.';
