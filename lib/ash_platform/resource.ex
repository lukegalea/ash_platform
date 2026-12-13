defmodule AshPlatform.Resource do
  @moduledoc """
  The platform base resource. A host declares its base once, and every resource of the
  host uses that base.

      defmodule MyApp.Resource do
        use AshPlatform.Resource,
          event_log: MyApp.Audit.EventLog,
          audit_changes: [MyApp.Changes.StampCorrelation],
          extensions: [AshAdmin.Resource, AshOpenLineage.Extension],
          lineage: MyApp.Lineage.Transport,
          engines: [AshBpmn.Checks.AshBpmnInteraction]
      end

      defmodule MyApp.Accounts.Team do
        use MyApp.Resource,
          domain: MyApp.Accounts,
          cdm_entity: "Team"
      end

  ## The base's own options

  Set once, in the host's `use AshPlatform.Resource`:

    * `:event_log` — the host's AshEvents event log. Required when any resource is
      audited (`audit?: true`, the default).
    * `:audit_changes` — changes added to every audited resource's create, update and
      destroy actions, ahead of the event being written: what the host stamps into the
      event's metadata (a correlation id, the tenant). Default `[]`.
    * `:extensions` — extensions every resource carries, after
      `AshPlatform.SystemAttributes` and in this order. Default `[]`.
    * `:lineage` — an `AshOpenLineage` transport. When set, every resource gets a
      `lineage` block naming it (and `lineage?: false` turns emission off for one
      resource); list `AshOpenLineage.Extension` in `:extensions` with it. Default: none.
    * `:engines` — the engine checks the policy set opens a narrowed bypass for
      (`AshPlatform.Security.Policies`). Default `[]`.
    * `:tenant_references` — the host's `AshPlatform.Security.TenantReferences` module. When
      set, a person's create or update may name only rows of their own tenant
      (`AshPlatform.Changes.OwnTenantReferences`). Default: none.

  ## What a resource gets

  This is where "batteries included" actually lives. Audit, telemetry,
  ownership, tenancy, soft delete and authorization are consequences of using
  the base, not per-resource chores that decay under deadline.

  | Concern | Source |
  |---|---|
  | Data layer | `AshPostgres.DataLayer` |
  | Authorization | `Ash.Policy.Authorizer` |
  | Ownership, provenance, lifecycle, concurrency, tenancy | `AshPlatform.SystemAttributes` |
  | Audit | `AshEvents.Events`, into the host's one central log (`:event_log`) |
  | Soft delete | `AshArchival.Resource` |
  | Tenant boundary and the grant union | `AshPlatform.Security.TenantBoundary`, `AshPlatform.Security.Policies` |
  | References kept in the tenant | `AshPlatform.Changes.OwnTenantReferences`, when the base names `:tenant_references` |
  | Everything else every resource carries | the base's `:extensions` |

  ## A resource's options

    * `:domain` — required, as for any Ash resource.
    * `:ownership` — `:user_owned` (default), `:business_owned`,
      `:organization_owned`, or `:none`. Mirrors Dataverse's OwnershipType and
      decides which authorization depths apply. See
      `AshPlatform.SystemAttributes` for what each adds.
    * `:tenant?` — add `organization_id` and attribute multitenancy. Default `true`.
    * `:lifecycle?` — add `lifecycle_status` and the derived `state_code`/
      `status_code`. Default `true`.
    * `:state_machine?` — drive `lifecycle_status` with `AshStateMachine` and add
      its transition actions. Default `true`; off only for a strangled read model
      whose status is a read-only projection of a legacy value
      (`AshPlatform.Verifiers.ProjectedLifecycle`).
    * `:cdm_entity` — provenance string, e.g. `"Team"`.
    * `:self_service` — actions any active tenant member may run on their own
      behalf with no role grant; see `AshPlatform.Security.Checks.SelfService`
      Default `[]`.
    * `:human_only` — actions only a person may run: neither engine bypass nor
      the system-actor bypass reaches them, so only the caller's own grants
      can authorize one. Narrows bypasses; denies nothing. Default `[]`.
    * `:changes_authority` — actions that change who may do what (role
      assignments, a role's privileges, team membership, a user's place in the
      hierarchy, a record share): the grant union does
      not apply to an automation principal on them. People, system actors and
      the engines are untouched. Default `[]`.
    * `:machinery_only` — actions only the machinery system actor may run
      (`AshPlatform.SystemActor`): the system-actor bypass reaches them for it
      alone, and the grant union
      does not apply to them. Default `[]`.
    * `:engine_only` — actions only the process and decision engines may run: the
      engine bypasses reach them, the system-actor bypass does not, and the grant
      union does not apply to them. For rows other code trusts as the engines'
      own record. Default `[]`.
    * `:optimistic_lock?` — put `optimistic_lock(:version_number)` on every
      update action, so a write made from a stale copy of a row fails with
      `Ash.Error.Changes.StaleRecord` instead of overwriting the write it did
      not see, and `version_number` counts writes. Default `true`; off only for
      a strangled read model that projects `version_number` as a constant
      (`AshStrangler.Verifiers.VerifyOptimisticLock` refuses the lock on its
      writes while a view stands in for the table).
    * `:secured_fields` — attributes a row grant does not hand over: Dataverse's
      secured columns, distinct from Ash's `sensitive?`, which only redacts logs. For
      each one the base writes a field policy authorizing a read only through a role
      granting `:read` on the column's own privilege, `"<Resource>#<field>"`, at a depth
      that reaches the row (`{AshPlatform.Security.Checks.RoleGrant, field: name}`),
      plus `field_policy :*` authorizing every other field. Additive like every grant: no
      `forbid_if`, and the privilege catalogue writes the column's privilege at boot, so
      the Administrator holds it. Without the grant the value reads as
      `%Ash.ForbiddenField{}` and a filter on it matches nothing. Reads only: a write to
      the column follows the row grant. Verified by
      `AshPlatform.Verifiers.SecuredFields`. Default `[]`.
    * `:audit?` — write to the central event log. Default `true`.
    * `:archival?` — soft delete. Default `true`.
    * `:lineage?` — emit an OpenLineage COMPLETE RunEvent on every successful
      write, when the base names a `:lineage` transport. Default `true`. Off only for
      the lineage store's own resources: recording a run must not emit a run, or
      every write would feed itself.
    * `:api_type` — expose the resource over JSON:API and GraphQL under this
      type name, e.g. `:business_unit`. Omitting it (the default) means the
      resource has no public API surface at all. Exposure is opt-in per resource
      precisely so that adding an internal resource never publishes it by
      accident; the routes themselves are still declared in the domain.
    * `:policies?` — inherit the standard policy set from
      `AshPlatform.Security.Policies`. Default `true`. Setting this to `false`
      does **not** make a resource public — with an authorizer and no policies,
      Ash denies everything. It exists for resources that must declare their own
      complete policy set, such as the security resources themselves. Either way
      the resource keeps the tenant boundary (`AshPlatform.Security.TenantBoundary`).
    * `:extra_grants` — grant paths this resource adds to the inherited union
      (filter checks, each one more `authorize_if`). Additive only; see
      `AshPlatform.Security.Policies`. Ignored with `policies?: false`.
    * `:authentication_plumbing?` — prepend the `ash_authentication` bypass on a
      resource that carries no `AshAuthentication` extension but is read or
      written by the sign-in machinery itself (API keys, the sign-in lockout
      counter). Those calls carry the private `ash_authentication?` context
      flag. Default `false`.
    * `:extra_extensions` — extensions to add on top (e.g. `AshStateMachine`).
    * `:facade?` — an ontology facade: a resource with no storage of its own
      that gives a vocabulary to the rows of one source resource, declared with
      `AshStrangler.Facade`, which `facade?: true` adds. It sets the opt-outs below in one
      place, so a facade file does not repeat them and cannot contradict them; passing any
      of them beside it is a compile error. Default `false`.

      | Option | Why a facade opts out |
      |---|---|
      | `data_layer: Ash.DataLayer.Simple` | Nothing is stored. Rows come from the source's read. |
      | `ownership: :none` | The source's ownership decides who reaches a row. A second owner column would be a second answer. |
      | `tenant?: false` | The tenant is carried to the source read, which refuses a call with none. A façade `organization_id` would be a column the façade does not store. |
      | `lifecycle?: false` | The lifecycle is the source's. With it off the state machine is not added either. |
      | `archival?: false` | Nothing is stored, so nothing is archived. |
      | `audit?: false` | The source's action writes the audit event: one fact, one row, on the source. |
      | `lineage?: false` | The source's action emits the run. A facade has no dataset. |
      | `optimistic_lock?: false` | The source's update actions carry the lock. |
      | `policies?: false`, no authorizer | A facade declares no rule of its own: the source's policies, field policies and secured-column grants decide, because every read and write is a call to the source made as the caller. `AshStrangler.Facade.Verifiers.VerifyOwnShape` refuses a facade that declares a policy, so it also has no `AshPlatform.Security.TenantBoundary`; the source carries it. |

      A facade adds no provenance columns and no `version_number`
      (`AshPlatform.SystemAttributes`): they would read as empty beside the
      source's real values. Map them from the source like any other attribute, or leave
      them out.

  Anything else is passed through to `use Ash.Resource`.

  ## Opting out is explicit

  Uniformity that cannot be escaped becomes an obstacle, so the switches above
  exist. The rule is that opting out is **local and greppable** — `audit?: false`
  in a resource file is a decision someone made on purpose and can be reviewed
  in a diff. A resource that silently never had auditing is not.

  Two opt-outs are structural rather than preference: the audit log itself must
  set `audit?: false` or it recurses, and immutable reference data sets
  `archival?: false` because it is never deleted.
  """

  @doc false
  defmacro __using__(base) do
    base =
      Macro.prewalk(base, fn
        {:__aliases__, _, _} = alias -> Macro.expand(alias, __CALLER__)
        other -> other
      end)

    quote do
      @doc false
      defmacro __using__(opts) do
        AshPlatform.Resource.__resource__(unquote(Macro.escape(base)), opts, __CALLER__)
      end
    end
  end

  @doc false
  def __resource__(base, opts, caller) do
    {facade?, opts} = Keyword.pop(opts, :facade?, false)
    opts = if facade?, do: facade_profile(opts), else: opts

    {ownership, opts} = Keyword.pop(opts, :ownership, :user_owned)
    {tenant?, opts} = Keyword.pop(opts, :tenant?, true)
    {lifecycle?, opts} = Keyword.pop(opts, :lifecycle?, true)
    {state_machine?, opts} = Keyword.pop(opts, :state_machine?, true)
    {cdm_entity, opts} = Keyword.pop(opts, :cdm_entity)
    {self_service, opts} = Keyword.pop(opts, :self_service, [])
    {human_only, opts} = Keyword.pop(opts, :human_only, [])
    {machinery_only, opts} = Keyword.pop(opts, :machinery_only, [])
    {engine_only, opts} = Keyword.pop(opts, :engine_only, [])
    {changes_authority, opts} = Keyword.pop(opts, :changes_authority, [])
    {optimistic_lock?, opts} = Keyword.pop(opts, :optimistic_lock?, true)
    {secured_fields, opts} = Keyword.pop(opts, :secured_fields, [])
    {audit?, opts} = Keyword.pop(opts, :audit?, true)
    {archival?, opts} = Keyword.pop(opts, :archival?, true)
    {lineage?, opts} = Keyword.pop(opts, :lineage?, true)
    {policies?, opts} = Keyword.pop(opts, :policies?, true)
    {extra_grants, opts} = Keyword.pop(opts, :extra_grants, [])
    {api_type, opts} = Keyword.pop(opts, :api_type)
    {extra_extensions, opts} = Keyword.pop(opts, :extra_extensions, [])
    {declared_extensions, opts} = Keyword.pop(opts, :extensions, [])
    {authentication_plumbing?, opts} = Keyword.pop(opts, :authentication_plumbing?, false)

    extra_extensions =
      if facade?, do: List.wrap(extra_extensions) ++ [AshStrangler.Facade], else: extra_extensions

    extensions =
      [AshPlatform.SystemAttributes | Keyword.get(base, :extensions, [])]
      |> maybe_add(audit?, AshEvents.Events)
      |> maybe_add(archival?, AshArchival.Resource)
      |> maybe_add(not is_nil(api_type), AshJsonApi.Resource)
      |> maybe_add(not is_nil(api_type), AshGraphql.Resource)
      |> maybe_add(lifecycle? and state_machine?, AshStateMachine)
      |> Kernel.++(List.wrap(extra_extensions))
      |> Kernel.++(List.wrap(declared_extensions))
      |> Enum.uniq()

    # The caller wrote `extensions: [AshAuthentication]`, so what arrives here is
    # alias AST rather than the atom -- `AshAuthentication in extensions` is
    # silently false. Expanding against the caller's environment is what turns it
    # back into a module to compare against.
    authentication? =
      authentication_plumbing? or
        Enum.any?(
          List.wrap(extra_extensions) ++ List.wrap(declared_extensions),
          &(Macro.expand(&1, caller) == AshAuthentication)
        )

    resource_opts =
      opts
      |> Keyword.put_new(:data_layer, AshPostgres.DataLayer)
      |> Keyword.put_new(:authorizers, [Ash.Policy.Authorizer])
      |> Keyword.put(:extensions, extensions)

    # Recorded in the platform section so a tool can read a resource's exposure
    # from its declaration (a data inventory, say).
    api_type_declaration = api_type && quote(do: api_type(unquote(api_type)))

    quote do
      use Ash.Resource, unquote(resource_opts)

      # Fills the four provenance columns SystemAttributes declares. Outside the
      # `audit?` branch on purpose -- the columns come from being a platform
      # resource, not from being audited, so a resource with `audit?: false`
      # still records who created and last modified it. A facade has none of them.
      unquote(stamp_provenance(facade?))

      unquote(version_lock(optimistic_lock?))

      platform do
        ownership(unquote(ownership))
        tenant?(unquote(tenant?))
        lifecycle?(unquote(lifecycle?))
        self_service(unquote(self_service))
        human_only(unquote(human_only))
        machinery_only(unquote(machinery_only))
        engine_only(unquote(engine_only))
        changes_authority(unquote(changes_authority))
        optimistic_lock?(unquote(optimistic_lock?))
        state_machine?(unquote(state_machine?))
        facade?(unquote(facade?))
        audit?(unquote(audit?))
        secured_fields(unquote(secured_fields))

        unquote(api_type_declaration)

        unquote(
          if cdm_entity do
            quote do: cdm_entity(unquote(cdm_entity))
          end
        )
      end

      unquote(lineage(base[:lineage], lineage?))

      unquote(
        if audit? do
          quote do
            events do
              event_log(unquote(event_log!(base)))
            end

            # What the host stamps onto every audit event (a correlation id, the
            # tenant), so the rows one user action produces read as one operation.
            unquote(audit_changes(Keyword.get(base, :audit_changes, [])))
          end
        end
      )

      # A person's references stay in their tenant, audited or not. A facade writes no row.
      unquote(tenant_references(base[:tenant_references], facade?))

      # Before every other policy, and with `policies?: false` too: an actor's
      # authority applies only in the tenant its context was built for. Not on a
      # facade, which has no authorizer and no policy (see `:facade?`).
      unquote(tenant_boundary(facade?))

      unquote(
        if policies? do
          quote do
            use AshPlatform.Security.Policies,
              engines: unquote(Keyword.get(base, :engines, [])),
              authentication?: unquote(authentication?),
              extra_grants: unquote(extra_grants)
          end
        end
      )

      unquote(secured_field_policies(secured_fields))

      unquote(
        if api_type do
          quote do
            json_api do
              type unquote(to_string(api_type))
            end

            graphql do
              type unquote(api_type)
            end
          end
        end
      )

      unquote(
        if lifecycle? and state_machine? do
          lifecycle = AshPlatform.Lifecycle

          transitions =
            for {action, from, to} <- lifecycle.transitions() do
              quote do
                transition(unquote(action), from: unquote(from), to: unquote(to))
              end
            end

          # One update action per transition. Named after the transition rather
          # than being a generic `:update` that happens to set a field, so the
          # audit log records "deactivate" and not an anonymous update -- the
          # same argument as User.assign_to_business_unit.
          actions =
            for {action, _from, to} <- lifecycle.transitions() do
              quote do
                update unquote(action) do
                  description "Lifecycle transition. Guarded by the state machine."
                  accept []
                  require_atomic? false
                  # transition_state/1 takes the TARGET STATE, not the action
                  # name. Passing the action name yields the confusing
                  # "Attempted to change state to :deactivate ... no matching
                  # transition was configured".
                  change transition_state(unquote(to))
                end
              end
            end

          quote do
            state_machine do
              state_attribute(:lifecycle_status)
              initial_states([unquote(lifecycle.default_status())])
              default_initial_state(unquote(lifecycle.default_status()))

              transitions do
                (unquote_splicing(transitions))
              end
            end

            actions do
              (unquote_splicing(actions))
            end
          end
        end
      )
    end
  end

  # Each option is set here and refused if the caller also passes
  # it: a facade that restates an opt-out could contradict it, and the profile exists so
  # that the opt-outs are written once.
  @facade_profile [
    data_layer: Ash.DataLayer.Simple,
    authorizers: [],
    ownership: :none,
    tenant?: false,
    lifecycle?: false,
    archival?: false,
    audit?: false,
    lineage?: false,
    optimistic_lock?: false,
    policies?: false
  ]

  defp facade_profile(opts) do
    case Keyword.take(opts, Keyword.keys(@facade_profile)) do
      [] ->
        Keyword.merge(opts, @facade_profile)

      given ->
        raise ArgumentError,
              "`facade?: true` sets #{inspect(Keyword.keys(@facade_profile))} itself " <>
                "; remove #{inspect(Keyword.keys(given))} from the `use`."
    end
  end

  defp event_log!(base) do
    Keyword.get(base, :event_log) ||
      raise ArgumentError,
            "an audited resource needs the base's `:event_log` (`use AshPlatform.Resource, " <>
              "event_log: MyApp.Audit.EventLog`), or `audit?: false` on the resource"
  end

  defp tenant_references(nil, _facade?), do: nil
  defp tenant_references(_host, true), do: nil

  defp tenant_references(host, false) do
    quote do
      changes do
        change {AshPlatform.Changes.OwnTenantReferences, host: unquote(host)},
          on: [:create, :update]
      end
    end
  end

  defp audit_changes([]), do: nil

  defp audit_changes(changes) do
    entries =
      for change <- changes do
        quote do: change(unquote(change), on: [:create, :update, :destroy])
      end

    quote do
      changes do
        (unquote_splicing(entries))
      end
    end
  end

  defp lineage(nil, _lineage?), do: nil

  defp lineage(transport, lineage?) do
    quote do
      lineage do
        transport(unquote(transport))

        unquote(
          unless lineage? do
            quote do: emit_on([])
          end
        )
      end
    end
  end

  defp stamp_provenance(true), do: nil

  defp stamp_provenance(false) do
    quote do
      changes do
        change AshPlatform.Changes.StampProvenance, on: [:create, :update]
      end
    end
  end

  defp tenant_boundary(true), do: nil

  defp tenant_boundary(false) do
    quote do
      use AshPlatform.Security.TenantBoundary
    end
  end

  defp maybe_add(list, true, extension), do: [extension | list]
  defp maybe_add(list, false, _extension), do: list

  # `version_number` is an optimistic lock. Ash's own change, not an
  # increment: on a non-atomic update (every audited one -- the AshEvents wrapper
  # refuses atomics) an increment computes N+1 from the row each writer loaded, so two
  # writers both write N+1 and the second silently wins. The lock adds
  # `WHERE version_number = N` to the UPDATE, so the second writer matches no row and
  # gets a StaleRecord error.
  defp version_lock(false), do: nil

  defp version_lock(true) do
    quote do
      changes do
        change optimistic_lock(:version_number), on: [:update]
      end
    end
  end

  # Column security as grants: each secured field is readable through a role
  # granting its own privilege, and every other field is as visible as the row. The
  # preparation sits on every platform resource, because a lookup by a secured column
  # can start from another resource, across a relationship.
  defp secured_field_policies([]) do
    quote do
      preparations do
        prepare AshPlatform.Security.Preparations.SecuredFieldRefs
      end
    end
  end

  defp secured_field_policies(secured_fields) do
    field_policies =
      for field <- secured_fields do
        quote do
          field_policy unquote(field) do
            authorize_if {AshPlatform.Security.Checks.RoleGrant, field: unquote(field)}
          end
        end
      end

    quote do
      unquote(secured_field_policies([]))

      # A form sends back what its reader was shown for a hidden column; an update keeps
      # the stored value instead of writing that stand-in over it.
      changes do
        change AshPlatform.Security.Changes.KeepHiddenSecuredFields, on: [:update]
      end

      field_policies do
        (unquote_splicing(field_policies))

        field_policy :* do
          authorize_if always()
        end
      end
    end
  end
end
