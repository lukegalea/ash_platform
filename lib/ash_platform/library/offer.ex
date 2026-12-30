if Code.ensure_loaded?(AshStateMachine) do
  defmodule AshPlatform.Library.Offer do
    @moduledoc """
    A reviewed version, recommended for others to use until somebody withdraws it.

        defmodule MyApp.Library.Offer do
          use MyApp.Resource,
            domain: MyApp.Library,
            ownership: :organization_owned,
            lifecycle?: false,
            archival?: false,
            human_only: [:offer, :withdraw],
            fragments: [AshPlatform.Library.Offer]

          library_offer do
            nomination MyApp.Library.Nomination
          end
        end

    ## Actions

      * `offer` (create): offers the version of an accepted nomination, once. The version and
        everything it uses must still be what was reviewed.
      * `withdraw` (update): ends the offer, with a reason. An offer cannot be made again from
        the same nomination.
      * `available` (read): the offers that have not been withdrawn. `read` answers both.

    An offer is a recommendation. It gives nobody the right to read or run the version it names:
    the version's own policies decide that.
    """

    use Spark.Dsl.Fragment,
      of: Ash.Resource,
      extensions: [AshStateMachine, AshPlatform.Library.Offer.Dsl]

    alias AshPlatform.Library.Offer.Changes

    state_machine do
      state_attribute :state
      initial_states [:offered]
      default_initial_state :offered

      transitions do
        transition :withdraw, from: :offered, to: :withdrawn
      end
    end

    actions do
      defaults [:read]

      read :available do
        filter expr(state == :offered)
      end

      create :offer do
        accept [:nomination_id]
        change Changes.Offer
        emit AshPlatform.Library.Signals, :offered, fields: [offer_id: :id]
      end

      update :withdraw do
        accept [:withdrawal_reason]
        require_attributes [:withdrawal_reason]
        require_atomic? false
        change Changes.Withdraw
        emit AshPlatform.Library.Signals, :withdrawn, fields: [offer_id: :id]
      end
    end

    attributes do
      uuid_v7_primary_key :id

      attribute :nomination_id, :uuid, allow_nil?: false, public?: true

      attribute :type, :string, allow_nil?: false, public?: true
      attribute :key, :string, allow_nil?: false, public?: true
      attribute :version, :string, allow_nil?: false, public?: true
      attribute :content_hash, :string, allow_nil?: false, public?: true
      attribute :dependencies, {:array, :map}, allow_nil?: false, public?: true

      attribute :offered_by_id, :uuid, allow_nil?: false, public?: true
      attribute :offered_on_behalf_by_id, :uuid, public?: true
      attribute :offered_at, :utc_datetime_usec, allow_nil?: false, public?: true

      attribute :withdrawn_by_id, :uuid, public?: true
      attribute :withdrawn_on_behalf_by_id, :uuid, public?: true
      attribute :withdrawal_reason, :string, public?: true
      attribute :withdrawn_at, :utc_datetime_usec, public?: true
    end

    identities do
      identity :one_offer_per_nomination, [:nomination_id]
    end
  end
end
