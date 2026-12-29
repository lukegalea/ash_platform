defmodule AshPlatform.LibraryTest do
  @moduledoc """
  The Library on a host with real grants and a real database: who may nominate, review, offer
  and withdraw, what is refused, and what is left behind when an act fails.
  """

  # Serial: the races commit, so the host database (AshPlatform.Test.Repo) is shared.
  use AshPlatform.LibraryCase, async: false

  import Ash.Signals.Test

  alias AshPlatform.{Attribution, Test}
  alias AshPlatform.Library.{Ref, Signals}
  alias AshPlatform.Security.ActorContext
  alias AshPlatform.Test.Library.{Entry, Nomination, Offer, Rule}

  require Ash.Query

  @hash String.duplicate("a", 64)
  @other_hash String.duplicate("b", 64)

  setup do
    org = Ash.UUID.generate()
    unit = unit!(org)

    %{
      org: org,
      unit: unit,
      nominator: person!(org, unit, [{Nomination, :create}, {Nomination, :read}, {Rule, :read}]),
      reviewer: person!(org, unit, [{Nomination, :write}, {Nomination, :read}, {Rule, :read}]),
      publisher:
        person!(org, unit, [
          {Nomination, :read},
          {Offer, :create},
          {Offer, :write},
          {Offer, :read},
          {Rule, :read}
        ])
    }
  end

  defp unit!(org) do
    unit = Ash.UUID.generate()

    Ash.create!(Test.BusinessUnit, %{id: unit, path: "a.", organization_id: org},
      authorize?: false
    )

    unit
  end

  defp person!(org, unit, grants) do
    user = %Test.Person{
      id: Ash.UUID.generate(),
      owning_business_unit_id: unit,
      lifecycle_status: :active
    }

    role = Ash.UUID.generate()

    for {resource, verb} <- grants do
      privilege =
        Ash.create!(
          Test.Privilege,
          %{resource_name: inspect(resource), access_right: verb, name: "prv#{verb}"},
          authorize?: false
        )

      Ash.create!(
        Test.RolePrivilege,
        %{role_id: role, depth: :global, privilege_id: privilege.id},
        tenant: org,
        authorize?: false
      )
    end

    Ash.create!(Test.UserRole, %{user_id: user.id, role_id: role}, tenant: org, authorize?: false)
    ActorContext.attach(user, Test.ActorContext.build(user))
  end

  defp rule!(org, attrs \\ %{}) do
    key = "rule-#{System.unique_integer([:positive])}"

    Ash.create!(Rule, Map.merge(%{key: key, number: 1, sha256: @hash, uses: []}, attrs),
      tenant: org,
      authorize?: false
    )
  end

  defp ref(rule),
    do: %{type: "rule", key: rule.key, version: "#{rule.number}", content_hash: rule.sha256}

  defp nominate(rule, actor, org, attrs \\ %{}) do
    input =
      rule
      |> ref()
      |> Map.merge(%{
        purpose: "Orders over the limit",
        positive_case: "test/order_limit_test.exs",
        negative_case: "Not for refunds"
      })
      |> Map.merge(attrs)

    Nomination
    |> Ash.Changeset.for_create(:nominate, input, actor: actor, tenant: org)
    |> Ash.create()
  end

  defp nominate!(rule, actor, org) do
    {:ok, nomination} = nominate(rule, actor, org)
    nomination
  end

  defp review(nomination, actor, org, outcome \\ :accepted, note \\ "Ran the test.") do
    nomination
    |> Ash.Changeset.for_update(:review, %{outcome: outcome, review_note: note},
      actor: actor,
      tenant: org
    )
    |> Ash.update()
  end

  defp accepted!(rule, %{nominator: nominator, reviewer: reviewer, org: org}) do
    {:ok, nomination} = rule |> nominate!(nominator, org) |> review(reviewer, org)
    nomination
  end

  defp offer(nomination, actor, org) do
    Offer
    |> Ash.Changeset.for_create(:offer, %{nomination_id: nomination.id},
      actor: actor,
      tenant: org
    )
    |> Ash.create()
  end

  defp offered!(rule, context) do
    {:ok, offer} = rule |> accepted!(context) |> offer(context.publisher, context.org)
    offer
  end

  defp withdraw(offer, actor, org, reason \\ "Superseded") do
    offer
    |> Ash.Changeset.for_update(:withdraw, %{withdrawal_reason: reason},
      actor: actor,
      tenant: org
    )
    |> Ash.update()
  end

  defp stored(resource, record), do: Ash.get!(resource, record.id, authorize?: false)
  defp entries(key), do: Entry |> Ash.Query.filter(key == ^key) |> Ash.read!(authorize?: false)
  defp says({:error, error}), do: Exception.message(error)
  defp forbidden?(result), do: match?({:error, %Ash.Error.Forbidden{}}, result)

  test "nominate, review, offer and withdraw, each telling its listener", context do
    %{org: org, nominator: nominator, reviewer: reviewer, publisher: publisher} = context
    part = rule!(org)
    rule = rule!(org, %{uses: [ref(part)]})
    reference = ref(rule)
    hash = @hash

    nomination =
      assert_emits_signal(Signals, :nominated, %{version: "1", content_hash: ^hash}, fn ->
        nominate!(rule, nominator, org)
      end)

    assert nomination.state == :nominated
    assert nomination.nominated_by_id == nominator.id
    assert Map.take(nomination, [:type, :key, :version, :content_hash]) == reference

    assert nomination.dependencies == [
             %{"type" => "rule", "key" => part.key, "version" => "1", "content_hash" => @hash}
           ]

    {:ok, nomination} =
      assert_emits_signal(Signals, :reviewed, %{outcome: :accepted}, fn ->
        review(nomination, reviewer, org)
      end)

    assert nomination.reviewed_by_id == reviewer.id
    assert nomination.reviewed_at

    {:ok, offer} =
      assert_emits_signal(Signals, :offered, %{offer_id: _}, fn ->
        offer(nomination, publisher, org)
      end)

    assert Map.take(offer, [:type, :key, :version, :content_hash]) == reference
    assert offer.dependencies == nomination.dependencies

    {:ok, offer} =
      assert_emits_signal(Signals, :withdrawn, %{offer_id: _}, fn ->
        withdraw(offer, publisher, org)
      end)

    assert offer.state == :withdrawn
    assert offer.withdrawn_by_id == publisher.id
    assert length(entries(rule.key)) == 4
  end

  describe "who may act" do
    test "each act needs its own grant", context do
      %{org: org, nominator: nominator, reviewer: reviewer, publisher: publisher} = context
      rule = rule!(org)

      assert forbidden?(nominate(rule, reviewer, org))
      nomination = nominate!(rule, nominator, org)
      assert forbidden?(review(nomination, publisher, org))
      {:ok, nomination} = review(nomination, reviewer, org)
      assert forbidden?(offer(nomination, reviewer, org))
      {:ok, offer} = offer(nomination, publisher, org)
      assert forbidden?(withdraw(offer, nominator, org))
    end

    test "nobody reviews their own nomination, whatever they were granted", context do
      %{org: org, unit: unit} = context

      person =
        person!(org, unit, [
          {Nomination, :create},
          {Nomination, :write},
          {Nomination, :read},
          {Rule, :read}
        ])

      nomination = org |> rule!() |> nominate!(person, org)

      assert says(review(nomination, person, org)) =~ "someone who did not make it"
      assert says(review(nomination, person, org, :declined)) =~ "someone who did not make it"
      assert stored(Nomination, nomination).state == :nominated
    end

    test "acting for someone else does not make a second person", context do
      %{org: org, nominator: nominator, reviewer: reviewer} = context

      # The nominator at the keyboard, as the reviewer.
      nomination = org |> rule!() |> nominate!(nominator, org)
      disguised = Attribution.acting_as(reviewer, nominator)
      assert says(review(nomination, disguised, org)) =~ "someone who did not make it"

      # The reviewer at the keyboard, as the nominator.
      nomination = org |> rule!() |> nominate!(Attribution.acting_as(nominator, reviewer), org)
      assert nomination.nominated_on_behalf_by_id == reviewer.id
      assert says(review(nomination, reviewer, org)) =~ "someone who did not make it"
    end

    test "a copy of the row that leaves out the nominator hides nothing", context do
      %{org: org, unit: unit} = context
      grants = [{Nomination, :create}, {Nomination, :write}, {Nomination, :read}, {Rule, :read}]
      person = person!(org, unit, grants)
      nomination = org |> rule!() |> nominate!(person, org)

      partial =
        Nomination
        |> Ash.Query.select([:id, :state])
        |> Ash.Query.filter(id == ^nomination.id)
        |> Ash.read_one!(actor: person, tenant: org)

      assert says(review(partial, person, org)) =~ "someone who did not make it"
    end

    test "an agent nominates for a person, who cannot then review it, and never reviews",
         context do
      %{org: org, nominator: nominator, reviewer: reviewer} = context

      agent = fn person ->
        %Test.AutomationPrincipal{
          name: :helper,
          id: person.id,
          __ash_platform_context__: ActorContext.attached(person)
        }
      end

      nomination = org |> rule!() |> nominate!(agent.(nominator), org)
      assert nomination.nominated_by_id == nominator.id

      # Without policies, the package still refuses.
      result =
        nomination
        |> Ash.Changeset.for_update(:review, %{outcome: :accepted, review_note: "ok"},
          actor: agent.(reviewer),
          tenant: org,
          authorize?: false
        )
        |> Ash.update()

      assert says(result) =~ "only a person"
    end

    test "an act with no actor, or a system actor, is refused even without policies", %{org: org} do
      for actor <- [nil, Test.SystemActor.system()] do
        result =
          Nomination
          |> Ash.Changeset.for_create(
            :nominate,
            org
            |> rule!()
            |> ref()
            |> Map.merge(%{purpose: "p", positive_case: "t", negative_case: "n"}),
            actor: actor,
            tenant: org,
            authorize?: false
          )
          |> Ash.create()

        assert says(result) =~ "only a person"
      end
    end
  end

  describe "what may be nominated" do
    test "a reference is stored as the four strings, and nothing less is one" do
      full = %{type: :rule, key: "k", version: 3, content_hash: @hash}
      {:ok, ref} = Ref.new(full)
      stored = %{"type" => "rule", "key" => "k", "version" => "3", "content_hash" => @hash}

      assert Ref.to_map(ref) == stored
      assert Ref.new(stored) == {:ok, ref}
      assert Ref.new(%{full | version: nil}) == {:error, [:version]}
      assert Ref.new(Map.delete(full, :content_hash)) == {:error, [:content_hash]}
      assert {:error, _} = Ref.new(%{reference: stored, status: :unpinned})
      assert {:error, _} = Ref.new(nil)
    end

    test "every part of the reference and the evidence is required", context do
      %{org: org, nominator: nominator} = context
      rule = rule!(org)

      for field <- [
            :type,
            :key,
            :version,
            :content_hash,
            :purpose,
            :positive_case,
            :negative_case
          ],
          value <- [nil, "", "  "] do
        assert says(nominate(rule, nominator, org, %{field => value})) =~ "#{field}"
      end
    end

    test "a version that is unknown, unreadable, of no offered type or not that content",
         context do
      %{org: org, unit: unit, nominator: nominator} = context
      rule = rule!(org)
      blind = person!(org, unit, [{Nomination, :create}, {Nomination, :read}])

      assert says(nominate(rule, nominator, org, %{version: "2"})) =~ "was not found"
      assert says(nominate(rule, nominator, org, %{type: "poem"})) =~ "was not found"
      assert says(nominate(rule, blind, org)) =~ "was not found"

      assert says(nominate(rule, nominator, org, %{content_hash: @other_hash})) =~
               "not the content"

      assert entries(rule.key) == []
    end

    test "an unpinned dependency is refused, at any depth", context do
      %{org: org, nominator: nominator} = context
      part = rule!(org)

      for field <- [:version, :content_hash], value <- [:absent, nil, ""] do
        loose =
          if value == :absent,
            do: Map.delete(ref(part), field),
            else: Map.put(ref(part), field, value)

        direct = rule!(org, %{uses: [loose]})
        message = says(nominate(direct, nominator, org))
        assert message =~ "dependency with no #{String.replace("#{field}", "_", " ")}"

        indirect = rule!(org, %{uses: [ref(direct)]})
        assert says(nominate(indirect, nominator, org)) =~ "dependency with no"
      end
    end

    test "dependencies that are not known are not none", context do
      %{org: org, nominator: nominator} = context
      silent = rule!(org, %{uses: nil})

      assert says(nominate(silent, nominator, org)) =~ "does not say what it depends on"

      above = rule!(org, %{uses: [ref(silent)]})
      assert says(nominate(above, nominator, org)) =~ "does not say what it depends on"
    end

    test "a dependency pinned to content that is not there is refused", context do
      %{org: org, nominator: nominator} = context
      part = rule!(org)
      rule = rule!(org, %{uses: [%{ref(part) | content_hash: @other_hash}]})

      assert says(nominate(rule, nominator, org)) =~ "not the content"
    end

    test "versions that use each other are pinned once each", context do
      %{org: org, nominator: nominator} = context
      first = rule!(org)
      second = rule!(org, %{uses: [ref(first)]})
      Ash.update!(first, %{uses: [ref(second)]}, tenant: org, authorize?: false)

      assert [%{"key" => key}] = nominate!(first, nominator, org).dependencies
      assert key == second.key
    end
  end

  describe "a version that changed" do
    test "since it was nominated is not accepted", context do
      %{org: org, nominator: nominator, reviewer: reviewer} = context
      rule = rule!(org)
      nomination = nominate!(rule, nominator, org)
      Ash.update!(rule, %{sha256: @other_hash}, tenant: org, authorize?: false)

      assert says(review(nomination, reviewer, org)) =~ "not the content"
      assert stored(Nomination, nomination).state == :nominated
    end

    test "since it was reviewed is not offered", context do
      %{org: org, publisher: publisher} = context
      rule = rule!(org)
      nomination = accepted!(rule, context)
      Ash.update!(rule, %{sha256: @other_hash}, tenant: org, authorize?: false)

      assert says(offer(nomination, publisher, org)) =~ "not the content"
      assert Ash.read!(Offer, tenant: org, authorize?: false) == []
    end

    test "in what it uses is not offered, though its own hash is the same", context do
      %{org: org, publisher: publisher} = context
      rule = rule!(org)
      part = rule!(org)
      nomination = accepted!(rule, context)
      Ash.update!(rule, %{uses: [ref(part)]}, tenant: org, authorize?: false)

      assert says(offer(nomination, publisher, org)) =~ "has changed"
    end
  end

  describe "an offer" do
    test "needs an accepted nomination", context do
      %{org: org, nominator: nominator, reviewer: reviewer, publisher: publisher} = context
      waiting = org |> rule!() |> nominate!(nominator, org)
      assert says(offer(waiting, publisher, org)) =~ "has not been accepted"

      {:ok, declined} = review(waiting, reviewer, org, :declined)
      assert says(offer(declined, publisher, org)) =~ "has not been accepted"
      assert says(offer(%{id: Ash.UUID.generate()}, publisher, org)) =~ "was not found"
    end

    test "is made once, and not again after a withdrawal", context do
      %{org: org, publisher: publisher} = context
      nomination = org |> rule!() |> accepted!(context)
      {:ok, offer} = offer(nomination, publisher, org)

      assert says(offer(nomination, publisher, org)) =~ "nomination_id"
      {:ok, _offer} = withdraw(offer, publisher, org)
      assert says(offer(nomination, publisher, org)) =~ "nomination_id"
    end

    test "gives its reader no right to the version", context do
      %{org: org, unit: unit} = context
      offer = org |> rule!() |> offered!(context)
      consumer = person!(org, unit, [{Offer, :read}])

      assert [seen] = Ash.read!(Offer, action: :available, actor: consumer, tenant: org)
      assert seen.id == offer.id
      assert forbidden?(Ash.read(Rule, actor: consumer, tenant: org))
    end

    test "once withdrawn is not available, still opens, and stays withdrawn", context do
      %{org: org, publisher: publisher} = context
      offer = org |> rule!() |> offered!(context)

      assert {:error, _no_reason} = withdraw(offer, publisher, org, " ")
      assert stored(Offer, offer).state == :offered
      {:ok, withdrawn} = withdraw(offer, publisher, org, "Wrong rounding")

      assert Ash.read!(Offer, action: :available, actor: publisher, tenant: org) == []

      assert %{state: :withdrawn, withdrawal_reason: "Wrong rounding"} =
               Ash.get!(Offer, offer.id, actor: publisher, tenant: org)

      assert {:error, _} = withdraw(withdrawn, publisher, org, "Again")
      assert {:error, _} = withdraw(offer, publisher, org, "From an old copy")
      assert stored(Offer, offer).withdrawal_reason == "Wrong rounding"
    end
  end

  describe "tenants" do
    test "a person of another tenant reaches nothing here", context do
      %{org: org, publisher: publisher} = context
      other = Ash.UUID.generate()

      stranger =
        person!(
          other,
          unit!(other),
          for(r <- [Nomination, Offer], v <- [:create, :write, :read], do: {r, v}) ++
            [{Rule, :read}]
        )

      rule = rule!(org)
      nomination = accepted!(rule, context)

      assert forbidden?(nominate(rule, stranger, org))
      assert says(nominate(rule, stranger, other)) =~ "was not found"
      assert says(offer(nomination, stranger, other)) =~ "was not found"

      {:ok, offer} = offer(nomination, publisher, org)
      assert forbidden?(withdraw(offer, stranger, org))
      assert Ash.read!(Offer, action: :available, actor: stranger, tenant: other) == []
    end

    test "an act that names no tenant is refused", context do
      %{org: org, nominator: nominator} = context
      result = org |> rule!() |> nominate(nominator, nil)
      assert says(result) =~ "needs a tenant"
    end
  end

  describe "an act that does not commit" do
    test "leaves no row and nothing told, when a listener fails", context do
      %{org: org, nominator: nominator} = context
      rule = rule!(org, %{key: "refused-by-listener"})

      assert {:error, _} = nominate(rule, nominator, org)
      assert Ash.read!(Nomination, tenant: org, authorize?: false) == []
      assert entries(rule.key) == []
    end

    @tag :committed
    test "leaves nothing told when the transaction around it rolls back", context do
      %{org: org, publisher: publisher} = context
      rule = rule!(org)
      nomination = accepted!(rule, context)
      told = length(entries(rule.key))

      assert {:error, :changed_my_mind} =
               Test.Repo.transaction(fn ->
                 {:ok, _offer} = offer(nomination, publisher, org)
                 assert length(entries(rule.key)) == told + 1
                 Test.Repo.rollback(:changed_my_mind)
               end)

      assert length(entries(rule.key)) == told
      assert Ash.read!(Offer, tenant: org, authorize?: false) == []
    end
  end

  describe "two at once" do
    @describetag :committed

    test "of two reviewers, one answers", context do
      %{org: org, unit: unit, nominator: nominator, reviewer: first} = context
      second = person!(org, unit, [{Nomination, :write}, {Nomination, :read}, {Rule, :read}])
      rule = rule!(org)
      nomination = nominate!(rule, nominator, org)

      results =
        race([
          fn -> review(nomination, first, org, :accepted) end,
          fn -> review(nomination, second, org, :declined) end
        ])

      assert [{:ok, winner}] = Enum.filter(results, &match?({:ok, _}, &1))
      assert [{:error, error}] = Enum.filter(results, &match?({:error, _}, &1))
      # Ash hands back the changeset when the transaction is the caller's.
      assert inspect(error) =~ "StaleRecord"

      stored = stored(Nomination, nomination)
      assert {stored.state, stored.reviewed_by_id} == {winner.state, winner.reviewed_by_id}
      # The nomination, and the one review that counted.
      assert length(entries(rule.key)) == 2
    end

    test "of two offers from one nomination, one is made", context do
      %{org: org, publisher: publisher} = context
      rule = rule!(org)
      nomination = accepted!(rule, context)
      make = fn -> offer(nomination, publisher, org) end

      results = race([make, make])
      assert Enum.count(results, &match?({:ok, _}, &1)) == 1
      assert [_one] = Ash.read!(Offer, tenant: org, authorize?: false)
      assert length(entries(rule.key)) == 3
    end

    # Both transactions are open before either acts.
    defp race(acts) do
      test = self()

      tasks =
        for act <- acts do
          Task.async(fn ->
            Test.Repo.transaction(fn ->
              Test.Repo.query!("SELECT 1")
              send(test, {:ready, self()})
              receive do: (:go -> :ok)

              case act.() do
                {:ok, record} -> record
                {:error, error} -> Test.Repo.rollback(error)
              end
            end)
          end)
        end

      for task <- tasks, do: assert_receive({:ready, pid} when pid == task.pid, 5_000)
      for task <- tasks, do: send(task.pid, :go)
      Task.await_many(tasks, 15_000)
    end
  end
end
