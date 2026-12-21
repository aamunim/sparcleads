-- D292: the console's help editor. The help tables are closed to every app role, so the editor reads them through
-- one list for platform.help: every article (with its 👍 / 👎 counts), tip and tour, all statuses, and the modules
-- an article or a tour step may name. Saving stays `platform_help_save`; comments stay `platform_help_feedback`.

create or replace function public.platform_help_list()
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
begin
    if not public.has_platform_permission('platform.help') then
        raise exception 'Platform access only.' using errcode = '42501';
    end if;
    return jsonb_build_object(
        'articles', coalesce((select jsonb_agg(to_jsonb(a) || jsonb_build_object(
                'up', (select count(*) from public.help_feedback f where f.article_key = a.key and f.helpful),
                'down', (select count(*) from public.help_feedback f where f.article_key = a.key and not f.helpful))
                order by a.category, a.key)
            from public.help_articles a), '[]'),
        'tips', coalesce((select jsonb_agg(to_jsonb(t) order by t.tip_key) from public.help_tips t), '[]'),
        'tours', coalesce((select jsonb_agg(to_jsonb(t) order by t.key) from public.help_tours t), '[]'),
        'modules', coalesce((select jsonb_agg(jsonb_build_object('key', m.key, 'name_en', m.name_en) order by m.sort, m.key)
            from public.modules m), '[]'));
end
$$;
revoke all on function public.platform_help_list() from public, anon;
grant execute on function public.platform_help_list() to authenticated;
