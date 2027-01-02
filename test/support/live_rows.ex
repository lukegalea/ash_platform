defmodule AshPlatform.Test.LiveRows do
  @moduledoc false
  # A host whose every resource can be deleted (`archived_at`) and whose reads hide nothing,
  # so what is left out of a context is left out by the package. Each has one `:set` update,
  # which deletes, restores and ends. On Postgres, where the queries are the ones a host runs.

  defmodule Domain do
    @moduledoc false
    use Ash.Domain, validate_config_inclusion?: false

    resources do
      resource AshPlatform.Test.LiveRows.BusinessUnit
      resource AshPlatform.Test.LiveRows.Role
      resource AshPlatform.Test.LiveRows.Team
      resource AshPlatform.Test.LiveRows.User
      resource AshPlatform.Test.LiveRows.Membership
      resource AshPlatform.Test.LiveRows.UserRole
      resource AshPlatform.Test.LiveRows.TeamRole
      resource AshPlatform.Test.LiveRows.AutomationRole
      resource AshPlatform.Test.LiveRows.RolePrivilege
      resource AshPlatform.Test.LiveRows.AccessGrant
    end
  end

  defmodule Resource do
    @moduledoc false
    defmacro __using__(table: table, attributes: attributes) do
      quote do
        use Ash.Resource,
          domain: AshPlatform.Test.LiveRows.Domain,
          data_layer: AshPostgres.DataLayer

        postgres do
          table unquote("live_rows_" <> table)
          repo(AshPlatform.Test.Repo)
        end

        multitenancy do
          strategy :attribute
          attribute :organization_id
          global? true
        end

        attributes do
          uuid_primary_key :id
          attribute :organization_id, :uuid, public?: true
          attribute :archived_at, :utc_datetime_usec, public?: true

          for {name, type} <- unquote(attributes) do
            attribute name, type, public?: true
          end
        end

        actions do
          defaults [:read, create: :*]

          update :set do
            accept :*
          end
        end
      end
    end
  end

  defmodule BusinessUnit do
    @moduledoc false
    use Resource, table: "units", attributes: [path: :string]
  end

  defmodule Role do
    @moduledoc false
    use Resource, table: "roles", attributes: [name: :string]
  end

  defmodule Team do
    @moduledoc false
    use Resource, table: "teams", attributes: [name: :string]
  end

  defmodule User do
    @moduledoc false
    use Resource, table: "users", attributes: [manager_id: :uuid, owning_business_unit_id: :uuid]
  end

  defmodule Membership do
    @moduledoc false
    use Resource, table: "memberships", attributes: [user_id: :uuid, team_id: :uuid]

    relationships do
      belongs_to :team, Team, define_attribute?: false
    end
  end

  defmodule UserRole do
    @moduledoc false
    use Resource,
      table: "user_roles",
      attributes: [
        user_id: :uuid,
        role_id: :uuid,
        scoping_business_unit_id: :uuid,
        valid_until: :utc_datetime_usec
      ]
  end

  defmodule TeamRole do
    @moduledoc false
    use Resource,
      table: "team_roles",
      attributes: [
        team_id: :uuid,
        role_id: :uuid,
        scoping_business_unit_id: :uuid,
        valid_until: :utc_datetime_usec
      ]
  end

  defmodule AutomationRole do
    @moduledoc false
    use Resource,
      table: "automation_roles",
      attributes: [
        principal: :atom,
        role_id: :uuid,
        scoping_business_unit_id: :uuid,
        valid_until: :utc_datetime_usec
      ]
  end

  defmodule RolePrivilege do
    @moduledoc false
    use Resource,
      table: "role_privileges",
      attributes: [
        role_id: :uuid,
        privilege_id: :uuid,
        depth: AshPlatform.Security.Types.PrivilegeDepth
      ]

    relationships do
      belongs_to :role, Role, define_attribute?: false
      belongs_to :privilege, AshPlatform.Test.Privilege, define_attribute?: false
    end
  end

  defmodule AccessGrant do
    @moduledoc false
    use Resource,
      table: "access_grants",
      attributes: [
        principal_id: :uuid,
        resource_name: :string,
        record_id: :uuid,
        rights_mask: :integer,
        inherited_rights_mask: :integer
      ]
  end

  defmodule ActorContext do
    @moduledoc false
    use AshPlatform.Security.ActorContext,
      business_unit: BusinessUnit,
      team_membership: Membership,
      user_role: UserRole,
      team_role: TeamRole,
      role_privilege: RolePrivilege,
      access_grant: AccessGrant,
      automation_role: AutomationRole
  end

  defmodule ManagerContext do
    @moduledoc false
    # The same with the manager model on (`config/config.exs`).
    use AshPlatform.Security.ActorContext,
      business_unit: BusinessUnit,
      team_membership: Membership,
      user_role: UserRole,
      team_role: TeamRole,
      role_privilege: RolePrivilege,
      access_grant: AccessGrant,
      user: User,
      hierarchy: {:ash_platform, :live_rows_hierarchy}
  end

  defmodule PrivilegedRoles do
    @moduledoc false
    use AshPlatform.Security.PrivilegedRoles,
      actor_context: ActorContext,
      privilege: AshPlatform.Test.Privilege,
      role: Role
  end
end
