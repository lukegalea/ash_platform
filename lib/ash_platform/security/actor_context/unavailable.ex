defmodule AshPlatform.Security.ActorContext.Unavailable do
  @moduledoc """
  Raised when what an actor may do could not be read.

  A context built from a failed read is not the context of somebody with fewer roles: what
  they hold is not known. So none is built (`AshPlatform.Security.ActorContext.build/3`,
  `build_automation/3`), and nothing is decided from a part of one.

  `plug_status` is 503, so a Phoenix endpoint answers a request it ends with "Service
  Unavailable": the person did nothing wrong, and trying again may work. A job that raises
  it is retried like any other.

  `resource` is the resource that could not be read and `error` what its read answered. Both
  are for the operator. `error` may quote the query, so do not show the message to a person.
  """

  defexception [:resource, :error, plug_status: 503]

  @type t :: %__MODULE__{resource: module(), error: Exception.t(), plug_status: 503}

  @impl true
  def message(%{resource: resource, error: error}),
    do:
      "could not read #{inspect(resource)} to build an actor context: #{Exception.message(error)}"
end
