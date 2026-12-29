if Code.ensure_loaded?(AshStateMachine) do
  defmodule AshPlatform.Library.Nomination do
    @moduledoc """
    One exact version put forward for others to use, and what a second person said about it.

        defmodule MyApp.Library.Nomination do
          use MyApp.Resource,
            domain: MyApp.Library,
            ownership: :organization_owned,
            lifecycle?: false,
            archival?: false,
            human_only: [:review],
            fragments: [AshPlatform.Library.Nomination]

          library_nomination do
            resolver MyApp.Library.Versions
          end
        end

    ## Actions

      * `nominate` (create): names a version by kind, key, version and content hash, with when to
        use it (`purpose`), the test that shows it working (`positive_case`) and a case where it
        must not be used (`negative_case`). Records everything the version uses.
      * `review` (update): `accepted` or `declined`, with a note. Only from `nominated`, and never
        by anyone who had a hand in the nomination.

    Both look the version up again as the person acting (`AshPlatform.Library.Resolver`). The row
    holds references and never the artifact.

    The fragment has no policies, tenancy or data layer: those are the host's.
    """

    use Spark.Dsl.Fragment,
      of: Ash.Resource,
      extensions: [AshStateMachine, AshPlatform.Library.Nomination.Dsl]

    alias AshPlatform.Library.Nomination.Changes

    state_machine do
      state_attribute :state
      initial_states [:nominated]
      default_initial_state :nominated

      transitions do
        transition :review, from: :nominated, to: [:accepted, :declined]
      end
    end

    actions do
      defaults [:read]

      create :nominate do
        accept [
          :kind,
          :key,
          :version,
          :content_hash,
          :purpose,
          :positive_case,
          :negative_case
        ]

        change Changes.Nominate

        emit AshPlatform.Library.Signals, :nominated, fields: [nomination_id: :id]
      end

      update :review do
        accept [:review_note]
        require_attributes [:review_note]
        require_atomic? false

        argument :outcome, :atom do
          allow_nil? false
          constraints one_of: [:accepted, :declined]
        end

        change Changes.Review

        emit AshPlatform.Library.Signals, :reviewed, fields: [nomination_id: :id, outcome: :state]
      end
    end

    attributes do
      uuid_v7_primary_key :id

      attribute :kind, :string, allow_nil?: false, public?: true
      attribute :key, :string, allow_nil?: false, public?: true
      attribute :version, :string, allow_nil?: false, public?: true
      attribute :content_hash, :string, allow_nil?: false, public?: true

      attribute :dependencies, {:array, :map} do
        allow_nil? false
        public? true
        description "Exact references to everything the version uses, directly or not."
      end

      attribute :purpose, :string, allow_nil?: false, public?: true
      attribute :positive_case, :string, allow_nil?: false, public?: true
      attribute :negative_case, :string, allow_nil?: false, public?: true

      attribute :nominated_by_id, :uuid, allow_nil?: false, public?: true
      attribute :nominated_on_behalf_by_id, :uuid, public?: true

      attribute :reviewed_by_id, :uuid, public?: true
      attribute :reviewed_on_behalf_by_id, :uuid, public?: true
      attribute :review_note, :string, public?: true
      attribute :reviewed_at, :utc_datetime_usec, public?: true
    end
  end
end
