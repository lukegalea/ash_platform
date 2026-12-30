# Changelog

## Unreleased

- `AshPlatform.Library`: fragments for nominating one exact version, having a second person
  review it, offering it and withdrawing the offer, with the signals each act emits. The host
  supplies the resources, tenancy, grants and a `AshPlatform.Library.Resolver`. Needs
  `ash_state_machine`, now an optional dependency.
- Ash 3.36.1 or later is required, for signals.
- **Breaking, a change of contract:** an actor context that cannot be read is not built. A
  read that failed was logged and counted as no rows, so a person whose roles could not be
  read got the context of somebody with none. `AshPlatform.Security.ActorContext.build/3`,
  `build_automation/3`, `for_actor/3` and `read_all/2` (and the reads of hierarchy security)
  now raise `AshPlatform.Security.ActorContext.Unavailable`, which a Phoenix endpoint answers
  with 503. What a host does: give the 503 a page of its own, let a job that meets it be
  retried, and in `extend/3` rescue it for a field that decides no access (a feature flag)
  if the request should go on without that field.
- A base may name a `AshPlatform.Security.TenantReferences` module
  (`tenant_references:`): a person's create or update is then refused when it names
  another tenant's row, with the error an unknown id gets
  (`AshPlatform.Changes.OwnTenantReferences`). A base that names none is unchanged.
- A system actor has authority only when a host's catalogue declares its name and does not
  mark it unprivileged. A struct with no catalogue, or one the catalogue does not declare,
  takes no bypass and resolves to an empty context (`SystemActor.privileged?/1` fails
  closed; `declared?/1`).
- The platform base, extracted from a host application: the base resource builder
  (`AshPlatform.Resource`) and its `platform` section (`AshPlatform.SystemAttributes`),
  the transformers and verifiers it carries, the lifecycle, the system-actor catalogue
  (`AshPlatform.SystemActor`), attribution of work done on someone's behalf
  (`AshPlatform.Attribution`), the grant union's checks and policy set
  (`AshPlatform.Security.*`), the actor context machinery
  (`AshPlatform.Security.ActorContext`) and the audit redaction change.
- The privilege catalogue is derived in the package: `PrivilegeCatalogue.desired_privileges/2`
  over the resources the host names (`platform_resources/2`), with `legal_depths/1`,
  `legal_depths_for/3`, `widest_depth/1`, `privilege_name/2` and `base_resource_name/1`.
  The behaviour gains `owner_only?/1`.
- Privileged roles and operator-only privileges: the `AshPlatform.Security.PrivilegeCatalogue`
  behaviour a host's privilege resource implements, with the authority pairs derived from
  `changes_authority` and the host's authority domains; the host-declared
  `AshPlatform.Security.PrivilegedRoles` reads; the `StampPrivilegeGrant` change and the
  `OperatorPrivilegeNeedsSystemActor` validation; and `AshPlatform.PrivilegeSync`, the
  boot-time catalogue and grant sync.
- A `:global` grant on a tenant-scoped resource is bounded by the actor's tenant, so a
  call that names no tenant reads the actor's own tenant's rows rather than every
  tenant's.
- An automation principal is recognised by its struct before the context it carries, so
  one acting with a person's whole context attached is still refused a `human_only`
  action (`AshPlatform.Security.ActorContext.automation?/1`).
