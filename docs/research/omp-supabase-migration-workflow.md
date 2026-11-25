# Using OMP and Supabase MCP without changing production out of band

**Use MCP for inspection, Git for migration history, and the release pipeline for production writes.**
Neither stateless MCP nor a confirmation prompt checks whether the currently deployed app is compatible with the proposed schema.
[Supabase recommends deploying production migrations from CI/CD](https://supabase.com/docs/guides/deployment/managing-environments#deploy-a-migration).

## Connect a preview database

In the application repository, merge this entry into `.omp/mcp.json`, substituting the Supabase preview branch's own project ref, not the production ref:

```json
{
  "mcpServers": {
    "supabase-preview": {
      "type": "http",
      "url": "https://mcp.supabase.com/mcp?project_ref=PREVIEW_BRANCH_REF&read_only=true&features=database"
    }
  }
}
```

Run `/mcp reload` in OMP if it is already open, then `/mcp list` and `/mcp test supabase-preview`.
Use `/mcp reauth supabase-preview` if OAuth authorization is needed.
Check `/mcp list` for other discovered write-capable Supabase servers and disable them for this workflow.
Do not give OMP a production deploy credential through its shell environment either.
Sources: [OMP configuration and commands](https://omp.sh/docs/mcp), [Supabase MCP scoping](https://supabase.com/docs/guides/ai-tools/mcp#configuration-options), and [Supabase preview branches](https://supabase.com/docs/guides/deployment/branching).

## Example: add a shipping note to orders

Give OMP this prompt:

> Use `supabase-preview` to inspect `public.orders` and migration history without querying customer rows.
> Add a versioned migration under `supabase/migrations/` that adds nullable `shipping_note text` without changing existing columns or access policies.
> Check whether current reads, inserts, or update paths assume an exact row shape.
> Update generated types and the new UI, treating a missing note as null.
> On a disposable local database, test existing app behavior against the expanded schema and new behavior with both null and non-null notes.
> Show me the migration and test results; do not apply migrations to any remote database or deploy anything.

The illustrative migration is `alter table public.orders add column shipping_note text;`.
The SQL does not remove an existing column, but compatibility still needs testing, especially if existing clients validate exact row shapes or use positional SQL.
According to the [Supabase migration guide](https://supabase.com/docs/guides/deployment/managing-environments#create-a-new-migration), migrations can be replayed locally; `supabase db reset --local` should only be used on a disposable local database because it recreates that database.

Have one protected release workflow apply the reviewed migration first, then deploy the new application only after the migration succeeds.
The old app and the rollback app must both work against the expanded schema, so an app deploy failure does not require reversing the database migration.
For a rename, keep the old column during the transition, ensure old and new writes stay consistent, backfill, and switch readers only after verifying the backfill.
Drop the old column in a later release after old clients and the rollback version no longer depend on it.

## Why not rely on an MCP approval?

[Supabase only elicits confirmation for SQL it classifies as destructive](https://supabase.com/docs/guides/ai-tools/mcp#destructive-sql-confirmations), and it documents that SQL follows the normal execution path without the additional MCP prompt if the client does not support the required elicitation mode.
[OMP 19.1.1's pinned transport documentation](https://raw.githubusercontent.com/can1357/oh-my-pi/31ffee5/docs/mcp-protocol-transports.md) supports the July revision but documents only `roots/list` for server input requests, not Supabase's confirmation forms.
OMP's own tool approvals are a separate mechanism; neither kind of approval orders an app deploy or tests compatibility.
