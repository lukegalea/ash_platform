defmodule AshPlatform.Test.Thing do
  @moduledoc false
  # A user-owned, tenant-scoped record carrying the full platform: lifecycle, state
  # machine, optimistic lock, narrowed actions and the grant union.
  use AshPlatform.Test.Resource,
    domain: AshPlatform.Test.Domain,
    data_layer: Ash.DataLayer.Ets,
    audit?: false,
    archival?: false,
    cdm_entity: "Thing",
    human_only: [:approve],
    machinery_only: [:claim],
    engine_only: [:stamp],
    self_service: [:mine],
    changes_authority: [:hand_over],
    secured_fields: [:secret]

  attributes do
    uuid_primary_key :id
    attribute :name, :string, public?: true
    attribute :secret, :string, public?: true, sensitive?: true
  end

  actions do
    defaults [:read, :destroy, create: :*, update: :*]

    update :approve, accept: []
    update :claim, accept: []
    update :stamp, accept: []
    update :hand_over, accept: [:owner_id]

    create :mine do
      accept [:name]
    end
  end
end

defmodule AshPlatform.Test.Diary do
  @moduledoc false
  # Owner-only in the test host's registry: hierarchy security never reaches it.
  use AshPlatform.Test.Resource,
    domain: AshPlatform.Test.Domain,
    data_layer: Ash.DataLayer.Ets,
    audit?: false,
    archival?: false

  attributes do
    uuid_primary_key :id
    attribute :entry, :string, public?: true
  end

  actions do
    defaults [:read, create: :*]
  end
end

defmodule AshPlatform.Test.Unit do
  @moduledoc false
  # Business-owned: no owner columns, only the owning business unit.
  use AshPlatform.Test.Resource,
    domain: AshPlatform.Test.Domain,
    data_layer: Ash.DataLayer.Ets,
    ownership: :business_owned,
    lifecycle?: false,
    audit?: false,
    archival?: false

  attributes do
    uuid_primary_key :id
  end

  actions do
    defaults [:read, create: :*]
  end
end

defmodule AshPlatform.Test.Setting do
  @moduledoc false
  # Organization-owned reference data with no tenant: no owner columns, no tenancy.
  use AshPlatform.Test.Resource,
    domain: AshPlatform.Test.Domain,
    data_layer: Ash.DataLayer.Ets,
    ownership: :organization_owned,
    tenant?: false,
    lifecycle?: false,
    audit?: false,
    archival?: false

  attributes do
    uuid_primary_key :id
  end

  actions do
    defaults [:read]
  end
end
