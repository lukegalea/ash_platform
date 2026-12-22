defmodule AshPlatform.SerialFilesGuardTest do
  # The checks are ScopedEnv.Guard.Case's (plain file reads, no database). Every list only
  # shrinks: make a file async, or move its write to ScopedEnv.Test, then delete its line.
  use ScopedEnv.Guard.Case,
    # Serial test files when the guard went in.
    serial_seed: ~w(
      test/ash_platform/security/grants_test.exs
      test/ash_platform/security/privileged_roles_test.exs
      test/ash_platform/security/tenant_references_test.exs
      test/ash_platform/security/unreadable_context_test.exs
    )
end
