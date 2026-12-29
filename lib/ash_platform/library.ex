defmodule AshPlatform.Library do
  @moduledoc """
  Offering an exact version of something the application already keeps, after a second person
  has checked it.

  | The host includes | To hold | Its acts |
  |---|---|---|
  | `AshPlatform.Library.Nomination` | one version put forward, and what the reviewer said | `nominate`, `review` |
  | `AshPlatform.Library.Offer` | a reviewed version, recommended until withdrawn | `offer`, `withdraw` |

  The host also supplies a `AshPlatform.Library.Resolver`, which looks up the version a
  reference names. `AshPlatform.Library.Signals` lists what each act tells the application.

  ## What always holds

    * A row names a version by kind, key, version and content hash, and never copies it.
    * Everything the version uses is pinned the same way, and so is what that uses. What cannot
      be looked up, or does not say what it uses, is refused.
    * Nobody reviews a nomination they had a hand in, for themselves or for someone else.
    * Each act looks the version up again, as the person acting. One that changed since it was
      nominated is neither accepted nor offered.
    * Reviewing, offering and withdrawing are a person's acts. An automation principal may
      nominate for the person it acts for.
    * On a tenant-scoped resource, an act names its tenant.

  An offer never grants anything. Reading or running the version stays with the version's own
  policies. After a withdrawal the offer leaves `available`, and `read` still shows it with the
  reason. Work that already uses the version is not touched.

  The fragments need `ash_state_machine` in the host, and are not compiled without it.
  """
end
