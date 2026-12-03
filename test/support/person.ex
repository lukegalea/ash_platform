defmodule AshPlatform.Test.Person do
  @moduledoc false
  # A person actor: a struct, as a host's user record is.
  defstruct [:id, :owning_business_unit_id, :lifecycle_status, :badge, :__metadata__]
end
