defmodule AshPlatform.Library.Nomination.Info do
  @moduledoc "What a nomination resource declares, and whether a nomination still holds."

  alias AshPlatform.Library.{Ref, Resolver}

  @doc "The host's resolver."
  @spec resolver(module()) :: module()
  def resolver(resource),
    do: Spark.Dsl.Extension.get_opt(resource, [:library_nomination], :resolver)

  @doc """
  `:ok` when the version named, and everything it uses, is what the nomination recorded.
  Looked up as the caller in `opts`.
  """
  @spec unchanged(Ash.Resource.record(), keyword()) :: :ok | {:error, String.t()}
  def unchanged(%resource{} = nomination, opts) do
    with {:ok, ref} <- Ref.new(nomination),
         {:ok, pins} <- Resolver.pin(resolver(resource), ref, opts) do
      if Enum.map(pins, &Ref.to_map/1) == nomination.dependencies,
        do: :ok,
        else: {:error, "what the version uses has changed since it was nominated"}
    else
      {:error, message} when is_binary(message) -> {:error, message}
      {:error, _missing} -> {:error, "the nomination does not name an exact version"}
    end
  end
end
