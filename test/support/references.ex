defmodule AshPlatform.Test.TenantReferences do
  @moduledoc false
  # A host whose people belong to a tenant through their business unit.
  use AshPlatform.Security.TenantReferences,
    business_unit: AshPlatform.Test.BusinessUnit,
    team: AshPlatform.Test.Squad,
    user: AshPlatform.Test.Member,
    columns: [document_id: AshPlatform.Test.Squad]

  @impl true
  def tenant_filter(AshPlatform.Test.Member, tenant),
    do: expr(home == ^to_string(tenant))

  def tenant_filter(resource, tenant), do: super(resource, tenant)

  @impl true
  def shared_tenants(AshPlatform.Test.Squad),
    do: List.wrap(Process.get(:ash_platform_baseline))

  def shared_tenants(_resource), do: []

  @impl true
  def any_tenant?(_changeset, column, actor),
    do: column == :squad_id and Map.get(actor, :badge) == :operator
end

defmodule AshPlatform.Test.ReferencingResource do
  @moduledoc false
  use AshPlatform.Resource,
    engines: [],
    tenant_references: AshPlatform.Test.TenantReferences
end

defmodule AshPlatform.Test.Member do
  @moduledoc false
  use AshPlatform.Test.ReferencingResource,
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
    attribute :home, :string, public?: true
  end

  actions do
    defaults [:read, create: [:home]]
  end

  policies do
    policy always() do
      authorize_if always()
    end
  end
end

defmodule AshPlatform.Test.Squad do
  @moduledoc false
  use AshPlatform.Test.ReferencingResource,
    domain: AshPlatform.Test.Domain,
    data_layer: Ash.DataLayer.Ets,
    ownership: :none,
    lifecycle?: false,
    audit?: false,
    archival?: false,
    policies?: false

  attributes do
    uuid_primary_key :id
  end

  actions do
    defaults [:read, create: []]
  end

  policies do
    policy always() do
      authorize_if always()
    end
  end
end

defmodule AshPlatform.Test.Referrer do
  @moduledoc false
  # Every kind of reference the package knows.
  use AshPlatform.Test.ReferencingResource,
    domain: AshPlatform.Test.Domain,
    data_layer: Ash.DataLayer.Ets,
    ownership: :user_owned,
    lifecycle?: false,
    audit?: false,
    archival?: false,
    policies?: false

  attributes do
    uuid_primary_key :id
    attribute :document_id, :uuid, public?: true
    attribute :resource_name, :string, public?: true
    attribute :record_id, :uuid, public?: true
  end

  relationships do
    belongs_to :squad, AshPlatform.Test.Squad, public?: true, attribute_public?: true
    belongs_to :privilege, AshPlatform.Test.Privilege, public?: true, attribute_public?: true
  end

  actions do
    defaults [
      :read,
      create: [
        :document_id,
        :resource_name,
        :record_id,
        :squad_id,
        :privilege_id,
        :owner_id,
        :owner_type,
        :owning_business_unit_id,
        :owning_user_id,
        :owning_team_id
      ],
      update: [:squad_id, :document_id]
    ]
  end

  policies do
    policy always() do
      authorize_if always()
    end
  end
end

defmodule AshPlatform.Test.Pointer do
  @moduledoc false
  # Not tenant-scoped: its organization is itself a reference.
  use AshPlatform.Test.ReferencingResource,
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
    attribute :organization_id, :uuid, public?: true
  end

  actions do
    defaults [:read, create: [:organization_id]]
  end

  policies do
    policy always() do
      authorize_if always()
    end
  end
end
