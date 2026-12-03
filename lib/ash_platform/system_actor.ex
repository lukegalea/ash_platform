defmodule AshPlatform.SystemActor do
  @moduledoc """
  A named non-human actor, for work with no user behind it.

  Every write on the platform base is attributed. When there is no human (an Oban
  trigger firing a scheduled action, an event replay, a data migration) the actor is one
  of these, and the audit log records *which* one in `system_actor` rather than leaving
  `user_id` null.

  That distinction matters to an auditor: "the nightly reconciliation did this" and "we
  did not record who did this" are very different findings, and a single nullable
  `user_id` cannot tell them apart.

  ## The host declares the list

      defmodule MyApp.SystemActor do
        use AshPlatform.SystemActor,
          actors: [
            oban: "Background job runner (AshOban triggers and scheduled actions).",
            seed: "Database seeding, including the initial tenant bootstrap.",
            ai: "An attribution label for model-driven work. No authority of its own.",
            system: "Generic fallback."
          ],
          machinery: :oban,
          unprivileged: [:ai]
      end

      Ash.create!(changeset, actor: MyApp.SystemActor.oban())

  Each name becomes a function returning `%AshPlatform.SystemActor{}`; `all/0` lists
  them. The struct is the package's, so every check here recognises a system actor
  without knowing the host.

    * `:actors` — `[name: description]`, required.
    * `:machinery` — the one actor a resource's `machinery_only:` actions admit
      (`AshPlatform.Security.ActionReach`). Default: none, so no system actor reaches a
      `machinery_only` action.
    * `:unprivileged` — names that are attribution labels only: they never take the
      system-actor bypass and resolve to an empty actor context, so every policy check
      fails closed for them. Default `[]`.

  ## Deliberately not a resource

  There is no table. A system actor is a compile-time constant, not data: it has no
  lifecycle, nothing references it, and making it a resource would invite someone to
  create new ones at runtime, which would defeat the point of the list being auditable
  and closed.
  """

  @type t :: %__MODULE__{name: atom(), description: String.t(), catalogue: module() | nil}

  defstruct [:name, :description, :catalogue]

  @doc """
  The value persisted into the audit log's `system_actor` column.

  Keep it stable: historical audit rows reference it.
  """
  @spec to_string(t()) :: String.t()
  def to_string(%__MODULE__{name: name}), do: Atom.to_string(name)

  @doc """
  Whether a system actor has authority: false for a name its catalogue declares
  `unprivileged`, true for every other one.
  """
  @spec privileged?(t()) :: boolean()
  def privileged?(%__MODULE__{catalogue: nil}), do: true

  def privileged?(%__MODULE__{name: name, catalogue: catalogue}),
    do: name not in catalogue.unprivileged()

  @doc "Whether `actor` is the system actor its catalogue names as `machinery`."
  @spec machinery?(term()) :: boolean()
  def machinery?(%__MODULE__{name: name, catalogue: catalogue}) when not is_nil(catalogue),
    do: name == catalogue.machinery()

  def machinery?(_actor), do: false

  @doc false
  defmacro __using__(opts) do
    quote bind_quoted: [opts: opts] do
      @ash_platform_actors Keyword.fetch!(opts, :actors)
      @ash_platform_machinery Keyword.get(opts, :machinery)
      @ash_platform_unprivileged Keyword.get(opts, :unprivileged, [])

      for {name, description} <- @ash_platform_actors do
        @doc "The `#{name}` system actor: #{description}"
        def unquote(name)() do
          %AshPlatform.SystemActor{
            name: unquote(name),
            description: unquote(description),
            catalogue: __MODULE__
          }
        end
      end

      @doc "Every declared system actor."
      def all, do: Enum.map(Keyword.keys(@ash_platform_actors), &apply(__MODULE__, &1, []))

      @doc "The system actor `machinery_only` actions admit, or nil."
      def machinery, do: @ash_platform_machinery

      @doc "The system actors that are attribution labels with no authority."
      def unprivileged, do: @ash_platform_unprivileged

      @doc "See `AshPlatform.SystemActor.to_string/1`."
      defdelegate to_string(actor), to: AshPlatform.SystemActor
    end
  end
end
