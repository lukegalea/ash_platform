defmodule AshPlatform.Library.Nomination.Dsl do
  @section %Spark.Dsl.Section{
    name: :library_nomination,
    describe: "What the host supplies to the `AshPlatform.Library.Nomination` fragment.",
    schema: [
      resolver: [
        type: {:behaviour, AshPlatform.Library.Resolver},
        required: true,
        doc: "Looks up the version a reference names."
      ]
    ]
  }

  @moduledoc """
  The `library_nomination` section. The fragment brings this extension with it.

  #{Spark.Dsl.Extension.doc([@section])}
  """

  use Spark.Dsl.Extension, sections: [@section]
end
