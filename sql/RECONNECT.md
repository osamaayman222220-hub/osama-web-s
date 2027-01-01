# Reconnecting after the sandbox is rebuilt

A rebuild wipes scratch space: `/tmp`, the home directory, and the repo clone.
It does **not** touch the database, GitHub, or `/workspace/reaya` (the working
directory with the SQL files and the backups). This file is the procedure that
survives the rebuild, which is why it lives in the repo and not in scratch.

## 1. Database access

Every SQL statement runs through `sq.sh`, which posts to the Supabase Management
API for project `tfolrgauojmbeofartaq`. It needs a personal access token, and the
token is never written into the repo or into any script. The vault copies it into
a private file in scratch space:

```
tools vault write-file --name "Supabase access token" --key password --return-channel app_chat
```

That returns a path such as `/home/sandbox/.vault/supabase-access-token-.../password`.
`sq.sh` reads it from there:

```
./sq.sh "select 1 as ok"
```

The token file does not survive a rebuild, and neither does the repo clone. Two
commands bring both back:

```
tools vault write-file --name "Supabase access token" --key password --return-channel app_chat
git clone --depth 1 https://github.com/osamaayman222220-hub/osama-web-s.git /workspace/repo
```

If the vault itself has no such entry, the token has to be made again in the
Supabase dashboard (Account, Access Tokens). The dashboard sign-in goes through
GitHub, and that GitHub account is Google-SSO only: it has no password, so the
sign-in is a Google sign-in. When Google answers "too many failed attempts", stop
and wait; do not keep trying.

## 2. What is authoritative

The database, always. A file in this repo records what was *intended*; the
database is what is *running*. When the two disagree, read the catalog
(`pg_get_functiondef`, `pg_get_triggerdef`, `pg_policies`) and fix the file.

## 3. Backups

See [`BACKUPS.md`](BACKUPS.md). The project is on Supabase Free, so there are no
automatic backups: the manual dump before each migration group is the only net.

## 4. Before you conclude something is missing

- **`PGRST202` means "not in PostgREST's catalogue yet", not "does not exist".**
  A function can be live, granted and correct, and still be invisible to
  `/rest/v1/rpc/...` until the schema cache reloads. Check the database first
  (`select ... from pg_proc where proname = '...'`), then reload with
  `notify pgrst, 'reload schema'` and retry. A probe that comes back
  `42501 permission denied for function` proves the function is there; only
  `PGRST202` after a reload means it is really missing.
- **The anon key in `docs/carak/js/config.js` belongs to the CRM project**
  (`zgadatffggaolxpezpme`), not to Reaya. Used against this project it answers
  `Invalid API key`, which has nothing to do with the problem you are chasing.
  Take the key from the Management API (`/v1/projects/<ref>/api-keys`) instead.
