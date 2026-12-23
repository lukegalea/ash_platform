# Privileges and privileged roles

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
