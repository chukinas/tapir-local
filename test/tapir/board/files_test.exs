defmodule Tapir.Board.FilesTest do
  use ExUnit.Case, async: true

  alias Tapir.Board.{Files, InvalidFileError, Json}

  @today ~D[2026-12-16]
  @fixtures Path.expand("../../support/fixtures/board", __DIR__)

  defp fixture(name) do
    @fixtures |> Path.join(name) |> File.read!() |> String.replace("\r\n", "\n")
  end

  defp decode(value) when is_binary(value), do: Files.decode!(value, "The file")
  defp decode(value), do: value |> Jason.encode!() |> decode()

  defp board(nodes, edges \\ []), do: %{nodes: nodes, edges: edges}

  defp join(checklist, bid \\ board([])) do
    Files.join!(decode(checklist), decode(bid), today: @today)
  end

  defp save(joined) do
    {checklist, bid} = Files.split(joined.document, joined.checklist_extras)
    {Json.encode(checklist), Json.encode(bid)}
  end

  defp saved(checklist, bid) do
    {checklist, bid} = checklist |> join(bid) |> save()
    {Jason.decode!(checklist), Jason.decode!(bid)}
  end

  defp task(joined, uuid), do: Enum.find(joined.document.tasks, &(&1.uuid == uuid))

  # The *.saved.json files are what the JavaScript app writes for these inputs,
  # except that a ticked item is held by its id.
  test "saves the same files as the JavaScript app" do
    joined = join(fixture("checklist.json"), fixture("bid.json"))
    {checklist, bid} = save(joined)

    assert checklist == fixture("checklist.saved.json")
    assert bid == fixture("bid.saved.json")
    assert joined.orphan_count == 1
    assert joined.document.dropped_link_count == 6
    assert joined.document.dropped_rank_count == 2
  end

  test "saving what was saved changes nothing" do
    first = join(fixture("checklist.saved.json"), fixture("bid.saved.json"))
    assert save(first) == {fixture("checklist.saved.json"), fixture("bid.saved.json")}
  end

  test "the repo's own checklist loads and saves unchanged" do
    text =
      "../../../bid_checklist.json"
      |> Path.expand(__DIR__)
      |> File.read!()
      |> String.replace("\r\n", "\n")

    assert {^text, bid} = text |> join() |> save()
    assert bid == Json.encode(Files.empty())
  end

  describe "a checklist task in a temporary box" do
    @checklist %{nodes: [%{uuid: "P"}, %{uuid: "t", group: "P"}], edges: []}

    test "keeps its permanent box in the checklist file" do
      bid = board([%{uuid: "T", projectSpecific: true}, %{uuid: "t", group: "T"}])
      assert task(join(@checklist, bid), "t").group == "T"

      {checklist, bid} = saved(@checklist, bid)
      assert %{"group" => "P"} = Enum.find(checklist["nodes"], &(&1["uuid"] == "t"))
      assert %{"group" => "T"} = Enum.find(bid["nodes"], &(&1["uuid"] == "t"))
    end

    test "goes back to its permanent box when the temporary one is missing" do
      bid = board([%{uuid: "t", group: "gone"}])
      assert task(join(@checklist, bid), "t").group == "P"
      assert {%{"nodes" => [_, %{"group" => "P"}]}, %{"nodes" => []}} = saved(@checklist, bid)
    end
  end

  test "a snooze wakes on its date" do
    bid = fn date -> board([%{uuid: "a", snoozeUntil: date}]) end
    checklist = board([%{uuid: "a"}])

    assert task(join(checklist, bid.("2026-12-17")), "a").snooze_until == "2026-12-17"
    assert task(join(checklist, bid.("2026-12-16")), "a").snooze_until == nil
  end

  test "a task the checklist has made a gate lets go of its snooze and ranks" do
    bid =
      board([
        %{uuid: "t", projectSpecific: true},
        %{uuid: "a", snoozeUntil: "2027-01-01", outrankedBy: ["t"]}
      ])

    assert %{gate: true, snooze_until: nil, outranked_by: []} =
             task(join(board([%{uuid: "a", gate: true}]), bid), "a")
  end

  test "refuses files that break a rule" do
    gate = %{uuid: "g", gate: true}
    template = %{uuid: "t", template: true}

    for {nodes, message} <- [
          {[1], "nodes[0] is not an object."},
          {[%{description: "x"}], "nodes[0] has no uuid."},
          {[%{uuid: "a"}, %{uuid: "a"}], "Duplicate uuid: a"},
          {[%{uuid: "a", width: 0}], "Task a has width 0 — it must be a positive integer."},
          {[Map.put(gate, :width, 2)], "Gate g can't carry a width."},
          {[Map.put(gate, :outrankedBy, [])], "Gate g can't carry a rank."},
          {[Map.put(template, :rank, "a")], "Template t can't carry a rank."},
          {[%{uuid: "a", outrankedBy: "b"}],
           ~s(Task a has outrankedBy "b" — it must be a list of uuids.)},
          {[Map.merge(template, %{gate: true, group: "a"})],
           "Template t can't carry gate, group."},
          {[template, %{uuid: "a", group: "t"}],
           "Task a sits inside template t — templates hold nothing."},
          {[%{uuid: "a", outrankedBy: ["b"]}, %{uuid: "b", outrankedBy: ["a"]}],
           "Task a is ranked above itself through a loop of ranks."}
        ] do
      assert_raise InvalidFileError, message, fn -> join(board(nodes)) end
    end

    # snoozes are only read from the bid
    assert_raise InvalidFileError, "Gate g can't be snoozed.", fn ->
      join(
        board([]),
        board([Map.merge(gate, %{projectSpecific: true, snoozeUntil: "2027-01-01"})])
      )
    end

    assert_raise InvalidFileError, "edges[0] is not an object.", fn -> join(board([], [1])) end
  end

  test "a rank loop running through a group is refused" do
    nodes = [
      %{uuid: "box", outrankedBy: ["x"]},
      %{uuid: "member", group: "box"},
      %{uuid: "x", outrankedBy: ["member"]}
    ]

    assert_raise InvalidFileError, ~r/loop of ranks/, fn -> join(board(nodes)) end
  end

  test "refuses text that isn't a board" do
    assert_raise InvalidFileError, ~r/^The file is not valid JSON: /, fn -> decode("{") end

    assert_raise InvalidFileError, "The file is not an object with nodes and edges.", fn ->
      decode("[]")
    end

    assert_raise InvalidFileError, "The file is missing an edges array.", fn ->
      decode(%{nodes: []})
    end
  end
end
