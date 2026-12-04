# Changelog

## Unreleased

- The platform base, extracted from a host application: the base resource builder
  (`AshPlatform.Resource`) and its `platform` section (`AshPlatform.SystemAttributes`),
  the transformers and verifiers it carries, the lifecycle, the system-actor catalogue
  (`AshPlatform.SystemActor`), attribution of work done on someone's behalf
  (`AshPlatform.Attribution`), the grant union's checks and policy set
  (`AshPlatform.Security.*`), the actor context machinery
  (`AshPlatform.Security.ActorContext`) and the audit redaction change.
- A `:global` grant on a tenant-scoped resource is bounded by the actor's tenant, so a
  call that names no tenant reads the actor's own tenant's rows rather than every
  tenant's.
