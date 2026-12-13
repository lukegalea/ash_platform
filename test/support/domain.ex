defmodule AshPlatform.Test.Domain do
  @moduledoc false
  use Ash.Domain, validate_config_inclusion?: false

  resources do
    resource AshPlatform.Test.BusinessUnit
    resource AshPlatform.Test.Privilege
    resource AshPlatform.Test.RolePrivilege
    resource AshPlatform.Test.UserRole
    resource AshPlatform.Test.TeamRole
    resource AshPlatform.Test.TeamMembership
    resource AshPlatform.Test.AccessGrant
    resource AshPlatform.Test.AutomationRole
    resource AshPlatform.Test.Thing
    resource AshPlatform.Test.Diary
    resource AshPlatform.Test.Unit
    resource AshPlatform.Test.Setting
    resource AshPlatform.Test.Member
    resource AshPlatform.Test.Squad
    resource AshPlatform.Test.Referrer
    resource AshPlatform.Test.Pointer
  end
end

defmodule AshPlatform.Test.AuthorityDomain do
  @moduledoc false
  # The test host's domain of who may do what.
  use Ash.Domain, validate_config_inclusion?: false

  resources do
    resource AshPlatform.Test.Role
  end
end
