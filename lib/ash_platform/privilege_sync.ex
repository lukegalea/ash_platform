defmodule AshPlatform.PrivilegeSync do
  @moduledoc """
  Keeps the privilege catalogue and every tenant's standing grants in step with the
  resources the build defines, at every boot.

  A resource added after a tenant was provisioned has privileges nobody holds, so the role
  meant to reach everything silently stops reaching it; the symptom is a forbidden write
  (or an empty screen) on a resource an administrator can see, which reads as a bug in the
  resource rather than a stale grant. Syncing the catalogue and regranting each tenant on
  boot closes that gap without anyone remembering a deploy step.

  ## The host declares what to sync

      defmodule MyApp.Platform.PrivilegeSync do
        use AshPlatform.PrivilegeSync

        @impl true
        def sync_catalogue, do: MyApp.Seeder.seed_privileges()

        @impl true
        def tenants, do: MyApp.Accounts.list_tenant_ids!()

        @impl true
        def regrant(tenant), do: MyApp.Seeder.regrant_administrator_privileges(tenant)
      end

      # in the application's children, off in :test
      MyApp.Platform.PrivilegeSync

  Each callback should be idempotent and diff-only, so an up-to-date deployment pays a
  handful of reads. Which roles are widened, and with what, is the host's decision in
  `regrant/1`.

  The `use` defines `child_spec/1`, a `:temporary` `Task` that runs `run/0` once, off the
  boot path. A failure is logged, never fatal: the application serves exactly as it would
  have without it.
  """

  require Logger

  @doc "Writes the missing or changed catalogue rows. Returns how many."
  @callback sync_catalogue() :: non_neg_integer()

  @doc "The tenants whose grants `regrant/1` brings up to date."
  @callback tenants() :: [term()]

  @doc "Adds the grants `tenant` is missing. Returns how many."
  @callback regrant(tenant :: term()) :: non_neg_integer()

  @doc false
  defmacro __using__(_opts) do
    quote do
      @behaviour AshPlatform.PrivilegeSync

      @doc "The child spec: a `:temporary` `Task` running `run/0` once."
      def child_spec(_arg), do: Supervisor.child_spec({Task, &run/0}, id: __MODULE__)

      @doc "Syncs the catalogue, then each tenant's grants. Returns the counts."
      @spec run() :: %{privileges: non_neg_integer(), grants: non_neg_integer()} | :error
      def run, do: AshPlatform.PrivilegeSync.run(__MODULE__)
    end
  end

  @doc "Runs `module`'s sync: the catalogue, then each tenant's grants. Returns the counts."
  @spec run(module()) :: %{privileges: non_neg_integer(), grants: non_neg_integer()} | :error
  def run(module) do
    privileges = module.sync_catalogue()
    grants = Enum.reduce(module.tenants(), 0, &(&2 + module.regrant(&1)))

    if privileges + grants > 0 do
      Logger.info("Privilege sync: #{privileges} privileges written, #{grants} grants added")
    end

    %{privileges: privileges, grants: grants}
  rescue
    error ->
      Logger.warning("Privilege sync skipped: #{Exception.message(error)}")
      :error
  end
end
