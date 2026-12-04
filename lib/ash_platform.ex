defmodule AshPlatform do
  @moduledoc """
  A platform base for Ash applications.

  Every resource of a host inherits ownership, provenance, lifecycle, tenancy, audit, soft
  delete and authorization from one base, instead of each resource restating them. The
  authorization model is a pure union of grants: a role grants a verb on a resource at a
  depth, and a person reaches a row when any grant they hold reaches it. Every check reads
  an actor context computed once per request, so no policy check queries.

  The package ships the machinery. The host declares the concrete parts:

    * its base resource, `use AshPlatform.Resource` (`AshPlatform.Resource`);
    * its system actors, `use AshPlatform.SystemActor` (`AshPlatform.SystemActor`);
    * its actor context, `use AshPlatform.Security.ActorContext`, naming the host's own
      role, grant, team and business-unit resources
      (`AshPlatform.Security.ActorContext`), and
      `config :ash_platform, actor_context: MyApp.Security.ActorContext`;
    * its privileged-role reads, `use AshPlatform.Security.PrivilegedRoles`, over a
      privilege resource that implements `AshPlatform.Security.PrivilegeCatalogue`;
    * its boot-time privilege sync, `use AshPlatform.PrivilegeSync`.

  The host keeps its tables, its domains, its data layer and its policies.
  """
end
