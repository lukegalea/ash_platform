# AshPlatform

<!-- package-card:overview:start -->

Give every Ash resource in your app ownership, tenancy, audit, soft delete and authorization from one base. Access is the sum of role grants, and policy checks never query.

- **Status:** early. 0.1.0, git only, no release tag.
- **On the [spectrum](https://github.com/lukegalea/ash_enterprise/blob/main/docs/manifesto/08-models-observe-declarations-decide.md#the-spectrum):** a rule, a decision table or a constraint. Authorization is data: grants are rows, and fixed rules read them. It calls no model.
- **Where it fits:** [the domain map](https://github.com/lukegalea/ash_enterprise/blob/main/docs/DOMAIN-MAP.md).

<!-- package-card:overview:end -->

A platform base for [Ash](https://ash-hq.org) applications. You declare it once, every resource of your app uses it,
and an additive grant model decides who reaches which row. Policy checks never query.

## The idea in thirty seconds

The package ships the machinery. Your app keeps its tables, domains and data layer, and declares the concrete parts:

```elixir
defmodule MyApp.Resource do
  use AshPlatform.Resource,
    event_log: MyApp.Audit.EventLog,
    audit_changes: [MyApp.Changes.StampCorrelation]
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

## What a resource inherits

A resource that uses the host's base gets, without restating them:

- **ownership** (user, team or business-unit owned, or organization-owned) with the
  denormalised owning columns the grant filters read;
- **provenance**: who created and last changed the row, and on whose behalf;
- a **lifecycle** status with derived state and status codes, driven by a state machine;
- **optimistic locking** on every update;
- **tenancy** by `organization_id`;
- **audit** into your app's single event log;
- **soft delete**;
- **authorization**: a tenant boundary ahead of a union of grants.

Most of these can be turned off on one resource (`audit?: false`, `archival?: false`, `lifecycle?: false`,
`tenant?: false`), so an opt-out is visible in that file. Provenance and the tenant boundary stay. The `AshPlatform.Resource` moduledoc lists every option.

To keep `sensitive?` values out of that log, add the change
`AshPlatform.Audit.Changes.RedactSensitive` to your event log resource's create action.

## The grant model

A role grants a verb on a resource at a depth: `:basic` (what I or my teams own),
`:local` (my business unit), `:deep` (its subtree) or `:global` (the tenant). A person
reaches a row when any grant they hold reaches it, through a role they hold directly or
through a team, or a record shared with them. Grants only add: there is no `forbid_if` in
the row-access policies, so the order of grants never matters.

Every check reads an actor context computed once per request (`AshPlatform.Security.ActorContext`):
team ids, business-unit subtrees, the grant map, the shared-record sets. A check never
queries.

## The Library

`AshPlatform.Library` is a pair of resource fragments. A person nominates one exact version of something your app
already keeps, a second person reviews it, and it is offered to others until somebody withdraws it. An offer names the
version and pins everything it uses. It holds no copy, and it gives nobody the right to run anything. See the
[`AshPlatform.Library`](lib/ash_platform/library.ex) moduledoc.

## Installation

Use it from git. It has no release tag.

```elixir
def deps do
  [
    {:ash_platform, github: "lukegalea/ash_platform"},
    # the base turns these on by default
    {:ash_postgres, "~> 2.0"},
    {:ash_events, "~> 0.8"},
    {:ash_archival, "~> 2.0"},
    {:ash_state_machine, "~> 0.2"},
    # a SAT solver for Ash policies
    {:picosat_elixir, "~> 0.2"}
  ]
end
```

- **Elixir** 1.18 or later, and Ash 3.36.1 or later.
- The package depends only on `ash` and `spark`. `ash_state_machine` is optional, and the Library fragments need it.
  `ash_postgres` is the default data layer. You can pass another
  `data_layer:`.
- `ash_events` is needed while any resource is audited, and then the base must name an `:event_log`. ash_enterprise
  uses a [fork of ash_events](https://github.com/lukegalea/ash_events/tree/main-no-rollback), for audited temporal
  resources.
- A resource with an `api_type` also needs `ash_json_api` and `ash_graphql`.

## Works with

<!-- package-card:works-with:start -->

| With | You get | How it arrives | Where they join |
|---|---|---|---|
| `ash_postgres` | The default data layer of every resource on the base. | joined by the host, or by the other package | [code](lib/ash_platform/resource.ex) |
| `ash_events` | Every write of an audited resource recorded in one event log. | joined by the host, or by the other package | [code](lib/ash_platform/resource.ex) |
| `ash_archival` | Soft delete on every resource. | joined by the host, or by the other package | [code](lib/ash_platform/resource.ex) |
| `ash_state_machine` | The lifecycle status driven by transition actions. | optional dependency | [code](lib/ash_platform/resource.ex) |
| `ash_json_api` | A JSON:API type for a resource that declares `api_type`. | joined by the host, or by the other package | [code](lib/ash_platform/resource.ex) |
| `ash_graphql` | A GraphQL type for a resource that declares `api_type`. | joined by the host, or by the other package | [code](lib/ash_platform/resource.ex) |
| `ash_open_lineage` | An OpenLineage event for each successful write, when the base names a transport. | joined by the host, or by the other package | [code](lib/ash_platform/resource.ex) |
| `ash_strangler` | Facade resources that give a vocabulary to the rows of one source resource. | joined by the host, or by the other package | [code](lib/ash_platform/resource.ex) |
| `ash_authentication` | Sign-in works on resources that carry the extension, through a narrow bypass. | joined by the host, or by the other package | [code](lib/ash_platform/security/policies.ex) |
| `ash_bpmn` | The process engine may act as the person, except on `human_only` and `machinery_only` actions. | joined by the host, or by the other package | [code](lib/ash_platform/security/policies.ex) |
| `ash_decisions` | The decision engine may act as the person, within the same limits. | joined by the host, or by the other package | [code](lib/ash_platform/security/policies.ex) |
| `ash_cloak` | The redaction change keeps cloaked columns in the log as ciphertext, so erasing a key erases them too. | joined by the host, or by the other package | [code](lib/ash_platform/audit/changes/redact_sensitive.ex) |

<!-- package-card:works-with:end -->

## What it adds

<!-- package-card:surfaces:start -->

| Surface | Kind |
|---|---|
| [`use AshPlatform.Resource`](lib/ash_platform/resource.ex) | base resource, with the `platform` section |
| [`AshPlatform.Security.ActorContext`](lib/ash_platform/security/actor_context.ex) | everything a policy check reads, built once per request |
| [`AshPlatform.Security.Policies`](lib/ash_platform/security/policies.ex) | the grant union and its checks |
| [`AshPlatform.SystemActor`](lib/ash_platform/system_actor.ex) | catalogue of non-human actors |
| [`AshPlatform.Attribution`](lib/ash_platform/attribution.ex) | work done on someone's behalf |
| [`PrivilegeCatalogue`, `PrivilegedRoles`](lib/ash_platform/security/privilege_catalogue.ex) | derived privileges and privileged roles |
| [`AshPlatform.Library`](lib/ash_platform/library.ex) | fragments for nominating, reviewing and offering exact versions |
| [`AshPlatform.PrivilegeSync`](lib/ash_platform/privilege_sync.ex) | boot-time catalogue and grant sync |

<!-- package-card:surfaces:end -->

## See it working

<!-- package-card:journeys:start -->

- [Work with the old system's people](https://github.com/lukegalea/ash_enterprise/blob/main/docs/journeys/en/work_with_the_old_systems_people.md)

A worked example that CI runs: [`test/ash_platform/security/grants_test.exs`](test/ash_platform/security/grants_test.exs).

<!-- package-card:journeys:end -->

## What it does not do

<!-- package-card:limits:start -->

- Your app supplies the resources the grants are read from (business units, teams, roles, privileges, shares), and the event log.
- The Library recommends versions. It never grants the right to use one, and it works within one tenant.
- Grants only add. There is no deny rule for a row.
- `secured_fields` guards reads only. A write to the column follows the row grant.
- The package's own tests run with audit and soft delete off, on ETS except for the Library. ash_enterprise is where those paths run on Postgres.
- No installer, no migrations and no admin screens.

<!-- package-card:limits:end -->

## Guides

- [Privileges and privileged roles](documentation/privileges.md): the derived catalogue, operator-only grants and the
  boot-time sync.
- [Usage rules](usage-rules.md): the rules a host follows, and the proofs under `laws/`.
- [Changelog](CHANGELOG.md): includes changes of contract.

## Contributing

Run `bin/install-hooks` once per clone and `mix test` before you push. See
[Working on ash_platform](documentation/development.md) for the environment and the hooks.

## Licence

MIT. See [LICENSE](LICENSE).
