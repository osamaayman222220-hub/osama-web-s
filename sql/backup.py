#!/usr/bin/env python3
"""رعاية — نسخة احتياطية كاملة: بيانات كل جدول + المخطط، خارج المشروع.

الطريقة: Management API /database/query. كل جدول بيتاخد مرة واحدة كـ JSON
كاملاً (json_agg) — البيانات هنا صغيرة، فمفيش داعي لصفحات.

المخرجات في /workspace/reaya/backups/<timestamp>/:
  data/<table>.json      صفوف الجدول كاملة
  schema.sql             DDL مولّد من الكتالوج (جداول، قيود، فهارس، سياسات، دوال، فيوهات، تريجرز، enums)
  schema_catalog.json    تعريفات الكتالوج زي ما هي (pg_get_*def) للمراجعة
  manifest.json          عدد الصفوف لكل جدول + الأحجام + بصمات
  README.txt             ما اللي في النسخة وما اللي مش فيها
"""
import json, os, subprocess, sys, datetime, hashlib

PAT = open('/home/sandbox/.vault/supabase-access-token-c30c6f/password').read().strip()
REF = 'tfolrgauojmbeofartaq'
URL = f'https://api.supabase.com/v1/projects/{REF}/database/query'


def query(sql, timeout=120):
    body = json.dumps({'query': sql})
    p = subprocess.run(
        ['curl', '-sS', '-X', 'POST', '-H', f'Authorization: Bearer {PAT}',
         '-H', 'Content-Type: application/json', '--data-binary', '@-', URL],
        input=body, capture_output=True, text=True, timeout=timeout)
    out = p.stdout
    try:
        return json.loads(out)
    except Exception:
        return {'__error__': out[:2000], '__stderr__': p.stderr[:500]}


def main():
    ts = datetime.datetime.now().strftime('%Y-%m-%d_%H%M')
    root = f'/workspace/reaya/backups/{ts}'
    os.makedirs(f'{root}/data', exist_ok=True)

    tables = [r['table_name'] for r in query(
        "select c.relname as table_name from pg_class c join pg_namespace n on n.oid=c.relnamespace "
        "where n.nspname='public' and c.relkind='r' order by 1")]
    if not isinstance(tables, list):
        print('failed to list tables', tables)
        sys.exit(1)

    manifest = {'taken_at': datetime.datetime.now().isoformat(), 'project': REF,
                'tables': {}, 'schema': {}}

    failures = []
    for t in tables:
        rows = query(f'select coalesce(json_agg(x), \'[]\'::json) as data from public."{t}" x')
        # أي حاجة مش قائمة صفوف = فشل. خطأ SQL بيرجع dict فيه message، مش '__error__'.
        if not isinstance(rows, list):
            err = rows.get('message') if isinstance(rows, dict) else None
            err = (err or str(rows))[:300]
            manifest['tables'][t] = {'error': err}
            failures.append(f'{t}: {err[:120]}')
            continue
        if not rows:
            failures.append(f'{t}: empty response')
            continue
        data = rows[0]['data'] if rows else []
        path = f'{root}/data/{t}.json'
        with open(path, 'w') as f:
            json.dump(data, f, ensure_ascii=False, indent=1)
        blob = json.dumps(data, ensure_ascii=False).encode()
        manifest['tables'][t] = {'rows': len(data), 'bytes': len(blob),
                                 'sha256': hashlib.sha256(blob).hexdigest()[:16]}



    # فحص مستقل لعدد الصفوف: استعلام واحد لكل الجداول، مش واحد لكل جدول.
    union = ' union all '.join(
        f"select '{t}' as t, count(*)::int as c from public.\"{t}\"" for t in tables)
    live_counts = query(union)
    if isinstance(live_counts, list):
        for row in live_counts:
            t, c = row['t'], row['c']
            got = manifest['tables'].get(t, {}).get('rows')
            if got is None:
                continue
            if got != c:
                failures.append(f'{t}: file has {got} rows, database says {c}')
    else:
        failures.append('could not verify row counts at all')

    # ── المخطط ──
    cols = query("""
      select c.table_name, c.ordinal_position, c.column_name, c.data_type,
             c.character_maximum_length, c.numeric_precision, c.numeric_scale,
             c.is_nullable, c.column_default, c.is_generated, c.generation_expression,
             c.udt_name
        from information_schema.columns c
        join information_schema.tables t
          on t.table_schema=c.table_schema and t.table_name=c.table_name
       where c.table_schema='public' and t.table_type='BASE TABLE'
       order by c.table_name, c.ordinal_position""")
    cons = query("""
      select conrelid::regclass::text as tbl, conname, contype, pg_get_constraintdef(oid) as def
        from pg_constraint
       where connamespace='public'::regnamespace and conrelid::regclass::text not like 'pg_%'
       order by 1,2""")
    idx = query("select tablename, indexname, indexdef from pg_indexes where schemaname='public' order by 1,2")
    pol = query("select tablename, policyname, cmd, roles::text as roles, qual, with_check from pg_policies where schemaname='public' order by 1,2")
    fns = query("""
      select n.nspname, p.proname, pg_get_function_identity_arguments(p.oid) as args,
             pg_get_functiondef(p.oid) as def
        from pg_proc p join pg_namespace n on n.oid=p.pronamespace
       where n.nspname='public' and p.prokind in ('f','p') and p.proname not like 'pg_%'
       order by 2,3""")
    views = query("""
      select c.relname, c.relkind, pg_get_viewdef(c.oid, true) as def
        from pg_class c join pg_namespace n on n.oid=c.relnamespace
       where n.nspname='public' and c.relkind in ('v','m') order by 1""")
    trg = query("""
      select c.relname as tbl, t.tgname, pg_get_triggerdef(t.oid) as def
        from pg_trigger t join pg_class c on c.oid=t.tgrelid
        join pg_namespace n on n.oid=c.relnamespace
       where n.nspname='public' and not t.tgisinternal order by 1,2""")
    enums = query("""
      select t.typname, string_agg(e.enumlabel, ',' order by e.enumsortorder) as labels
        from pg_type t join pg_enum e on e.enumtypid=t.oid
        join pg_namespace n on n.oid=t.typnamespace
       where n.nspname='public' group by 1 order by 1""")
    crons = query("select jobname, schedule, command, active from cron.job order by 1")
    rls = query("""
      select c.relname, c.relrowsecurity from pg_class c join pg_namespace n on n.oid=c.relnamespace
       where n.nspname='public' and c.relkind='r' order by 1""")

    catalog = {'columns': cols, 'constraints': cons, 'indexes': idx, 'policies': pol,
               'functions': fns, 'views': views, 'triggers': trg, 'enums': enums,
               'cron_jobs': crons, 'rls_enabled': rls}
    with open(f'{root}/schema_catalog.json', 'w') as f:
        json.dump(catalog, f, ensure_ascii=False, indent=1)

    # ── schema.sql مقروء ──
    out = []
    out.append('-- رعاية: مخطط public مولّد من كتالوج القاعدة (ليس pg_dump)')
    out.append(f'-- {datetime.datetime.now().isoformat()} — المشروع {REF}')
    out.append('-- ملاحظة: البيانات في data/*.json، والتعريفات الخام في schema_catalog.json.')
    out.append('')
    if isinstance(enums, list) and enums:
        out.append('-- ===== ENUMS =====')
        for e in enums:
            labels = ', '.join("'" + x + "'" for x in e['labels'].split(','))
            out.append(f"create type public.{e['typname']} as enum ({labels});")
        out.append('')
    by_table = {}
    if isinstance(cols, list):
        for c in cols:
            by_table.setdefault(c['table_name'], []).append(c)
    rlsmap = {r['relname']: r['relrowsecurity'] for r in rls} if isinstance(rls, list) else {}
    cons_by = {}
    if isinstance(cons, list):
        for c in cons:
            cons_by.setdefault(c['tbl'], []).append(c)
    pending_constraints = []
    for t, cs in by_table.items():
        out.append(f'-- ===== {t} =====')
        defs = []
        for c in cs:
            typ = c['data_type']
            if typ == 'character varying' and c['character_maximum_length']:
                typ = f"varchar({c['character_maximum_length']})"
            elif typ == 'numeric' and c['numeric_precision']:
                typ = f"numeric({c['numeric_precision']},{c['numeric_scale']})"
            elif typ == 'USER-DEFINED':
                typ = f"public.{c['udt_name']}"
            elif typ == 'ARRAY':
                typ = c['udt_name'].lstrip('_') + '[]'
            line = f'  "{c["column_name"]}" {typ}'
            if c['is_generated'] == 'ALWAYS' and c['generation_expression']:
                line += f" generated always as ({c['generation_expression']}) stored"
            elif c['column_default'] is not None:
                line += f" default {c['column_default']}"
            if c['is_nullable'] == 'NO':
                line += ' not null'
            defs.append(line)
        out.append(f'create table public.{t} (\n' + ',\n'.join(defs) + '\n);')
        for c in cons_by.get(t, []):
            pending_constraints.append(
                f"alter table public.{t} add constraint {c['conname']} {c['def']};")
        if rlsmap.get(t):
            out.append(f'alter table public.{t} enable row level security;')
        out.append('')
    if pending_constraints:
        out.append('-- ===== CONSTRAINTS (بعد كل الجداول، عشان المفاتيح الأجنبية) =====')
        out.extend(pending_constraints)
        out.append('')
    if isinstance(idx, list):
        out.append('-- ===== INDEXES =====')
        for i in idx:
            out.append(i['indexdef'] + ';')
        out.append('')
    if isinstance(pol, list) and pol:
        out.append('-- ===== POLICIES =====')
        for p in pol:
            cmd = {'r': 'select', 'a': 'insert', 'w': 'update', 'd': 'delete', 'ALL': 'all', '*': 'all'}.get(p['cmd'], p['cmd'])
            roles = (p['roles'] or '{public}').strip('{}').replace(' ', '')
            s = f"create policy \"{p['policyname']}\" on public.{p['tablename']} for {cmd} to {roles}"
            if p.get('qual'):
                s += f" using ({p['qual']})"
            if p.get('with_check'):
                s += f" with check ({p['with_check']})"
            out.append(s + ';')
        out.append('')
    if isinstance(views, list):
        out.append('-- ===== VIEWS =====')
        for v in views:
            out.append(f"create or replace view public.{v['relname']} as\n{v['def']}")
        out.append('')
    if isinstance(fns, list):
        out.append('-- ===== FUNCTIONS =====')
        for f in fns:
            out.append(f['def'] + ';')
        out.append('')
    if isinstance(trg, list):
        out.append('-- ===== TRIGGERS =====')
        for t in trg:
            out.append(t['def'] + ';')
        out.append('')
    if isinstance(crons, list):
        out.append('-- ===== CRON JOBS =====')
        for c in crons:
            cmd = c['command'].replace("'", "''")
            out.append(f"select cron.schedule('{c['jobname']}', '{c['schedule']}', '{cmd}');")
    with open(f'{root}/schema.sql', 'w') as f:
        f.write('\n'.join(out) + '\n')

    manifest['schema'] = {
        'tables': len(by_table),
        'constraints': len(cons) if isinstance(cons, list) else 0,
        'indexes': len(idx) if isinstance(idx, list) else 0,
        'policies': len(pol) if isinstance(pol, list) else 0,
        'functions': len(fns) if isinstance(fns, list) else 0,
        'views': len(views) if isinstance(views, list) else 0,
        'triggers': len(trg) if isinstance(trg, list) else 0,
    }
    with open(f'{root}/manifest.json', 'w') as f:
        json.dump(manifest, f, ensure_ascii=False, indent=1)

    with open(f'{root}/README.txt', 'w') as f:
        f.write("""رعاية — نسخة احتياطية يدوية
===========================
فيها: بيانات كل جدول في public (data/*.json)، ومخطط مولّد من كتالوج القاعدة
(schema.sql)، والتعريفات الخام (schema_catalog.json)، وmanifest.json بعدد
الصفوف وبصمة كل جدول.

مش فيها (وده مهم):
- أسرار Vault (reaya_anon_key، carenest_visit_encryption_key) — النسخ بتستثنيها.
- تاريخ الميجريشنز (supabase_migrations) — الأوامر نفسها في المستودع في sql/.
- مخطط auth و storage وبياناتهما، وكلمات سر أدوار مخصصة.
- أي حاجة بره schema public.

يعني: النسخة دي بتسترجع البيانات والمخطط اللي إحنا كتبناه، مش المشروع ككل.
مش بديل عن النسخ اليومي بتاع Pro، ومش خطة تعافي من كارثة.
""")

    # مقارنة بالنسخة السابقة: جدول كان فيه صفوف وبقى صفر = فشل، مش فرق طبيعي.
    prev_dirs = sorted(d for d in os.listdir('/workspace/reaya/backups')
                       if d != ts and os.path.isdir(f'/workspace/reaya/backups/{d}'))
    if prev_dirs:
        prev = json.load(open(f'/workspace/reaya/backups/{prev_dirs[-1]}/manifest.json'))
        manifest['previous'] = prev_dirs[-1]
        for t, info in manifest['tables'].items():
            pv = prev.get('tables', {}).get(t, {}).get('rows')
            if pv and pv > 0 and info.get('rows') == 0:
                failures.append(f'{t}: had {pv} rows in {prev_dirs[-1]}, now 0')

    total = sum(v.get('bytes', 0) for v in manifest['tables'].values())
    summary = {'root': root, 'tables': len(manifest['tables']),
               'data_bytes': total, 'schema': manifest['schema'],
               'ok': not failures}
    if failures:
        summary['failures'] = failures
        manifest['failures'] = failures
        with open(f'{root}/manifest.json', 'w') as f:
            json.dump(manifest, f, ensure_ascii=False, indent=1)
        with open(f'{root}/FAILED.txt', 'w') as f:
            f.write('النسخة دي ناقصة أو مش متحققة — متعتمدهاش:\n' + '\n'.join(failures) + '\n')
        print(json.dumps(summary, ensure_ascii=False))
        sys.exit(1)
    print(json.dumps(summary, ensure_ascii=False))


if __name__ == '__main__':
    main()
