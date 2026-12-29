defmodule AshPlatform.Test.Repo do
  @moduledoc false
  use AshPostgres.Repo, otp_app: :ash_platform, warn_on_missing_ash_functions?: false

  @impl true
  def min_pg_version, do: %Version{major: 16, minor: 0, patch: 0}

  @impl true
  def installed_extensions, do: ["ash-functions"]
end

defmodule AshPlatform.Test.Library do
  @moduledoc false
  # The Library's test host.
  use Ash.Domain, validate_config_inclusion?: false

  resources do
    resource AshPlatform.Test.Library.Nomination
    resource AshPlatform.Test.Library.Offer
    resource AshPlatform.Test.Library.Entry
    resource AshPlatform.Test.Library.Rule
  end
end

defmodule AshPlatform.Test.Library.Rule do
  @moduledoc false
  # The artifact: a versioned rule with policies of its own.
  use AshPlatform.Test.Resource,
    domain: AshPlatform.Test.Library,
    data_layer: Ash.DataLayer.Ets,
    ownership: :organization_owned,
    lifecycle?: false,
    audit?: false,
    archival?: false

  attributes do
    uuid_primary_key :id
    attribute :key, :string, public?: true
    attribute :number, :integer, public?: true
    attribute :sha256, :string, public?: true
    # nil: this rule cannot say what it uses.
    attribute :uses, {:array, :map}, public?: true
  end

  actions do
    defaults [:read, create: :*, update: :*]
  end
end

defmodule AshPlatform.Test.Library.Versions do
  @moduledoc false
  @behaviour AshPlatform.Library.Resolver

  require Ash.Query

  @impl true
  def resolve(%{type: "rule"} = ref, opts) do
    AshPlatform.Test.Library.Rule
    |> Ash.Query.for_read(:read, %{}, opts)
    |> Ash.Query.filter(key == ^ref.key and number == ^String.to_integer(ref.version))
    |> Ash.read_one()
    |> case do
      {:ok, %{} = rule} -> {:ok, %{content_hash: rule.sha256, dependencies: rule.uses}}
      {:ok, nil} -> {:error, :not_found}
      {:error, error} -> {:error, error}
    end
  end

  def resolve(_ref, _opts), do: {:error, :not_offered}
end

defmodule AshPlatform.Test.Library.Nomination do
  @moduledoc false
  # No optimistic lock, so the fragment's own fence is what a race meets.
  use AshPlatform.Test.Resource,
    domain: AshPlatform.Test.Library,
    ownership: :organization_owned,
    lifecycle?: false,
    audit?: false,
    archival?: false,
    optimistic_lock?: false,
    human_only: [:review],
    fragments: [AshPlatform.Library.Nomination]

  postgres do
    table "library_nominations"
    repo(AshPlatform.Test.Repo)
  end

  library_nomination do
    resolver(AshPlatform.Test.Library.Versions)
  end
end

defmodule AshPlatform.Test.Library.Offer do
  @moduledoc false
  use AshPlatform.Test.Resource,
    domain: AshPlatform.Test.Library,
    ownership: :organization_owned,
    lifecycle?: false,
    audit?: false,
    archival?: false,
    optimistic_lock?: false,
    human_only: [:offer, :withdraw],
    fragments: [AshPlatform.Library.Offer]

  postgres do
    table "library_offers"
    repo(AshPlatform.Test.Repo)
  end

  library_offer do
    nomination(AshPlatform.Test.Library.Nomination)
  end
end

defmodule AshPlatform.Test.Library.Entry do
  @moduledoc false
  # A listener: one row for each signal, written in the act's transaction.
  use Ash.Resource,
    domain: AshPlatform.Test.Library,
    data_layer: AshPostgres.DataLayer

  postgres do
    table "library_entries"
    repo(AshPlatform.Test.Repo)
  end

  signals_in do
    from AshPlatform.Library.Signals do
      on :nominated, :note_nominated,
        action: :note,
        inputs: [subject_id: :nomination_id, key: :key]

      on :reviewed, :note_reviewed, action: :note, inputs: [subject_id: :nomination_id, key: :key]
      on :offered, :note_offered, action: :note, inputs: [subject_id: :offer_id, key: :key]
      on :withdrawn, :note_withdrawn, action: :note, inputs: [subject_id: :offer_id, key: :key]
    end
  end

  attributes do
    uuid_primary_key :id
    attribute :subject_id, :uuid, allow_nil?: false, public?: true
    attribute :key, :string, allow_nil?: false, public?: true
  end

  actions do
    defaults [:read]

    create :note do
      accept [:subject_id, :key]

      # A listener that fails, for the rollback tests.
      validate attribute_does_not_equal(:key, "refused-by-listener")
    end
  end
end
