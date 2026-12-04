-- 3-F5a: number patterns (§3.15) and the document designer with its verify page (§3.16). D155–D157.

-- ---------------------------------------------------------------------------
-- Number patterns (§3.15)
-- ---------------------------------------------------------------------------

-- One pattern per document type. Student IDs keep their own rules (Settings → Student ID rules, 3-A).
create table public.number_patterns (
    id uuid primary key default gen_random_uuid(),
    institution_id uuid not null references public.institutions (id) on delete cascade,
    doc_type text not null check (doc_type in ('receipt', 'refund', 'offer_letter', 'admission_confirmation',
        'waitlist_letter', 'seat_offer_letter')),
    -- {YYYY} {YY} {SESSION} {CODE} {0…0} {CHECK} and fixed text; exactly one counter {0…0} (1–8 zeros)
    pattern text not null check (length(pattern) between 1 and 40),
    -- when the counter starts again: never, each year, each course, each year and course
    scope text not null default 'year' check (scope in ('never', 'year', 'course', 'year_course')),
    start_value bigint not null default 1 check (start_value between 0 and 99999999),
    -- [[from, to], …] numbers the counter never gives
    reserved jsonb not null default '[]' check (jsonb_typeof(reserved) = 'array' and jsonb_array_length(reserved) <= 20),
    version integer not null default 1,
    updated_by uuid references auth.users (id) on delete set null,
    updated_at timestamptz not null default now(),
    unique (institution_id, doc_type)
);

create table public.number_counters (
    institution_id uuid not null references public.institutions (id) on delete cascade,
    pattern_id uuid not null references public.number_patterns (id) on delete cascade,
    scope_key text not null check (length(scope_key) <= 100),
    last_value bigint not null default 0,
    primary key (institution_id, pattern_id, scope_key)
);

alter table public.number_patterns enable row level security;
alter table public.number_counters enable row level security;
create policy number_patterns_select on public.number_patterns for select to authenticated
    using (institution_id = (select public.current_institution_id()) and (select public.is_active_member()));
revoke all on public.number_patterns, public.number_counters from anon, authenticated;
grant select on public.number_patterns to authenticated;

create table public.document_templates (
    id uuid primary key default gen_random_uuid(),
    institution_id uuid not null references public.institutions (id) on delete cascade,
    doc_type text not null check (doc_type in ('receipt', 'refund_receipt', 'offer_letter', 'admission_confirmation',
        'admit_card', 'waitlist_letter', 'seat_offer_letter')),
    language text not null default 'bn' check (language in ('bn', 'en')),
    page text not null default 'A5' check (page in ('A4', 'A5', '80mm')),
    -- [{type: header|text|table|qr|signature|footer|spacer, text?, table?, align?, size?, bold?}]
    blocks jsonb not null check (jsonb_typeof(blocks) = 'array' and jsonb_array_length(blocks) between 1 and 40),
    -- 1, or 2 (office and student copies)
    copies integer not null default 1 check (copies in (1, 2)),
    signature_path text check (length(signature_path) <= 200),
    version integer not null default 1,
    published_at timestamptz,
    published_by uuid references auth.users (id) on delete set null,
    unique (institution_id, doc_type, language)
);

create table public.issued_documents (
    id uuid primary key default gen_random_uuid(),
    institution_id uuid not null references public.institutions (id) on delete cascade,
    doc_type text not null,
    number text not null check (length(number) <= 40),
    lead_id uuid references public.leads (id) on delete set null,
    payment_id uuid references public.fee_payments (id) on delete set null,
    test_id uuid references public.admission_tests (id) on delete set null,
    template_version integer,
    language text not null default 'bn',
    issued_at timestamptz not null default now(),
    issued_by uuid references auth.users (id) on delete set null default auth.uid(),
    status text not null default 'valid' check (status in ('valid', 'void')),
    voided_at timestamptz,
    -- for the public verify page /v/<token>
    verify_token text not null unique,
    -- the name initial shown on the verify page (no other personal data)
    holder_initial text check (length(holder_initial) <= 4)
);
create unique index issued_documents_number_key on public.issued_documents (institution_id, doc_type, lower(number));
create index issued_documents_lead_idx on public.issued_documents (institution_id, lead_id);
create index issued_documents_payment_idx on public.issued_documents (institution_id, payment_id);

alter table public.document_templates enable row level security;
alter table public.issued_documents enable row level security;
create policy document_templates_select on public.document_templates for select to authenticated
    using (institution_id = (select public.current_institution_id()) and (select public.is_active_member()));
create policy issued_documents_select on public.issued_documents for select to authenticated
    using (institution_id = (select public.current_institution_id()) and (select public.is_active_member()));
revoke all on public.document_templates, public.issued_documents from anon, authenticated;
grant select on public.document_templates, public.issued_documents to authenticated;


-- The Luhn (mod 10) check digit of the digits in a text.
create or replace function private.luhn_digit(p text)
returns text
language plpgsql
immutable
set search_path = ''
as $$
declare
    d text := regexp_replace(coalesce(p, ''), '[^0-9]', '', 'g');
    s integer := 0;
    i integer;
    x integer;
begin
    for i in 1 .. length(d) loop
        x := substr(d, length(d) - i + 1, 1)::int;
        if i % 2 = 1 then
            x := x * 2;
            if x > 9 then
                x := x - 9;
            end if;
        end if;
        s := s + x;
    end loop;
    return ((10 - s % 10) % 10)::text;
end
$$;

-- What is wrong with a pattern, or null.
create or replace function private.pattern_problem(p_pattern text)
returns text
language plpgsql
immutable
set search_path = ''
as $$
declare
    rest text;
begin
    if p_pattern is null or length(p_pattern) not between 1 and 40 then
        return 'A pattern is 1 to 40 characters.';
    end if;
    if (select count(*) from regexp_matches(p_pattern, '\{0+\}', 'g')) <> 1 then
        return 'A pattern needs exactly one counter like {0000}.';
    end if;
    if substring(p_pattern from '\{(0+)\}') !~ '^0{1,8}$' then
        return 'The counter has 1 to 8 zeros.';
    end if;
    rest := regexp_replace(p_pattern, '\{(YYYY|YY|SESSION|CODE|CHECK|0+)\}', '', 'g');
    if rest ~ '[{}]' then
        return 'Unknown part in the pattern: ' || coalesce(substring(rest from '\{[^}]*\}?'), rest) || '.';
    end if;
    return null;
end
$$;

create or replace function private.number_format(p_pattern text, p_year integer, p_code text, p_n bigint)
returns text
language sql
immutable
set search_path = ''
as $$
    select case when strpos(f, '{CHECK}') > 0 then replace(f, '{CHECK}', private.luhn_digit(replace(f, '{CHECK}', ''))) else f end
    from (select private.ref_format(p_pattern, p_year, p_code, p_n) as f) x
$$;

create or replace function private.number_scope(np public.number_patterns, p_year integer, p_course uuid)
returns text
language sql
immutable
set search_path = ''
as $$
    select case np.scope when 'never' then 'all' when 'year' then p_year::text
                         when 'course' then coalesce(p_course::text, '-') else p_year || ':' || coalesce(p_course::text, '-') end
$$;

-- Was this number already given (case-insensitive, per institution and document type)?
create or replace function private.number_used(p_institution_id uuid, p_doc_type text, p_number text)
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
    select case when p_doc_type in ('receipt', 'refund')
                then exists (select 1 from public.fee_payments p where p.institution_id = p_institution_id
                             and lower(p.receipt_no) = lower(p_number))
                else exists (select 1 from public.issued_documents d where d.institution_id = p_institution_id
                             and d.doc_type = p_doc_type and lower(d.number) = lower(p_number)) end
$$;

create or replace function private.number_reserved(np public.number_patterns, n bigint)
returns boolean
language sql
immutable
set search_path = ''
as $$
    select exists (select 1 from jsonb_array_elements(np.reserved) r where n between (r ->> 0)::bigint and (r ->> 1)::bigint)
$$;

-- The next numbers of a pattern. p_take: count one (in the caller's transaction, locked); otherwise
-- a preview of p_count numbers that takes no lock and counts nothing.
create or replace function private.number_next(np public.number_patterns, p_at timestamptz, p_course uuid, p_take boolean,
    p_count integer default 1)
returns text[]
language plpgsql
security definer
set search_path = ''
as $$
declare
    tz text := coalesce((select time_zone from public.institutions where id = np.institution_id), 'Asia/Dhaka');
    y integer := extract(year from coalesce(p_at, now()) at time zone tz)::int;
    v_code text := (select short_code from public.courses where id = p_course);
    v_scope text := private.number_scope(np, y, p_course);
    n bigint;
    v text;
    out text[] := '{}';
    tries integer := 0;
begin
    if p_take then
        insert into public.number_counters (institution_id, pattern_id, scope_key) values (np.institution_id, np.id, v_scope)
        on conflict do nothing;
        select last_value into n from public.number_counters
        where institution_id = np.institution_id and pattern_id = np.id and scope_key = v_scope for update;
    else
        n := coalesce((select last_value from public.number_counters
                       where institution_id = np.institution_id and pattern_id = np.id and scope_key = v_scope), 0);
    end if;
    n := greatest(n, np.start_value - 1);
    while coalesce(array_length(out, 1), 0) < greatest(p_count, 1) loop
        n := n + 1;
        tries := tries + 1;
        if tries > 100000 then
            raise exception 'No free number in this series. Change the pattern in Settings → Number patterns.' using errcode = '55000';
        end if;
        continue when private.number_reserved(np, n);
        v := private.number_format(np.pattern, y, v_code, n);
        if length(v) > 40 then
            raise exception 'The number % is longer than 40 characters.', v using errcode = '22023';
        end if;
        continue when private.number_used(np.institution_id, np.doc_type, v) or v = any (out);
        out := out || v;
    end loop;
    if p_take then
        update public.number_counters set last_value = n
        where institution_id = np.institution_id and pattern_id = np.id and scope_key = v_scope;
    end if;
    return out;
end
$$;

-- The built-in pattern of a type when the institution has not set one.
create or replace function private.number_default(p_doc_type text)
returns text
language sql
immutable
set search_path = ''
as $$
    select case p_doc_type when 'receipt' then 'RCP-{YYYY}-{00000}' when 'refund' then 'RFD-{YYYY}-{00000}'
        when 'offer_letter' then 'OFR-{YYYY}-{0000}' when 'admission_confirmation' then 'ADM-{YYYY}-{0000}'
        when 'waitlist_letter' then 'WLL-{YYYY}-{0000}' else 'SOF-{YYYY}-{0000}' end
$$;

-- Receipts follow their pattern when one is set; otherwise RCP-2026-00001 as before (D139).
create or replace function private.next_receipt(p_institution_id uuid, p_kind text, p_at timestamptz)
returns text
language plpgsql
security definer
set search_path = ''
as $$
declare
    np public.number_patterns;
    tz text := coalesce((select time_zone from public.institutions where id = p_institution_id), 'Asia/Dhaka');
    y integer := extract(year from p_at at time zone tz)::int;
    v bigint;
    v_prefix text := case when p_kind = 'refund' then 'RFD'
                          else coalesce(nullif(btrim(private.setting(p_institution_id, 'receipt_prefix') #>> '{}'), ''), 'RCP') end;
begin
    select * into np from public.number_patterns where institution_id = p_institution_id
        and doc_type = case when p_kind = 'refund' then 'refund' else 'receipt' end;
    if np.id is not null then
        return (private.number_next(np, p_at, null, true))[1];
    end if;
    insert into public.receipt_counters as rc (institution_id, kind, year, last) values (p_institution_id, p_kind, y, 1)
    on conflict (institution_id, kind, year) do update set last = rc.last + 1
    returning last into v;
    return v_prefix || '-' || y || '-' || lpad(v::text, 5, '0');
end
$$;

-- Settings → Number patterns: each type with its pattern (or the built-in one) and the next 5.
create or replace function public.number_patterns_list()
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
    inst uuid := public.current_institution_id();
begin
    if inst is null or not public.is_active_member() then
        raise exception 'Your account is not active.' using errcode = '42501';
    end if;
    return jsonb_build_object('can_edit', public.has_permission('settings.manage') and public.can_write(),
        'rows', (select jsonb_agg(jsonb_build_object('doc_type', k.t, 'id', np.id, 'custom', np.id is not null,
                'pattern', coalesce(np.pattern, private.number_default(k.t)), 'scope', coalesce(np.scope, 'year'),
                'start_value', coalesce(np.start_value, 1), 'reserved', coalesce(np.reserved, '[]'),
                'next', case when np.id is not null then to_jsonb(private.number_next(np, now(), null, false, 5)) end)
                order by k.o)
            from (values ('receipt', 1), ('refund', 2), ('offer_letter', 3), ('admission_confirmation', 4),
                         ('waitlist_letter', 5), ('seat_offer_letter', 6)) k(t, o)
            left join public.number_patterns np on np.institution_id = inst and np.doc_type = k.t));
end
$$;

-- Preview a pattern before saving: 5 numbers, nothing counted. p: {pattern, scope, start_value, reserved}.
create or replace function public.number_preview(p_doc_type text, p jsonb, p_course_id uuid default null)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
    inst uuid := public.current_institution_id();
    np public.number_patterns;
    problem text;
begin
    if inst is null or not public.is_active_member() then
        raise exception 'Your account is not active.' using errcode = '42501';
    end if;
    problem := private.pattern_problem(p ->> 'pattern');
    if problem is not null then
        return jsonb_build_object('problem', problem);
    end if;
    select * into np from public.number_patterns where institution_id = inst and doc_type = p_doc_type;
    np.id := coalesce(np.id, gen_random_uuid());
    np.institution_id := inst;
    np.doc_type := p_doc_type;
    np.pattern := p ->> 'pattern';
    np.scope := coalesce(p ->> 'scope', 'year');
    np.start_value := coalesce((p ->> 'start_value')::bigint, 1);
    np.reserved := coalesce(p -> 'reserved', '[]');
    return jsonb_build_object('next', to_jsonb(private.number_next(np, now(), p_course_id, false, 5)));
end
$$;

-- Save a pattern (or p = null: back to the built-in one). Numbers already given never change.
create or replace function public.number_pattern_save(p_doc_type text, p jsonb)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
    inst uuid := public.current_institution_id();
    problem text;
    r jsonb;
    prev bigint := -1;
begin
    if not (public.has_permission('settings.manage') and public.can_write()) then
        raise exception 'Only an admin can change number patterns.' using errcode = '42501';
    end if;
    if p_doc_type not in ('receipt', 'refund', 'offer_letter', 'admission_confirmation', 'waitlist_letter', 'seat_offer_letter') then
        raise exception 'Unknown document type.' using errcode = '22023';
    end if;
    if p is null then
        delete from public.number_patterns where institution_id = inst and doc_type = p_doc_type;
        return;
    end if;
    problem := private.pattern_problem(p ->> 'pattern');
    if problem is not null then
        raise exception '%', problem using errcode = '22023';
    end if;
    if jsonb_typeof(coalesce(p -> 'reserved', '[]')) <> 'array' then
        raise exception 'Check the reserved numbers.' using errcode = '22023';
    end if;
    for r in select value from jsonb_array_elements(coalesce(p -> 'reserved', '[]')) order by (value ->> 0)::bigint loop
        if jsonb_typeof(r) <> 'array' or jsonb_array_length(r) <> 2 or (r ->> 0)::bigint < 0
           or (r ->> 1)::bigint < (r ->> 0)::bigint then
            raise exception 'Each reserved range is from ≤ to.' using errcode = '22023';
        end if;
        if (r ->> 0)::bigint <= prev then
            raise exception 'Reserved ranges must not overlap.' using errcode = '22023';
        end if;
        prev := (r ->> 1)::bigint;
    end loop;
    insert into public.number_patterns (institution_id, doc_type, pattern, scope, start_value, reserved, updated_by)
    values (inst, p_doc_type, p ->> 'pattern', coalesce(p ->> 'scope', 'year'), coalesce((p ->> 'start_value')::bigint, 1),
        coalesce(p -> 'reserved', '[]'), auth.uid())
    on conflict (institution_id, doc_type) do update set pattern = excluded.pattern, scope = excluded.scope,
        start_value = excluded.start_value, reserved = excluded.reserved, updated_by = excluded.updated_by,
        updated_at = now(), version = public.number_patterns.version + 1;
end
$$;

-- ---------------------------------------------------------------------------
-- Document designer (§3.16)
-- ---------------------------------------------------------------------------

-- The variables a text block may use.
create or replace function private.document_vars()
returns text[]
language sql
immutable
set search_path = ''
as $$
    select array['name', 'first_name', 'student_id', 'course', 'course_bn', 'batch', 'year', 'institute', 'address',
        'office_phone', 'my_name', 'doc_number', 'issued_date', 'qr_verify', 'amount', 'amount_in_words_bn',
        'amount_in_words_en', 'receipt_no', 'method', 'txn_id', 'paid_at', 'received_by', 'fee_full', 'fee_discount',
        'fee_final', 'fee_paid', 'fee_due', 'admit_card_no', 'test_name', 'test_at', 'test_centre', 'test_room',
        'merit_rank', 'merit_marks', 'offer_until']
$$;

-- The built-in layout of each type, used until the institution publishes its own.
create or replace function private.document_default(p_doc_type text, p_language text)
returns jsonb
language sql
immutable
set search_path = ''
as $$
    select jsonb_build_object('page', case when p_doc_type in ('receipt', 'refund_receipt') then 'A5' else 'A4' end,
        'copies', 1, 'language', p_language, 'version', 0, 'blocks',
        jsonb_build_array(jsonb_build_object('type', 'header'),
            jsonb_build_object('type', 'text', 'bold', true, 'size', 'title', 'align', 'center', 'text',
                case p_doc_type
                    when 'receipt' then case when p_language = 'bn' then 'মানি রসিদ' else 'Money receipt' end
                    when 'refund_receipt' then case when p_language = 'bn' then 'টাকা ফেরতের রসিদ' else 'Refund receipt' end
                    when 'offer_letter' then case when p_language = 'bn' then 'ভর্তির প্রস্তাবপত্র' else 'Offer letter' end
                    when 'admission_confirmation' then case when p_language = 'bn' then 'ভর্তি নিশ্চিতকরণ' else 'Admission confirmation' end
                    when 'admit_card' then case when p_language = 'bn' then 'প্রবেশপত্র' else 'Admit card' end
                    when 'waitlist_letter' then case when p_language = 'bn' then 'অপেক্ষমাণ তালিকার চিঠি' else 'Waitlist letter' end
                    else case when p_language = 'bn' then 'আসন প্রস্তাবপত্র' else 'Seat offer letter' end end),
            jsonb_build_object('type', 'text', 'text', case when p_language = 'bn' then 'নং: {doc_number}    তারিখ: {issued_date}'
                else 'No.: {doc_number}    Date: {issued_date}' end),
            jsonb_build_object('type', 'text', 'text',
                case p_doc_type
                    when 'receipt' then case when p_language = 'bn'
                        then E'{name} ({student_id}) থেকে {course}-এর জন্য ৳{amount} ({amount_in_words_bn}) গ্রহণ করা হলো।\nমাধ্যম: {method} {txn_id}'
                        else E'Received ৳{amount} ({amount_in_words_en}) from {name} ({student_id}) for {course}.\nMethod: {method} {txn_id}' end
                    when 'refund_receipt' then case when p_language = 'bn'
                        then '{name}-কে ৳{amount} ({amount_in_words_bn}) ফেরত দেওয়া হলো।'
                        else 'Refunded ৳{amount} ({amount_in_words_en}) to {name}.' end
                    when 'admit_card' then case when p_language = 'bn'
                        then E'{name}\nপ্রবেশপত্র নং: {admit_card_no}\nপরীক্ষা: {test_name}, {test_at}\nকেন্দ্র: {test_centre} {test_room}'
                        else E'{name}\nAdmit card no.: {admit_card_no}\nTest: {test_name}, {test_at}\nCentre: {test_centre} {test_room}' end
                    when 'offer_letter' then case when p_language = 'bn'
                        then '{name}, {course}-এ আপনাকে ভর্তির প্রস্তাব দেওয়া হলো। {offer_until}-এর মধ্যে ভর্তি নিশ্চিত করুন।'
                        else '{name}, you are offered admission to {course}. Please confirm by {offer_until}.' end
                    when 'admission_confirmation' then case when p_language = 'bn'
                        then '{name} ({student_id}) {year} শিক্ষাবর্ষে {course}, {batch}-এ ভর্তি হয়েছেন।'
                        else '{name} ({student_id}) is admitted to {course}, {batch} for {year}.' end
                    when 'waitlist_letter' then case when p_language = 'bn'
                        then '{name}, {course}-এর অপেক্ষমাণ তালিকায় আপনার নাম আছে। আসন খালি হলে জানানো হবে।'
                        else '{name}, you are on the waitlist for {course}. We will tell you when a seat is free.' end
                    else case when p_language = 'bn'
                        then '{name}, {course}-এ একটি আসন খালি হয়েছে। {offer_until}-এর মধ্যে ভর্তি নিশ্চিত করুন।'
                        else '{name}, a seat in {course} is free for you. Please confirm by {offer_until}.' end end))
        || case when p_doc_type = 'receipt' then jsonb_build_array(jsonb_build_object('type', 'table', 'table', 'totals')) else '[]' end
        || jsonb_build_array(jsonb_build_object('type', 'qr'), jsonb_build_object('type', 'signature'),
            jsonb_build_object('type', 'footer', 'text', '{institute} · {office_phone}')))
$$;

-- What is wrong with a template's blocks, or null.
create or replace function private.document_problem(p_blocks jsonb)
returns text
language plpgsql
immutable
set search_path = ''
as $$
declare
    b jsonb;
    v text;
begin
    if jsonb_typeof(p_blocks) <> 'array' or jsonb_array_length(p_blocks) not between 1 and 40 then
        return 'A document has 1 to 40 blocks.';
    end if;
    for b in select value from jsonb_array_elements(p_blocks) loop
        if coalesce(b ->> 'type', '') not in ('header', 'text', 'table', 'qr', 'signature', 'footer', 'spacer') then
            return 'Unknown block: ' || coalesce(b ->> 'type', '?') || '.';
        end if;
        if b ->> 'type' = 'table' and coalesce(b ->> 'table', '') not in ('payments', 'fees', 'totals') then
            return 'Unknown table: ' || coalesce(b ->> 'table', '?') || '.';
        end if;
        if length(coalesce(b ->> 'text', '')) > 2000 then
            return 'A text block is at most 2000 characters.';
        end if;
        for v in select m[1] from regexp_matches(coalesce(b ->> 'text', ''), '\{([^{}]*)\}', 'g') m loop
            if not v = any (private.document_vars()) then
                return 'Unknown variable {' || v || '}.';
            end if;
        end loop;
    end loop;
    return null;
end
$$;

-- Settings → Documents: each type and language, published or built-in.
create or replace function public.document_templates_list()
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
    inst uuid := public.current_institution_id();
begin
    if inst is null or not public.is_active_member() then
        raise exception 'Your account is not active.' using errcode = '42501';
    end if;
    return jsonb_build_object('can_edit', public.has_permission('settings.manage') and public.can_write(),
        'variables', to_jsonb(private.document_vars()),
        'rows', (select jsonb_agg(coalesce(
                (select jsonb_build_object('doc_type', t.doc_type, 'language', t.language, 'page', t.page, 'copies', t.copies,
                    'blocks', t.blocks, 'version', t.version, 'published_at', t.published_at, 'custom', true)
                 from public.document_templates t where t.institution_id = inst and t.doc_type = k.t and t.language = lang.l),
                private.document_default(k.t, lang.l) || jsonb_build_object('doc_type', k.t, 'custom', false)) order by k.o, lang.l)
            from (values ('receipt', 1), ('refund_receipt', 2), ('admit_card', 3), ('offer_letter', 4), ('admission_confirmation', 5),
                         ('waitlist_letter', 6), ('seat_offer_letter', 7)) k(t, o)
            cross join (values ('bn'), ('en')) lang(l)));
end
$$;

-- Publish a template: {page, copies, blocks}; p = null goes back to the built-in one.
create or replace function public.document_template_save(p_doc_type text, p_language text, p jsonb)
returns integer
language plpgsql
security definer
set search_path = ''
as $$
declare
    inst uuid := public.current_institution_id();
    problem text;
    v integer;
begin
    if not (public.has_permission('settings.manage') and public.can_write()) then
        raise exception 'Only an admin can change documents.' using errcode = '42501';
    end if;
    if p_doc_type not in ('receipt', 'refund_receipt', 'offer_letter', 'admission_confirmation', 'admit_card',
                          'waitlist_letter', 'seat_offer_letter') or p_language not in ('bn', 'en') then
        raise exception 'Unknown document type.' using errcode = '22023';
    end if;
    if p is null then
        delete from public.document_templates where institution_id = inst and doc_type = p_doc_type and language = p_language;
        return 0;
    end if;
    problem := private.document_problem(p -> 'blocks');
    if problem is not null then
        raise exception '%', problem using errcode = '22023';
    end if;
    if coalesce(p ->> 'page', 'A5') not in ('A4', 'A5', '80mm') or coalesce((p ->> 'copies')::int, 1) not in (1, 2) then
        raise exception 'Check the page size and copies.' using errcode = '22023';
    end if;
    insert into public.document_templates (institution_id, doc_type, language, page, blocks, copies, published_at, published_by)
    values (inst, p_doc_type, p_language, coalesce(p ->> 'page', 'A5'), p -> 'blocks', coalesce((p ->> 'copies')::int, 1),
        now(), auth.uid())
    on conflict (institution_id, doc_type, language) do update set page = excluded.page, blocks = excluded.blocks,
        copies = excluded.copies, published_at = now(), published_by = excluded.published_by,
        version = public.document_templates.version + 1
    returning version into v;
    return v;
end
$$;

-- Issue (or print again) a document for a lead. p_ref: the payment for receipts, the test for an admit card.
-- Returns the number, the verify token, the template and the values; the app draws the PDF.
create or replace function public.document_issue(p_doc_type text, p_lead_id uuid, p_ref uuid default null, p_language text default null)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
    inst uuid := public.current_institution_id();
    l public.leads;
    lang text;
    tpl jsonb;
    d public.issued_documents;
    pay public.fee_payments;
    tm public.test_marks;
    t public.admission_tests;
    ml jsonb;
    np public.number_patterns;
    v_number text;
    v_course uuid;
    brand jsonb := coalesce(private.setting(inst, 'message_templates') -> 'institute', '{}');
    tz text := coalesce((select time_zone from public.institutions where id = inst), 'Asia/Dhaka');
    neg jsonb;
    vals jsonb;
begin
    if inst is null or not public.is_active_member() then
        raise exception 'Your account is not active.' using errcode = '42501';
    end if;
    if p_doc_type not in ('receipt', 'refund_receipt', 'offer_letter', 'admission_confirmation', 'admit_card',
                          'waitlist_letter', 'seat_offer_letter') then
        raise exception 'Unknown document type.' using errcode = '22023';
    end if;
    select * into l from public.leads where id = p_lead_id and institution_id = inst and deleted_at is null and merged_into is null;
    if l.id is null or not public.lead_visible(inst, l.assigned_to, l.created_by, l.course_ids, l.deleted_at, l.merged_into, l.banked_at) then
        raise exception 'Lead not found.' using errcode = 'P0002';
    end if;
    lang := coalesce(p_language, case when private.setting(inst, 'language_defaults') ->> 'ui' = 'en' then 'en' else 'bn' end);
    if lang not in ('bn', 'en') then
        lang := 'bn';
    end if;
    v_course := coalesce(l.admitted_course_id, l.pipeline_course_id, l.course_ids[1]);

    if p_doc_type in ('receipt', 'refund_receipt') then
        select * into pay from public.fee_payments where id = p_ref and institution_id = inst and lead_id = l.id
            and kind = case when p_doc_type = 'receipt' then 'payment' else 'refund' end;
        if pay.id is null then
            raise exception 'Payment not found.' using errcode = 'P0002';
        end if;
        v_course := coalesce(pay.course_id, v_course);
        select * into d from public.issued_documents where institution_id = inst and payment_id = pay.id;
        v_number := pay.receipt_no;
    elsif p_doc_type = 'admit_card' then
        select * into tm from public.test_marks where test_id = p_ref and lead_id = l.id and institution_id = inst;
        if tm.lead_id is null then
            raise exception 'This lead is not registered for the test.' using errcode = 'P0002';
        end if;
        select * into t from public.admission_tests where id = tm.test_id;
        v_course := t.course_id;
        select * into d from public.issued_documents where institution_id = inst and doc_type = 'admit_card'
            and test_id = t.id and lead_id = l.id and status = 'valid';
        v_number := tm.admit_card_no;
    else
        if p_doc_type = 'admission_confirmation' and l.admitted_at is null then
            raise exception 'This lead is not admitted.' using errcode = '55000';
        end if;
        select * into d from public.issued_documents where institution_id = inst and doc_type = p_doc_type
            and lead_id = l.id and status = 'valid' order by issued_at desc limit 1;
    end if;

    if d.id is null then
        if v_number is null then
            select * into np from public.number_patterns where institution_id = inst and doc_type = p_doc_type;
            if np.id is null then
                -- the built-in pattern, counted like a saved one
                insert into public.number_patterns (institution_id, doc_type, pattern, scope)
                values (inst, p_doc_type, private.number_default(p_doc_type), 'year')
                on conflict (institution_id, doc_type) do nothing;
                select * into np from public.number_patterns where institution_id = inst and doc_type = p_doc_type;
            end if;
            v_number := (private.number_next(np, now(), v_course, true))[1];
        end if;
        insert into public.issued_documents (institution_id, doc_type, number, lead_id, payment_id, test_id, template_version,
            language, verify_token, holder_initial, status, voided_at)
        values (inst, p_doc_type, v_number, l.id, pay.id, t.id,
            (select version from public.document_templates where institution_id = inst and doc_type = p_doc_type and language = lang),
            lang, private.random_token(), upper(left(btrim(l.name), 1)),
            case when pay.voided_at is not null then 'void' else 'valid' end, pay.voided_at)
        returning * into d;
        insert into public.lead_activity (institution_id, lead_id, user_id, action, details)
        values (inst, l.id, auth.uid(), 'document_issued', jsonb_build_object('document_id', d.id, 'doc_type', p_doc_type,
            'number', d.number));
    end if;

    select coalesce((select jsonb_build_object('page', x.page, 'copies', x.copies, 'blocks', x.blocks, 'version', x.version,
                        'language', x.language)
                     from public.document_templates x where x.institution_id = inst and x.doc_type = p_doc_type and x.language = lang),
                    private.document_default(p_doc_type, lang)) into tpl;
    if t.id is null and p_doc_type in ('offer_letter', 'seat_offer_letter') then
        -- the newest test this lead sat with a published merit list, for {merit_rank} and {offer_until}
        select * into t from public.admission_tests x where x.institution_id = inst
            and exists (select 1 from public.test_marks m where m.test_id = x.id and m.lead_id = l.id)
        order by x.held_at desc nulls last limit 1;
        select * into tm from public.test_marks where test_id = t.id and lead_id = l.id;
    end if;
    if t.id is not null then
        select jsonb_build_object('rank', r ->> 'rank', 'marks', r ->> 'marks', 'offer_until', m.offer_until) into ml
        from public.merit_lists m cross join lateral jsonb_array_elements(m.list) r
        where m.test_id = t.id and m.is_current and r ->> 'lead_id' = l.id::text limit 1;
    end if;
    select private.neg_numbers(n.id) into neg from public.lead_negotiations n where n.lead_id = l.id and n.course_id = v_course;

    vals := jsonb_build_object(
        'name', l.name, 'first_name', split_part(btrim(l.name), ' ', 1), 'student_id', coalesce(l.student_ref, ''),
        'course', coalesce((select name from public.courses where id = v_course), ''),
        'course_bn', coalesce((select coalesce(name_bn, name) from public.courses where id = v_course), ''),
        'batch', coalesce((select name from public.batches where id = l.admitted_batch_id), ''),
        'year', coalesce((select name from public.academic_years where id = l.academic_year_id), ''),
        'institute', coalesce(nullif(brand ->> 'name', ''), (select name from public.institutions where id = inst)),
        'address', coalesce(brand ->> 'address', ''), 'office_phone', coalesce(brand ->> 'phone', ''),
        'my_name', coalesce((select full_name from public.profiles where id = auth.uid()), ''),
        'doc_number', d.number, 'issued_date', to_char(d.issued_at at time zone tz, 'DD Mon YYYY'),
        'amount', coalesce(pay.amount, 0), 'receipt_no', coalesce(pay.receipt_no, ''), 'method', coalesce(pay.method, ''),
        'txn_id', coalesce(pay.txn_id, ''), 'paid_at', coalesce(to_char(pay.paid_at at time zone tz, 'DD Mon YYYY'), ''),
        'received_by', coalesce((select full_name from public.profiles where id = pay.received_by), ''),
        'fee_full', coalesce(neg ->> 'full', ''), 'fee_discount', coalesce(neg ->> 'discount', ''),
        'fee_final', coalesce(neg ->> 'final', ''), 'fee_paid', coalesce(l.fee_paid::text, ''), 'fee_due', coalesce(l.fee_due::text, ''),
        'admit_card_no', coalesce(tm.admit_card_no, ''), 'test_name', coalesce(t.name, ''),
        'test_at', coalesce(to_char(t.held_at at time zone tz, 'DD Mon YYYY HH12:MI AM'), ''), 'test_centre', coalesce(t.centre, ''),
        'test_room', coalesce(tm.room, ''), 'merit_rank', coalesce(ml ->> 'rank', ''), 'merit_marks', coalesce(ml ->> 'marks', ''),
        'offer_until', coalesce(to_char((ml ->> 'offer_until')::timestamptz at time zone tz, 'DD Mon YYYY'), ''));
    return jsonb_build_object('id', d.id, 'doc_type', d.doc_type, 'number', d.number, 'status', d.status,
        'issued_at', d.issued_at, 'verify_token', d.verify_token, 'template', tpl, 'values', vals,
        'logo_path', (select case when b ? 'logo_path' then 'branding/' || inst || '/' || (b ->> 'logo_path') end
                      from (select private.setting(inst, 'branding') as b) x),
        'tables', jsonb_build_object(
            'payments', coalesce((select jsonb_agg(jsonb_build_object('receipt_no', x.receipt_no, 'kind', x.kind, 'amount', x.amount,
                    'method', x.method, 'paid_at', x.paid_at) order by x.paid_at)
                from public.fee_payments x where x.lead_id = l.id and x.voided_at is null), '[]'),
            'fees', coalesce(neg -> 'items', '[]'),
            'totals', jsonb_build_object('full', neg -> 'full', 'discount', neg -> 'discount', 'final', neg -> 'final',
                'paid', l.fee_paid, 'due', l.fee_due)));
end
$$;

-- A lead's documents (the lead page).
create or replace function public.lead_documents(p_lead_id uuid)
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
    inst uuid := public.current_institution_id();
    l public.leads;
begin
    select * into l from public.leads where id = p_lead_id and institution_id = inst;
    if l.id is null or not public.is_active_member()
       or not public.lead_visible(inst, l.assigned_to, l.created_by, l.course_ids, l.deleted_at, l.merged_into, l.banked_at) then
        raise exception 'Lead not found.' using errcode = 'P0002';
    end if;
    return jsonb_build_object('can_void', public.has_permission('settings.manage') and public.can_write(),
        'rows', coalesce((select jsonb_agg(jsonb_build_object('id', d.id, 'doc_type', d.doc_type, 'number', d.number,
                'status', d.status, 'issued_at', d.issued_at, 'payment_id', d.payment_id, 'test_id', d.test_id,
                'issued_by', p.full_name) order by d.issued_at desc)
            from public.issued_documents d left join public.profiles p on p.id = d.issued_by
            where d.institution_id = inst and d.lead_id = l.id), '[]'));
end
$$;

-- Void a letter (receipts are voided with their payment).
create or replace function public.document_void(p_id uuid)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
    inst uuid := public.current_institution_id();
    d public.issued_documents;
begin
    if not (public.has_permission('settings.manage') and public.can_write()) then
        raise exception 'Only an admin can void documents.' using errcode = '42501';
    end if;
    select * into d from public.issued_documents where id = p_id and institution_id = inst for update;
    if d.id is null then
        raise exception 'Document not found.' using errcode = 'P0002';
    end if;
    if d.payment_id is not null then
        raise exception 'Void the payment to void its receipt.' using errcode = '55000';
    end if;
    update public.issued_documents set status = 'void', voided_at = now() where id = d.id;
    if d.lead_id is not null then
        insert into public.lead_activity (institution_id, lead_id, user_id, action, details)
        values (inst, d.lead_id, auth.uid(), 'document_voided', jsonb_build_object('document_id', d.id, 'doc_type', d.doc_type,
            'number', d.number));
    end if;
end
$$;

-- A voided payment voids its receipt.
create or replace function private.fee_payments_void_doc()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
    update public.issued_documents set status = 'void', voided_at = new.voided_at
    where institution_id = new.institution_id and payment_id = new.id and status = 'valid';
    return new;
end
$$;
create trigger fee_payments_void_doc after update of voided_at on public.fee_payments
    for each row when (old.voided_at is null and new.voided_at is not null) execute function private.fee_payments_void_doc();

-- The public verify page /v/<token>: institution, type, number, date, status and the name initial only.
create or replace function public.verify_document(p_token text)
returns jsonb
language sql
stable
security definer
set search_path = ''
as $$
    select jsonb_build_object('institution', i.name, 'institution_bn', i.name_bn, 'doc_type', d.doc_type, 'number', d.number,
        'issued_at', d.issued_at, 'status', d.status, 'initial', d.holder_initial,
        'logo_path', (select case when b ? 'logo_path' then 'branding/' || i.id || '/' || (b ->> 'logo_path') end
                      from (select private.setting(i.id, 'branding') as b) x))
    from public.issued_documents d join public.institutions i on i.id = d.institution_id
    where p_token ~ '^[A-Za-z0-9_-]{32,64}$' and d.verify_token = p_token
      and i.status not in ('pending_deletion', 'deleted')
$$;

grant execute on function public.verify_document(text) to anon, authenticated;
