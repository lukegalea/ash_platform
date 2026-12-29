defmodule AshPlatform.Library.Ref do
  @moduledoc """
  An exact reference to one version of an artifact: its type, key, version and content hash.

  All four are required. A reference with no version or no hash names whatever is there when
  it is read, so `new/1` refuses it. Types and versions are kept as strings, so a reference
  reads the same before and after it is stored.

  The fields and the stored form are those of an `ash_versions` reference, so a host whose
  versions are in that registry can pass one through. There a version or a hash may be missing.
  Here neither may.
  """

  @fields [:type, :key, :version, :content_hash]
  @enforce_keys @fields
  defstruct @fields

  @type t :: %__MODULE__{
          type: String.t(),
          key: String.t(),
          version: String.t(),
          content_hash: String.t()
        }

  @doc "A reference from a map with atom or string keys, or the fields that are missing or invalid."
  @spec new(term()) :: {:ok, t()} | {:error, [atom()]}
  def new(%{} = value) do
    fields = Map.new(@fields, &{&1, text(Map.get(value, &1, Map.get(value, to_string(&1))))})

    case Enum.filter(@fields, &is_nil(fields[&1])) do
      [] -> {:ok, struct!(__MODULE__, fields)}
      missing -> {:error, missing}
    end
  end

  def new(_value), do: {:error, @fields}

  @doc "The reference as a map with string keys, the form it is stored in."
  @spec to_map(t()) :: %{String.t() => String.t()}
  def to_map(%__MODULE__{} = ref), do: Map.new(@fields, &{to_string(&1), Map.fetch!(ref, &1)})

  defp text(value) when is_binary(value), do: if(String.trim(value) == "", do: nil, else: value)
  defp text(value) when is_integer(value), do: Integer.to_string(value)
  defp text(value) when value in [nil, true, false], do: nil
  defp text(value) when is_atom(value), do: Atom.to_string(value)
  defp text(_value), do: nil
end
