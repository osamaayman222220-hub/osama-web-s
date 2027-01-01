-- Account deletion, ops half.
-- Supabase forbids deleting storage rows directly, so the files have to go through
-- the Storage API. Two things were missing for that to be possible:
--   a) no DELETE policy existed on private-docs for anyone, so a signed-in user
--      could not remove even his own files;
--   b) nothing showed ops what was left over.
-- This adds the narrow delete policies (own files only), a queue view and a
-- clear-marker callable only by the service role.

-- a) a patient may delete the receipt files of his own bookings
drop policy if exists receipts_delete_own on storage.objects;
create policy receipts_delete_own on storage.objects for delete to authenticated using (
  bucket_id = 'private-docs'
  and (storage.foldername(name))[1] = 'receipts'
  and exists (select 1 from public.bookings b
               where b.id::text = (storage.foldername(objects.name))[2]
                 and b.patient_id = auth.uid())
);

-- b) a provider may delete his own uploaded documents (folder named after his uid)
drop policy if exists provider_docs_delete_own on storage.objects;
create policy provider_docs_delete_own on storage.objects for delete to authenticated using (
  bucket_id = 'private-docs'
  and (storage.foldername(name))[1] = auth.uid()::text
);

-- c) the patient or physio of a case may delete its case files
drop policy if exists case_files_delete_own on storage.objects;
create policy case_files_delete_own on storage.objects for delete to authenticated using (
  bucket_id = 'private-docs'
  and (storage.foldername(name))[1] = 'case-files'
  and exists (select 1 from public.physio_cases c
               where c.id::text = (storage.foldername(objects.name))[2]
                 and (c.patient_id = auth.uid() or c.physio_id = auth.uid()))
);

-- queue for ops: every file a deletion left behind
create or replace view public.deletion_files_queue as
select d.user_id,
       d.requested_at,
       p.full_name,
       f.path
  from public.deletion_requests d
  cross join lateral unnest(coalesce(d.files_pending, '{}'::text[])) as f(path)
  left join public.profiles p on p.id = d.user_id
 where d.status = 'pending'
 order by d.requested_at;

revoke all on public.deletion_files_queue from anon, authenticated;
grant select on public.deletion_files_queue to service_role;

-- ops marks files cleared once the Storage API has removed them
create or replace function public.mark_deletion_files_cleared(p_user_id uuid, p_paths text[] default null)
returns integer
language plpgsql
security definer
set search_path = public
as $$
declare
  v_remaining text[];
  v_cleared   integer;
begin
  select coalesce(files_pending, '{}'::text[]) into v_remaining
    from public.deletion_requests where user_id = p_user_id;

  if v_remaining is null then
    return 0;
  end if;

  if p_paths is null then
    v_cleared := coalesce(array_length(v_remaining, 1), 0);
    v_remaining := '{}'::text[];
  else
    v_cleared := (select count(*) from unnest(v_remaining) x where x = any(p_paths));
    v_remaining := (select coalesce(array_agg(x), '{}'::text[]) from unnest(v_remaining) x where not (x = any(p_paths)));
  end if;

  update public.deletion_requests
     set files_pending = nullif(v_remaining, '{}'::text[]),
         files_deleted = files_deleted + v_cleared,
         processed_at  = case when v_remaining = '{}'::text[] then now() else processed_at end
   where user_id = p_user_id;

  return v_cleared;
end;
$$;

revoke all on function public.mark_deletion_files_cleared(uuid, text[]) from public, anon, authenticated;
grant execute on function public.mark_deletion_files_cleared(uuid, text[]) to service_role;
