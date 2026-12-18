defmodule Tapir.Board.TunnelVisionTest do
  use ExUnit.Case, async: true

  alias Tapir.Board.{Document, Json, Layout, TunnelVision, View}

  defp document(nodes, edges \\ []) do
    %{nodes: nodes, edges: edges}
    |> Jason.encode!()
    |> Json.decode()
    |> elem(1)
    |> Document.load!()
  end

  defp tasks(uuids, done) do
    document(for uuid <- uuids, do: %{uuid: uuid, description: uuid, done: uuid in done})
  end

  test "picks up to three tasks, never a gate or a box" do
    document =
      document([
        %{uuid: "a"},
        %{uuid: "gate", gate: true},
        %{uuid: "box"},
        %{uuid: "in", group: "box"}
      ])

    assert TunnelVision.pickable?(document, "a")
    assert TunnelVision.pickable?(document, "in")
    refute TunnelVision.pickable?(document, "gate")
    refute TunnelVision.pickable?(document, "box")
    refute TunnelVision.pickable?(document, "gone")

    assert TunnelVision.toggle(~w(a b c), "d") == ~w(a b c)
    assert TunnelVision.toggle(~w(a b), "a") == ~w(b)
    assert TunnelVision.put_first(~w(a b c), "d") == ~w(d a b)
    assert TunnelVision.put_first(~w(a b c), "c") == ~w(c a b)
  end

  test "completed tasks sit below the open ones, and cards move among their own kind" do
    document = tasks(~w(a b c d), ~w(b))
    pick = ~w(a b c)
    assert Enum.map(TunnelVision.stacked(document, pick), & &1.uuid) == ~w(a c b)

    # ticked: below every completed one; unticked: just above them
    assert TunnelVision.after_done(tasks(~w(a b c), ~w(b c)), ~w(a b c), "c", true) == ~w(a b c)
    assert TunnelVision.after_done(tasks(~w(a b c), ~w(b)), ~w(c a b), "c", false) == ~w(a c b)

    assert TunnelVision.move(document, pick, "c", -1) == ~w(c a b)
    refute TunnelVision.can_move?(document, pick, "c", 1)
    refute TunnelVision.can_move?(document, pick, "a", -1)
    refute TunnelVision.can_move?(document, pick, "b", -1)
  end

  test "the scratchpad's task is temporary and named for when it was saved" do
    task = TunnelVision.scratchpad_task("- [ ] call GC", ~N[2026-10-08 14:32:59])

    assert %{description: "Scratchpad 2026-10-08 14:32", notes: "- [ ] call GC", temporary: true} =
             task
  end

  test "a box alone keeps its tasks' order, with empty columns closed up" do
    document =
      document(
        [
          %{uuid: "x", description: "x"},
          %{uuid: "y", description: "y"},
          %{uuid: "box", description: "Box"},
          %{uuid: "first", description: "first", group: "box"},
          %{uuid: "late", description: "late", group: "box"},
          %{uuid: "level", description: "level", group: "box"}
        ],
        [
          %{from: "x", to: "y"},
          %{from: "y", to: "late"},
          %{from: "x", to: "level"},
          %{from: "y", to: "level"}
        ]
      )

    view = View.new(document)
    whole = Layout.new(view)
    layer = &Enum.find(&1.nodes, fn node -> node.id == &2 end).layer
    assert {layer.(whole, "first"), layer.(whole, "late")} == {0, 2}

    group = TunnelVision.group_layout(view, whole, "box")
    assert group.nodes |> Enum.map(& &1.id) |> Enum.sort() == ~w(box first late level)
    assert {layer.(group, "first"), layer.(group, "late"), layer.(group, "level")} == {0, 1, 1}
    # the band's column is the box's first: its own
    assert group.band
    assert TunnelVision.group_layout(view, whole, "x") == nil
  end
end
