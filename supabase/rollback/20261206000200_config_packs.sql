-- Rollback of 20261206000200_config_packs.sql: saved packs, pack previews and applies, config history RPCs and
-- promote from practice go. Config versions already written stay.
drop function if exists public.platform_pack_save(uuid, text, text);
drop function if exists public.platform_packs_list();
drop function if exists public.platform_pack_preview(uuid, uuid);
drop function if exists public.platform_pack_apply(uuid, uuid, boolean, text, text[]);
drop function if exists public.platform_pack_delete(uuid);
drop function if exists public.config_history(text, integer, timestamptz);
drop function if exists public.config_version_get(uuid);
drop function if exists public.config_rollback(uuid);
drop function if exists public.sandbox_promote_preview();
drop function if exists public.sandbox_promote(text[]);
drop function if exists private.sandbox_require();
drop function if exists private.sandbox_of(uuid);
drop function if exists private.config_can_roll_back(public.config_versions);
drop function if exists private.json_diff(jsonb, jsonb);
drop function if exists private.config_require();
drop function if exists private.pack_require();
drop function if exists private.pack_apply_versioned(uuid, jsonb, boolean, text[], text, boolean);
drop function if exists private.pack_apply(uuid, jsonb, boolean, text[]);
drop function if exists private.pack_diff(uuid, jsonb);
drop function if exists private.pack_row_key(text[], jsonb);
drop function if exists private.pack_export(uuid, text[]);
drop function if exists private.pack_export_part(uuid, text);
drop function if exists private.pack_course_ids(uuid, jsonb);
drop function if exists private.pack_course_names(uuid, uuid[]);
drop function if exists private.pack_parts();
drop table if exists public.platform_packs;
