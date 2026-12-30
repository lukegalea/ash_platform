defmodule AshPlatform.Library.Offer.Dsl do
  @section %Spark.Dsl.Section{
    name: :library_offer,
    describe: "What the host supplies to the `AshPlatform.Library.Offer` fragment.",
    schema: [
      nomination: [
        type: :atom,
        required: true,
        doc: "The host's resource that includes `AshPlatform.Library.Nomination`."
      ]
    ]
  }

  @moduledoc """
  The `library_offer` section. The fragment brings this extension with it.

  #{Spark.Dsl.Extension.doc([@section])}
  """

  use Spark.Dsl.Extension, sections: [@section]
end
