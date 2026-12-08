defmodule AshPlatform.Security.Grants do
  @moduledoc """
  The grant algebra: the fold that builds a context's reach, and the intersection of two
  contexts' reach, as pure functions over values the caller has already loaded.

  ## Why this is public and separate

  `AshPlatform.Security.ActorContext` reads role rows, expands business-unit subtrees and
  resolves tenants. That queries, which is right for a context built once per request.
  Turning those rows into reach is a different job: a fold over `(resource, verb)` and one
  intersection, with no query, no logger and no configuration. Policy checks never query,
  so this is the part they read — and it is the part that can be stated as a law and
  checked by a proof rather than sampled by tests.

  ## The claim the fold makes

  Grants only add. Folding one more assignment into the map keeps every grant it already
  had, or widens it: `global?`, `basic?` and `business_unit_ids` each only grow, so an
  accumulator's reach is monotone in the assignments folded into it. An assignment that
  contributes nothing — `:local` with no scope unit, an unknown depth — leaves the map
  unchanged. Order is therefore irrelevant, and folding the same assignment twice equals
  folding it once.

  ## The claim the intersection makes

  The result may refuse something both sides allow, never the reverse: `both/2` is
  commutative and idempotent, a `:global` grant is its identity, and a grant that reaches
  nothing is dropped. `shared_under/2` keeps a shared record only where the principal's
  grant on it is `:global`.
  """

  alias AshPlatform.Security.ActorContext.Grant

  @typedoc "What a grant is filed under: the resource's name and the verb."
  @type key :: {String.t(), atom()}

  @typedoc "The precomputed reach of a context, per `(resource, verb)`."
  @type grants :: %{key() => Grant.t()}

  @typedoc """
  A role privilege: the resource it names, the verb, and the depth it is granted at.
  The host's own resource supplies these; only the two fields read here are named.
  """
  @type privilege :: %{required(:resource_name) => String.t(), required(:access_right) => atom()}

  @typedoc "Each `:deep` scope's expanded subtree, keyed by the business unit it starts at."
  @type subtrees :: %{Ash.UUID.t() => MapSet.t(Ash.UUID.t())}

  @doc """
  Folds one role privilege into `acc`: `privilege` granted at `depth`, scoped to
  `scope_bu`, with every `:deep` scope already expanded in `subtrees`.

      :global  reaches every record
      :deep    reaches the business units under `scope_bu`
      :local   reaches `scope_bu` itself
      :basic   reaches records the actor owns or their teams own
      other    contributes nothing

  A grant that was not there before starts empty, so the first assignment for a
  `(resource, verb)` creates it. Existing reach is never narrowed.
  """
  @spec apply(grants(), privilege(), atom(), Ash.UUID.t() | nil, subtrees()) :: grants()
  def apply(acc, privilege, depth, scope_bu, subtrees) do
    key = {privilege.resource_name, privilege.access_right}
    grant = Map.get(acc, key, %Grant{})

    grant =
      case depth do
        :global ->
          %{grant | global?: true}

        :deep ->
          ids = Map.get(subtrees, scope_bu, MapSet.new())
          %{grant | business_unit_ids: MapSet.union(grant.business_unit_ids, ids)}

        :local ->
          if scope_bu,
            do: %{grant | business_unit_ids: MapSet.put(grant.business_unit_ids, scope_bu)},
            else: grant

        :basic ->
          %{grant | basic?: true}

        _ ->
          grant
      end

    Map.put(acc, key, grant)
  end

  @doc """
  What both `a` and `b` allow, per `(resource, verb)` both of them hold.

  A key only one side holds is left out. A grant that would reach nothing after the
  intersection is left out too, so the result never carries an empty grant.
  """
  @spec intersect(grants(), grants()) :: grants()
  def intersect(a, b) do
    for {key, ga} <- a,
        gb = Map.get(b, key),
        gb != nil,
        grant = both(ga, gb),
        reach?(grant),
        into: %{},
        do: {key, grant}
  end

  @doc """
  The narrower of two grants: a `:global` side leaves the other side as the answer,
  otherwise a record is reached only where both sides reach it by the same route.
  """
  @spec both(Grant.t(), Grant.t()) :: Grant.t()
  def both(%Grant{global?: true}, other), do: other
  def both(other, %Grant{global?: true}), do: other

  def both(a, b) do
    %Grant{
      basic?: a.basic? and b.basic?,
      business_unit_ids: MapSet.intersection(a.business_unit_ids, b.business_unit_ids)
    }
  end

  @doc "Whether a grant reaches any record at all."
  @spec reach?(Grant.t()) :: boolean()
  def reach?(%Grant{global?: global, basic?: basic, business_unit_ids: ids}),
    do: global or basic or MapSet.size(ids) > 0

  @doc """
  The records shared with a person that an automation principal still allows: a shared
  record survives only where the principal's grant on it is `:global`.
  """
  @spec shared_under(%{key() => MapSet.t(Ash.UUID.t())}, grants()) ::
          %{key() => MapSet.t(Ash.UUID.t())}
  def shared_under(shared, grants) do
    for {key, ids} <- shared,
        match?(%Grant{global?: true}, Map.get(grants, key)),
        into: %{},
        do: {key, ids}
  end
end
