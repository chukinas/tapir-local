defmodule Tapir.Board.ChecklistItemsTest do
  use ExUnit.Case, async: true

  alias Tapir.Board.ChecklistItems

  defp note(texts), do: Enum.map_join(texts, "\n", &"- [ ] #{&1}")

  defp ids(texts, recorded \\ []) do
    Map.new(ChecklistItems.items(note(texts), recorded), &{&1.text, &1.id})
  end

  # Which old item each new one is, by text; nil for a new item.
  defp carried(old, new) do
    recorded = ChecklistItems.carry(note(old), [], note(new))
    was = Map.new(ids(old), fn {text, id} -> {id, text} end)
    new_ids = ids(new, recorded)
    Enum.map(new, &was[new_ids[&1]])
  end

  test "an id comes from the text, and nothing is recorded until it is reworded" do
    assert ChecklistItems.carry(note(["a", "b"]), [], note(["b", "c", "a"])) == []

    assert [{"Bid due date?", id}] =
             ChecklistItems.carry(note(["Bid due?"]), [], note(["Bid due date?"]))

    assert id == ids(["Bid due?"])["Bid due?"]
    # and back
    assert ChecklistItems.carry(
             note(["Bid due date?"]),
             [{"Bid due date?", id}],
             note(["Bid due?"])
           ) == []
  end

  test "keeps moved and reworded items, and tells new ones apart" do
    old = ["files match?", "job walk?", "RFIs due?", "Bid due?"]
    assert carried(old, Enum.reverse(old)) == Enum.reverse(old)

    assert carried(old, ["files match?", "Jobwalk???", "RFIs due?", "Bid due, says GC?"]) == old

    assert carried(old, ["files match?", "phone the GC", "RFIs due?", "Bid due?"]) ==
             ["files match?", nil, "RFIs due?", "Bid due?"]

    # alike, but not where the old one was
    assert carried(old, ["job walk photos", "files match?", "RFIs due?", "Bid due?"]) ==
             [nil, "files match?", "RFIs due?", "Bid due?"]

    # two reworded side by side go to the likeliest
    assert carried(["gear quote", "gear drawings"], ["gear drawings sent", "gear quote in"]) ==
             ["gear drawings", "gear quote"]
  end

  test "a new item written as a reworded one once was gets an id of its own" do
    recorded = ChecklistItems.carry(note(["walk"]), [], note(["walk site"]))
    recorded = ChecklistItems.carry(note(["walk site"]), recorded, note(["walk site", "walk"]))
    ids = ids(["walk site", "walk"], recorded)
    assert ids["walk site"] == ids(["walk"])["walk"]
    assert ids["walk"] != ids["walk site"]
  end

  test "two items with one text have ids of their own" do
    assert [%{id: first}, %{id: second}] = ChecklistItems.items(note(["a", "a"]))
    assert first != second
    assert ChecklistItems.tick(note(["a", "a"]), [], [second]) == "- [ ] a\n- [x] a"
  end
end
