defmodule AshPlatform.Library.Resolver do
  @moduledoc """
  How the host looks up the version a reference names.

  `resolve/2` finds the version by type, key and version, reads it as the caller (`opts` holds
  the `:actor` and `:tenant` of the act) and answers with what is there now:

    * `:content_hash`: the version's own hash, not the one in the reference;
    * `:dependencies`: what the version uses, each with `:type`, `:key`, `:version` and
      `:content_hash`. `[]` says it uses nothing. Leave the key out, or answer `nil`, when the
      host cannot tell: that refuses the act.

  List a dependency even when it is not pinned, not readable or not found: leaving it out would
  say the version does not use it. One with no version or hash is refused as it is, and the
  others are when they are looked up in turn.

  Answer `{:error, reason}` for a version that does not exist, that the caller may not read, or
  of a type the host does not offer. The caller sees the same message for each.

  ## With an `ash_versions` registry

  Only a lookup that found the version and confirmed its hash is `{:ok, _}` here. One it could
  not verify is an error. Pass on the references it lists as dependencies whatever their status,
  and answer `nil` when the type declares none or the listing failed. A type that is not in the
  registry is the host's to look up or refuse.
  """

  alias AshPlatform.Library.Ref

  @callback resolve(Ref.t(), opts :: [actor: term(), tenant: term()]) ::
              {:ok, %{content_hash: String.t(), dependencies: [map()]}} | {:error, term()}

  @doc """
  Checks that `ref` still names what it says, and pins everything it uses.

  Answers the references of every dependency, and of theirs, sorted and without repeats.
  """
  @spec pin(module(), Ref.t(), keyword()) :: {:ok, [Ref.t()]} | {:error, String.t()}
  def pin(resolver, %Ref{} = ref, opts) do
    with {:ok, seen} <- walk(resolver, [ref], MapSet.new(), opts) do
      {:ok, seen |> MapSet.delete(ref) |> Enum.sort_by(&Ref.to_map/1)}
    end
  end

  defp walk(_resolver, [], seen, _opts), do: {:ok, seen}

  defp walk(resolver, [ref | rest], seen, opts) do
    if MapSet.member?(seen, ref) do
      walk(resolver, rest, seen, opts)
    else
      with {:ok, dependencies} <- current(resolver, ref, opts),
           do: walk(resolver, dependencies ++ rest, MapSet.put(seen, ref), opts)
    end
  end

  defp current(resolver, ref, opts) do
    hash = ref.content_hash

    case resolver.resolve(ref, opts) do
      {:ok, %{content_hash: ^hash, dependencies: dependencies}} when is_list(dependencies) ->
        pinned(ref, dependencies)

      {:ok, %{content_hash: ^hash}} ->
        {:error, "#{name(ref)} does not say what it depends on"}

      {:ok, _other} ->
        {:error, "#{name(ref)} is not the content that was named"}

      _not_found ->
        {:error, "#{name(ref)} was not found"}
    end
  end

  defp pinned(ref, dependencies) do
    Enum.reduce_while(dependencies, {:ok, []}, fn dependency, {:ok, refs} ->
      case Ref.new(dependency) do
        {:ok, dependency} ->
          {:cont, {:ok, [dependency | refs]}}

        {:error, missing} ->
          {:halt,
           {:error,
            "#{name(ref)} has a dependency with no #{Enum.map_join(missing, ", ", &label/1)}"}}
      end
    end)
  end

  defp label(field), do: field |> to_string() |> String.replace("_", " ")
  defp name(ref), do: "#{ref.type} #{ref.key} version #{ref.version}"
end
