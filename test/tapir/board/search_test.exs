defmodule Tapir.Board.SearchTest do
  use ExUnit.Case, async: true

  alias Tapir.Board.Search

  defp node(id, x, y, text) do
    Map.merge(%{id: id, x: x, y: y, description: "", details: "", notes: ""}, Map.new(text))
  end

  test "finds names and both notes, left to right and then top to bottom" do
    nodes = [
      node("c", 300, 0, description: "Send RFQ"),
      node("b", 0, 90, details: "- [ ] rfq out"),
      node("a", 0, 10, notes: "waiting on Rfq"),
      node("d", 0, 0, description: "Submit")
    ]

    assert Search.hits(nodes, " rfq ") == ["a", "b", "c"]
    assert Search.hits(nodes, "  ") == []
    assert Search.hits(nodes, nil) == []
  end

  test "takes the words as typed, punctuation and all" do
    assert Search.hits([node("a", 0, 0, description: "Bond (5%)?")], "(5%)?") == ["a"]
    assert Search.hits([node("a", 0, 0, description: "Bond")], ".") == []
  end

  test "cuts a line at each match" do
    assert Search.pieces("RFQ the rfq", "rfq") == [{"RFQ", true}, {" the ", false}, {"rfq", true}]
    assert Search.pieces("Submit", "rfq") == [{"Submit", false}]
  end

  test "steps round the hits" do
    hits = ["a", "b", "c"]
    assert Search.step(hits, nil, 1) == {0, "a"}
    assert Search.step(hits, nil, -1) == {2, "c"}
    assert Search.step(hits, {2, "c"}, 1) == {0, "a"}
    assert Search.step([], nil, 1) == nil
  end

  test "carries on from a hit that has gone" do
    assert Search.step(["a", "c"], {1, "b"}, 1) == {1, "c"}
    assert Search.step(["a", "c"], {1, "b"}, -1) == {0, "a"}
  end
end
