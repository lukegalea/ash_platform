defmodule AshPlatform.Security.ActionReach do
  @moduledoc """
  Which of the policy set's paths reach an action, from the resource's
  `human_only:`, `machinery_only:`, `engine_only:` and `changes_authority:`
  declarations.

  Three bypasses precede the grant union on every platform resource
  (`AshPlatform.Security.Policies`): the engine bypasses the host lists (`engines:` on its base) and the system
  actor's. A bypass covers every policy after it, so
  without these declarations an action meant for a person alone can still be
  run by a background job or by any call the engines mark as their own.

  | Declared | Engine bypasses | System-actor bypass | Grant union |
  |---|---|---|---|
  | nothing | reach | every privileged system actor | applies |
  | `human_only` | do not reach | does not reach | applies to people; a system actor gets nothing from it, nor does an automation principal |
  | `machinery_only` | do not reach | the machinery system actor only | does not apply |
  | `engine_only` | reach | does not reach | does not apply |
  | `changes_authority` | reach | as for nothing declared | applies, except to an automation principal |

  Every cell narrows a path that already exists; none adds a deny. A person's
  grants on a `human_only` action are exactly what they were.

  ## Never queries

  The declarations are compile-time DSL; the actor's name is on the struct the
  call was made with.
  """

  alias AshPlatform.SystemActor

  @doc "The actions `resource` declares human-only."
  @spec human_only(module()) :: [atom()]
  def human_only(resource),
    do: Spark.Dsl.Extension.get_opt(resource, [:platform], :human_only, [])

  @doc "The actions `resource` declares machinery-only."
  @spec machinery_only(module()) :: [atom()]
  def machinery_only(resource),
    do: Spark.Dsl.Extension.get_opt(resource, [:platform], :machinery_only, [])

  @doc "The actions `resource` declares engine-only."
  @spec engine_only(module()) :: [atom()]
  def engine_only(resource),
    do: Spark.Dsl.Extension.get_opt(resource, [:platform], :engine_only, [])

  @doc "The actions `resource` declares change authority."
  @spec changes_authority(module()) :: [atom()]
  def changes_authority(resource),
    do: Spark.Dsl.Extension.get_opt(resource, [:platform], :changes_authority, [])

  @doc """
  Whether the grant union may authorize an automation principal on `action`: neither
  human-only nor one that changes authority.
  """
  def automation?(resource, action),
    do: not human_only?(resource, action) and name(action) not in changes_authority(resource)

  @doc "True when only a person may run `action` on `resource`."
  def human_only?(resource, action), do: name(action) in human_only(resource)

  @doc "True when only the machinery system actor may run `action` on `resource`."
  def machinery_only?(resource, action), do: name(action) in machinery_only(resource)

  @doc "True when only the process and decision engines may run `action` on `resource`."
  def engine_only?(resource, action), do: name(action) in engine_only(resource)

  @doc "Whether the engine bypasses reach `action`: neither human-only nor machinery-only."
  def engine?(resource, action),
    do: not human_only?(resource, action) and not machinery_only?(resource, action)

  @doc """
  Whether a system actor's authority reaches `action`.

  Asked only about an actor already known to be a system actor. A
  machinery-only action admits the catalogue's `machinery` system actor; an actor that
  arrives as a bare system `ActorContext` carries no name and is not admitted.
  """
  def system_actor?(actor, resource, action) do
    cond do
      human_only?(resource, action) -> false
      engine_only?(resource, action) -> false
      machinery_only?(resource, action) -> machinery?(actor)
      true -> true
    end
  end

  @doc """
  Whether the grant union applies to `action`: every action but a machinery-only or an
  engine-only one.
  """
  def grants?(resource, action),
    do: not machinery_only?(resource, action) and not engine_only?(resource, action)

  defp machinery?(actor), do: SystemActor.machinery?(actor)

  defp name(%{name: name}), do: name
  defp name(name) when is_atom(name), do: name
end
