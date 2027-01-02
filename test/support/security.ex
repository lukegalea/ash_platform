defmodule AshPlatform.Test.BusinessUnit do
  @moduledoc false
  use AshPlatform.Test.Resource,
    domain: AshPlatform.Test.Domain,
    data_layer: Ash.DataLayer.Ets,
    ownership: :none,
    tenant?: false,
    lifecycle?: false,
    audit?: false,
    archival?: false,
    policies?: false

  attributes do
    uuid_primary_key :id, writable?: true
    attribute :name, :string, public?: true
    attribute :path, :string, public?: true
    # Not tenant-scoped (`tenant?: false`): the context reads a unit to find its tenant.
    attribute :organization_id, :uuid, public?: true
  end

  actions do
    defaults [:read, create: [:id, :name, :path, :organization_id]]
  end

  policies do
    policy always() do
      authorize_if always()
    end
  end
end

defmodule AshPlatform.Test.Privilege do
  @moduledoc false
  use AshPlatform.Test.Resource,
    domain: AshPlatform.Test.Domain,
    data_layer: Ash.DataLayer.Ets,
    ownership: :none,
    tenant?: false,
    lifecycle?: false,
    audit?: false,
    archival?: false,
    policies?: false

  attributes do
    uuid_primary_key :id
    attribute :resource_name, :string, allow_nil?: false, public?: true
    attribute :access_right, AshPlatform.Security.Types.AccessRightType, public?: true
    attribute :name, :string, public?: true
    attribute :can_be_basic, :boolean, default: true, public?: true
    attribute :can_be_local, :boolean, default: true, public?: true
    attribute :can_be_deep, :boolean, default: true, public?: true
    attribute :can_be_global, :boolean, default: true, public?: true
  end

  # The test host's catalogue: Setting is the operator's, Thing's change-authority
  # action and every write on the test domain's Role are privileged.
  @behaviour AshPlatform.Security.PrivilegeCatalogue

  @impl true
  def operator_only?(resource_name), do: resource_name == inspect(AshPlatform.Test.Setting)

  @impl true
  def owner_only?(resource_name),
    do:
      AshPlatform.Security.PrivilegeCatalogue.base_resource_name(resource_name) ==
        inspect(AshPlatform.Test.Diary)

  @impl true
  def privileged_pairs,
    do:
      AshPlatform.Security.PrivilegeCatalogue.authority_pairs(
        [AshPlatform.Test.Thing, AshPlatform.Test.Role],
        [AshPlatform.Test.AuthorityDomain]
      )

  @impl true
  def privileged?(resource_name, verb, pairs \\ privileged_pairs()),
    do: operator_only?(resource_name) or MapSet.member?(pairs, {resource_name, verb})

  actions do
    defaults [
      :read,
      create: [
        :resource_name,
        :access_right,
        :name,
        :can_be_basic,
        :can_be_local,
        :can_be_deep,
        :can_be_global
      ]
    ]
  end

  policies do
    policy always() do
      authorize_if always()
    end
  end
end

defmodule AshPlatform.Test.RolePrivilege do
  @moduledoc false
  use AshPlatform.Test.Resource,
    domain: AshPlatform.Test.Domain,
    data_layer: Ash.DataLayer.Ets,
    ownership: :none,
    lifecycle?: false,
    audit?: false,
    archival?: false,
    policies?: false

  attributes do
    uuid_primary_key :id
    attribute :role_id, :uuid, allow_nil?: false, public?: true
    attribute :depth, AshPlatform.Security.Types.PrivilegeDepth, public?: true
  end

  relationships do
    belongs_to :privilege, AshPlatform.Test.Privilege, public?: true
    belongs_to :role, AshPlatform.Test.Role, define_attribute?: false
  end

  actions do
    defaults [:read, create: [:role_id, :depth, :privilege_id]]

    create :grant do
      accept [:role_id, :depth, :privilege_id]
      validate AshPlatform.Security.Validations.DepthLegalForPrivilege
    end

    # The audited grant: the operator-only refusal and the privileged stamp. The stamped
    # metadata comes back on the record so a test can read it.
    create :audited_grant do
      accept [:role_id, :depth, :privilege_id]

      validate {AshPlatform.Security.Validations.OperatorPrivilegeNeedsSystemActor,
                granted_by: "the operator task"}

      change {AshPlatform.Security.Changes.StampPrivilegeGrant,
              privileged_roles: AshPlatform.Test.PrivilegedRoles}

      change after_action(fn changeset, record, _context ->
               {:ok,
                Ash.Resource.put_metadata(
                  record,
                  :audit_metadata,
                  changeset.context[:ash_events_metadata]
                )}
             end)
    end
  end

  policies do
    policy always() do
      authorize_if always()
    end
  end
end

defmodule AshPlatform.Test.UserRole do
  @moduledoc false
  use AshPlatform.Test.Resource,
    domain: AshPlatform.Test.Domain,
    data_layer: Ash.DataLayer.Ets,
    ownership: :none,
    lifecycle?: false,
    audit?: false,
    archival?: false,
    policies?: false

  attributes do
    uuid_primary_key :id
    attribute :user_id, :uuid, allow_nil?: false, public?: true
    attribute :role_id, :uuid, allow_nil?: false, public?: true
    attribute :scoping_business_unit_id, :uuid, public?: true
    attribute :valid_until, :utc_datetime_usec, public?: true
  end

  actions do
    defaults [
      :read,
      create: [:user_id, :role_id, :scoping_business_unit_id, :valid_until]
    ]
  end

  policies do
    policy always() do
      authorize_if always()
    end
  end
end

defmodule AshPlatform.Test.TeamRole do
  @moduledoc false
  use AshPlatform.Test.Resource,
    domain: AshPlatform.Test.Domain,
    data_layer: Ash.DataLayer.Ets,
    ownership: :none,
    lifecycle?: false,
    audit?: false,
    archival?: false,
    policies?: false

  attributes do
    uuid_primary_key :id
    attribute :team_id, :uuid, allow_nil?: false, public?: true
    attribute :role_id, :uuid, allow_nil?: false, public?: true
    attribute :scoping_business_unit_id, :uuid, public?: true
    attribute :valid_until, :utc_datetime_usec, public?: true
  end

  actions do
    defaults [
      :read,
      create: [:team_id, :role_id, :scoping_business_unit_id, :valid_until]
    ]
  end

  policies do
    policy always() do
      authorize_if always()
    end
  end
end

defmodule AshPlatform.Test.TeamMembership do
  @moduledoc false
  use AshPlatform.Test.Resource,
    domain: AshPlatform.Test.Domain,
    data_layer: Ash.DataLayer.Ets,
    ownership: :none,
    lifecycle?: false,
    audit?: false,
    archival?: false,
    policies?: false

  attributes do
    uuid_primary_key :id
    attribute :user_id, :uuid, allow_nil?: false, public?: true
    attribute :team_id, :uuid, allow_nil?: false, public?: true
  end

  relationships do
    belongs_to :team, AshPlatform.Test.Squad, define_attribute?: false
  end

  actions do
    defaults [:read, create: [:user_id, :team_id]]
  end

  policies do
    policy always() do
      authorize_if always()
    end
  end
end

defmodule AshPlatform.Test.AccessGrant do
  @moduledoc false
  use AshPlatform.Test.Resource,
    domain: AshPlatform.Test.Domain,
    data_layer: Ash.DataLayer.Ets,
    ownership: :none,
    lifecycle?: false,
    audit?: false,
    archival?: false,
    policies?: false

  attributes do
    uuid_primary_key :id
    attribute :principal_id, :uuid, allow_nil?: false, public?: true
    attribute :resource_name, :string, allow_nil?: false, public?: true
    attribute :record_id, :uuid, allow_nil?: false, public?: true
    attribute :rights_mask, :integer, default: 0, public?: true
    attribute :inherited_rights_mask, :integer, default: 0, public?: true
  end

  actions do
    defaults [
      :read,
      create: [:principal_id, :resource_name, :record_id, :rights_mask]
    ]
  end

  policies do
    policy always() do
      authorize_if always()
    end
  end
end

defmodule AshPlatform.Test.AutomationRole do
  @moduledoc false
  use AshPlatform.Test.Resource,
    domain: AshPlatform.Test.Domain,
    data_layer: Ash.DataLayer.Ets,
    ownership: :none,
    lifecycle?: false,
    audit?: false,
    archival?: false,
    policies?: false

  attributes do
    uuid_primary_key :id
    attribute :principal, :atom, allow_nil?: false, public?: true
    attribute :role_id, :uuid, allow_nil?: false, public?: true
    attribute :scoping_business_unit_id, :uuid, public?: true
  end

  actions do
    defaults [:read, create: [:principal, :role_id, :scoping_business_unit_id]]
  end

  policies do
    policy always() do
      authorize_if always()
    end
  end
end

defmodule AshPlatform.Test.AutomationPrincipal do
  @moduledoc false
  defstruct [:name, :id, :__ash_platform_context__]
end

defmodule AshPlatform.Test.ActorContext do
  @moduledoc false
  use AshPlatform.Security.ActorContext,
    business_unit: AshPlatform.Test.BusinessUnit,
    team_membership: AshPlatform.Test.TeamMembership,
    user_role: AshPlatform.Test.UserRole,
    team_role: AshPlatform.Test.TeamRole,
    role_privilege: AshPlatform.Test.RolePrivilege,
    access_grant: AshPlatform.Test.AccessGrant,
    automation_role: AshPlatform.Test.AutomationRole,
    automation_principal: AshPlatform.Test.AutomationPrincipal,
    owner_only: {AshPlatform.Test.ActorContext, :owner_only?},
    fields: [notes: [], badge: nil],
    carried: [:badge]

  def owner_only?(resource_name), do: resource_name == inspect(AshPlatform.Test.Diary)

  # The host fills its own fields once a person's context is built.
  def extend(context, user, _opts),
    do: %{context | notes: [:extended], badge: Map.get(user, :badge)}
end

defmodule AshPlatform.Test.Role do
  @moduledoc false
  # In a domain of its own, which the test catalogue names as an authority domain.
  use AshPlatform.Test.Resource,
    domain: AshPlatform.Test.AuthorityDomain,
    data_layer: Ash.DataLayer.Ets,
    ownership: :none,
    lifecycle?: false,
    audit?: false,
    archival?: false,
    policies?: false

  attributes do
    uuid_primary_key :id
    attribute :name, :string, allow_nil?: false, public?: true
  end

  actions do
    defaults [:read, create: [:name]]
  end

  policies do
    policy always() do
      authorize_if always()
    end
  end
end

defmodule AshPlatform.Test.PrivilegedRoles do
  @moduledoc false
  use AshPlatform.Security.PrivilegedRoles,
    actor_context: AshPlatform.Test.ActorContext,
    privilege: AshPlatform.Test.Privilege,
    role: AshPlatform.Test.Role
end
