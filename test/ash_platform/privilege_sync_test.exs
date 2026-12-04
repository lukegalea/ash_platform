defmodule AshPlatform.PrivilegeSyncTest do
  @moduledoc """
  The boot-time sync: the catalogue, then every tenant's grants, counted; a failure is
  logged and never raised.
  """

  use ExUnit.Case, async: true

  import ExUnit.CaptureLog

  defmodule Sync do
    @moduledoc false
    use AshPlatform.PrivilegeSync

    @impl true
    def sync_catalogue, do: 3

    @impl true
    def tenants, do: [:a, :b]

    @impl true
    def regrant(:a), do: 2
    def regrant(:b), do: 0
  end

  defmodule Broken do
    @moduledoc false
    use AshPlatform.PrivilegeSync

    @impl true
    def sync_catalogue, do: raise("no database")

    @impl true
    def tenants, do: []

    @impl true
    def regrant(_tenant), do: 0
  end

  test "syncs the catalogue, then each tenant, and counts both" do
    assert Sync.run() == %{privileges: 3, grants: 2}
  end

  test "a failure is logged, never raised" do
    log = capture_log(fn -> assert Broken.run() == :error end)
    assert log =~ "Privilege sync skipped: no database"
  end

  test "its child spec runs once as a task" do
    assert %{id: Sync, start: {Task, :start_link, [_fun]}, restart: :temporary} =
             Sync.child_spec([])
  end
end
