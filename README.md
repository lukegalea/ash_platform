# AshPlatform

A platform base for [Ash](https://ash-hq.org) applications: one base resource that every
resource of a host uses, and an additive grant model whose policy checks never query.

## What a resource inherits

A resource that uses the host's base gets, without restating them:

- **ownership** (user, team or business-unit owned, or organization-owned) with the
  denormalised owning columns the grant filters read;
- **provenance**: who created and last changed the row, and on whose behalf;
- a **lifecycle** status with derived state and status codes, driven by a state machine;
- **optimistic locking** on every update;
- **tenancy** by `organization_id`;
- **audit** into the host's single event log, with `sensitive?` values redacted;
- **soft delete**;
- **authorization**: a tenant boundary ahead of a union of grants.

## The grant model

A role grants a verb on a resource at a depth: `:basic` (what I or my teams own),
`:local` (my business unit), `:deep` (its subtree) or `:global` (the tenant). A person
reaches a row when any grant they hold reaches it, through a role they hold directly or
through a team, or a record shared with them. Grants only add: there is no `forbid_if` in
the row-access policies, so the order of grants never matters.

Every check reads an actor context computed once per request (`AshPlatform.Security.ActorContext`):
team ids, business-unit subtrees, the grant map, the shared-record sets. A check never
queries.

## The host declares the concrete parts

The package ships the machinery; the host keeps its tables, domains and data layer.

```elixir
defmodule MyApp.Resource do
  use AshPlatform.Resource,
    event_log: MyApp.Audit.EventLog,
    audit_changes: [MyApp.Changes.StampCorrelation],
    extensions: [AshAdmin.Resource]
end

defmodule MyApp.SystemActor do
  use AshPlatform.SystemActor,
    actors: [oban: "The job runner.", seed: "Seeding.", system: "Generic fallback."],
    machinery: :oban
end

defmodule MyApp.Security.ActorContext do
  use AshPlatform.Security.ActorContext,
    business_unit: MyApp.Accounts.BusinessUnit,
    team_membership: MyApp.Accounts.TeamMembership,
    user_role: MyApp.Security.UserRole,
    team_role: MyApp.Security.TeamRole,
    role_privilege: MyApp.Security.RolePrivilege,
    access_grant: MyApp.Security.AccessGrant
end

# config/config.exs
config :ash_platform, actor_context: MyApp.Security.ActorContext

defmodule MyApp.Sales.Opportunity do
  use MyApp.Resource,
    domain: MyApp.Sales,
    human_only: [:close]

  # attributes, actions ...
end
```

A request then attaches the context to its actor once
(`MyApp.Security.ActorContext.attach(user, MyApp.Security.ActorContext.build(user))`), and
every read and write after that is authorized from it.

## The privilege catalogue is derived

A role grants privileges, and privileges describe the software, so the catalogue is
derived rather than authored: `AshPlatform.Security.PrivilegeCatalogue.desired_privileges/2`
gives one row per verb per resource, and one per secured column, each with the depths its
ownership model can reach. The host names what it governs, and writes the rows:

```elixir
resources =
  AshPlatform.Security.PrivilegeCatalogue.platform_resources(
    Application.get_env(:my_app, :ash_domains, []),
    [MyApp.Audit.EventLog]
  )

AshPlatform.Security.PrivilegeCatalogue.desired_privileges(MyApp.Security.Privilege, resources)
```

## Privileged roles, operator-only privileges and the boot-time sync

A role is privileged by what it grants, never by its name. The host's privilege resource
implements `AshPlatform.Security.PrivilegeCatalogue` (which resources are reserved for the
platform operator, and which grants change who may do what), and the host declares the
reads over its own resources:

```elixir
defmodule MyApp.Security.PrivilegedRoles do
  use AshPlatform.Security.PrivilegedRoles,
    actor_context: MyApp.Security.ActorContext,
    privilege: MyApp.Security.Privilege,
    role: MyApp.Security.Role
end
```

Its role privilege resource then stamps a grant that makes a held role privileged, and
refuses an operator-only grant unless a system actor makes it:

```elixir
create :grant do
  validate {AshPlatform.Security.Validations.OperatorPrivilegeNeedsSystemActor,
            granted_by: "`mix my_app.grant_operator`"}

  change {AshPlatform.Security.Changes.StampPrivilegeGrant,
          privileged_roles: MyApp.Security.PrivilegedRoles}
end
```

`use AshPlatform.PrivilegeSync` gives the host a supervised task that, at every boot,
syncs the privilege catalogue and brings each tenant's standing grants up to date, through
three callbacks the host writes.

## Developing

`devenv.nix` gives the BEAM CI tests on (OTP 27, Elixir 1.18) with mix and hex state kept
inside the project: `devenv shell -- mix test`, or `direnv allow` once to load it in every
terminal. `.tool-versions` names the same versions for mise or asdf.

Agent tooling comes from the [elixir-workbench](https://github.com/lukegalea/omp-elixir-workbench)
plugin, which runs the Expert language server and serena inside that environment.
Claude Code offers to install it when you trust the folder (`.claude/settings.json`). omp
loads it from `~/omp-elixir-workbench` (`.omp/config.yml`, `.omp/lsp.json`).
`~/omp-elixir-workbench/plugins/elixir-workbench/bin/ex-doctor` says which tools are up.

Run `bin/install-hooks` once per clone. Git then runs `.githooks/pre-push` before every push: it
runs `scripts/pre-ci --only push`, the static checks CI runs (format, compile with warnings as
errors and the licence check on `mix.lock`), inside the project's devenv shell when devenv is
installed. CI runs the same script before `mix test`, so the hook and CI check the same list.

## Dependencies

The package depends on `ash` and `spark`. The base names extensions from other packages
when a resource turns them on, so a host that uses them brings them itself:
`ash_postgres` (the default data layer), `ash_events` (audit), `ash_archival` (soft
delete), `ash_state_machine` (the lifecycle), and `ash_json_api` and `ash_graphql` (a
resource with an `api_type`).

## Licence

MIT. See [LICENSE](LICENSE).
