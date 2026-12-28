defmodule Scrollcards.Generation.LLMTest do
  use ExUnit.Case, async: true

  alias Scrollcards.Generation.LLM

  describe "build_messages/3" do
    test "single generation keeps a single templated prompt" do
      inputs = %{"documents" => [%{title: "Doc", text: "Contenu"}], "existing" => []}
      messages = LLM.build_messages("plan_fiches", "des fiches sur le compost", inputs)
      assert is_binary(messages)
      assert messages =~ "des fiches sur le compost"
    end

    test "extension sends system message then one user message per prompt" do
      inputs = %{
        "documents" => [%{title: "Doc", text: "Contenu"}],
        "existing" => ["Qu'est-ce que le compost ?"],
        "conversation" => ["des fiches sur le tri des déchets", "encore 5 autres sur le compost"]
      }

      messages = LLM.build_messages("plan_fiches", "encore 5 autres sur le compost", inputs)
      assert is_list(messages)

      [system | users] = messages
      assert system.role == :system
      assert Enum.any?(system.content, &(&1.text =~ "Qu'est-ce que le compost ?"))
      assert Enum.any?(system.content, &(&1.text =~ "Contenu"))

      assert Enum.map(users, & &1.role) == [:user, :user]

      assert Enum.map(users, fn m -> Enum.map_join(m.content, & &1.text) end) == [
               "des fiches sur le tri des déchets",
               "encore 5 autres sur le compost"
             ]
    end
  end
end
