defmodule AshPlatform.Security.PrivilegedRolesTest do
  @moduledoc """
  A role is privileged by what it grants, never by its name; who holds a role is who the
  actor context counts; a grant that makes a held role privileged is stamped for review;
  and an operator-only privilege is granted by a system actor alone.
  """

  use ExUnit.Case, async: false

  alias AshPlatform.Security.PrivilegeCatalogue
  alias AshPlatform.Test

  alias AshPlatform.Test.{
    Privilege,
    PrivilegedRoles,
    Role,
    RolePrivilege,
    Setting,
    TeamMembership,
    TeamRole,
    Thing,
    UserRole
  }

  setup do
    %{org: Ash.UUID.generate(), opts: []}
    |> then(&Map.put(&1, :opts, authorize?: false, tenant: &1.org))
  end

  defp privilege(resource, verb) do
    Ash.create!(
      Privilege,
      %{resource_name: inspect(resource), access_right: verb, name: "prv#{verb}"},
      authorize?: false
    )
  end

  defp role(org, name \\ "A role"),
    do: Ash.create!(Role, %{name: name}, tenant: org, authorize?: false)

  defp grant(org, role, privilege) do
    Ash.create!(
      RolePrivilege,
      %{role_id: role.id, privilege_id: privilege.id, depth: :global},
      tenant: org,
      authorize?: false
    )
  end

  defp audited_grant(org, role, privilege, opts) do
    RolePrivilege
    |> Ash.Changeset.for_create(
      :audited_grant,
      %{role_id: role.id, privilege_id: privilege.id, depth: :global},
      Keyword.merge([tenant: org], opts)
    )
    |> Ash.create()
  end

  defp assign(org, user_id, role, attrs \\ %{}) do
    Ash.create!(UserRole, Map.merge(%{user_id: user_id, role_id: role.id}, attrs),
      tenant: org,
      authorize?: false
    )
  end

  describe "the catalogue's authority pairs" do
    test "a verb reaching a change-authority action, and the writes of an authority domain" do
      pairs = PrivilegeCatalogue.authority_pairs([Thing, Role], [Test.AuthorityDomain])

      assert {inspect(Thing), :write} in pairs
      refute {inspect(Thing), :read} in pairs

      for verb <- PrivilegeCatalogue.writing_verbs(), do: assert({inspect(Role), verb} in pairs)
      refute {inspect(Role), :read} in pairs
    end
  end

  describe "which roles are privileged" do
    test "by what the role grants, whatever it is called", %{org: org, opts: opts} do
      named = role(org, "Administrator")
      grant(org, named, privilege(Thing, :read))
      refute PrivilegedRoles.privileged?(named.id, opts)

      plain = role(org, "Helper")
      grant(org, plain, privilege(Role, :write))
      assert PrivilegedRoles.privileged?(plain.id, opts)

      operator = role(org, "Ops")
      grant(org, operator, privilege(Setting, :read))
      assert PrivilegedRoles.privileged?(operator.id, opts)

      assert PrivilegedRoles.privileged_role_ids([named.id, plain.id, nil], opts) ==
               MapSet.new([plain.id])
    end

    test "a privilege by its id; an unknown or missing id is not privileged" do
      assert PrivilegedRoles.privileged_privilege?(privilege(Thing, :write).id)
      refute PrivilegedRoles.privileged_privilege?(privilege(Thing, :read).id)
      refute PrivilegedRoles.privileged_privilege?(Ash.UUID.generate())
      refute PrivilegedRoles.privileged_privilege?(nil)
    end
  end

  describe "who holds a role" do
    test "directly or through a team, while the assignment is in force",
         %{org: org, opts: opts} do
      role = role(org)
      direct = Ash.UUID.generate()
      expired = Ash.UUID.generate()
      member = Ash.UUID.generate()
      team = Ash.UUID.generate()

      assign(org, direct, role)
      assign(org, expired, role, %{valid_until: DateTime.add(DateTime.utc_now(), -60)})

      Ash.create!(TeamRole, %{team_id: team, role_id: role.id}, tenant: org, authorize?: false)

      Ash.create!(TeamMembership, %{team_id: team, user_id: member},
        tenant: org,
        authorize?: false
      )

      assert Enum.sort(PrivilegedRoles.holder_ids(role.id, opts)) == Enum.sort([direct, member])
      assert PrivilegedRoles.holder_ids(nil, opts) == []
    end

    test "the role's name", %{org: org, opts: opts} do
      assert PrivilegedRoles.role_name(role(org, "Reviewer").id, opts) == "Reviewer"
      assert PrivilegedRoles.role_name(nil, opts) == nil
    end
  end

  describe "stamping a privilege grant" do
    test "privileged, with the role's name, when it makes a held role privileged",
         %{org: org} do
      role = role(org, "Helper")
      assign(org, Ash.UUID.generate(), role)

      {:ok, row} = audited_grant(org, role, privilege(Role, :write), authorize?: false)

      assert row.__metadata__.audit_metadata == %{"privileged" => true, "role_name" => "Helper"}
    end

    test "not privileged when nobody holds the role", %{org: org} do
      role = role(org)

      {:ok, row} = audited_grant(org, role, privilege(Role, :write), authorize?: false)

      assert row.__metadata__.audit_metadata == %{"privileged" => false}
    end

    test "not privileged when the role already was", %{org: org} do
      role = role(org)
      assign(org, Ash.UUID.generate(), role)
      grant(org, role, privilege(Role, :create))

      {:ok, row} = audited_grant(org, role, privilege(Role, :write), authorize?: false)

      assert row.__metadata__.audit_metadata == %{"privileged" => false}
    end

    test "not privileged for a privilege that is not", %{org: org} do
      role = role(org)
      assign(org, Ash.UUID.generate(), role)

      {:ok, row} = audited_grant(org, role, privilege(Thing, :read), authorize?: false)

      assert row.__metadata__.audit_metadata == %{"privileged" => false}
    end
  end

  describe "granting an operator-only privilege" do
    test "a person is refused, naming the path that may grant it", %{org: org} do
      person = %{__struct__: Test.Person, id: Ash.UUID.generate()}

      assert {:error, %Ash.Error.Invalid{errors: [error]}} =
               audited_grant(org, role(org), privilege(Setting, :read), actor: person)

      assert error.field == :privilege_id
      assert error.message =~ "reserved for the platform operator"
      assert error.message =~ "the operator task"
    end

    test "a system actor, or trusted code with authorization off, may grant it",
         %{org: org} do
      assert {:ok, _} =
               audited_grant(org, role(org), privilege(Setting, :read),
                 actor: Test.SystemActor.seed()
               )

      assert {:ok, _} =
               audited_grant(org, role(org), privilege(Setting, :read), authorize?: false)
    end

    test "a person may grant a privilege that is not operator-only", %{org: org} do
      person = %{__struct__: Test.Person, id: Ash.UUID.generate()}

      changeset =
        Ash.Changeset.for_create(
          RolePrivilege,
          :audited_grant,
          %{role_id: role(org).id, privilege_id: privilege(Thing, :read).id, depth: :global},
          tenant: org,
          actor: person
        )

      assert changeset.valid?
    end
  end
end
