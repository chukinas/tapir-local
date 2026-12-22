defmodule Tapir.Board.LayoutTest do
  use ExUnit.Case, async: true

  alias Tapir.Board.{Document, Json, Layout, View}

  defp layout(json, options \\ []) do
    {:ok, json} = json |> Jason.encode!() |> Json.decode()
    json |> Document.load!(today: ~D[2026-12-16]) |> View.new(options) |> Layout.new()
  end

  defp node(layout, id), do: Enum.find(layout.nodes, &(&1.id == id))
  defp shown(layout), do: layout.nodes |> Enum.map(& &1.id) |> Enum.sort()

  # Boards laid out by the JavaScript app, with the same character widths.
  @boards "../../support/fixtures/board/layouts.json"
          |> Path.expand(__DIR__)
          |> File.read!()
          |> Jason.decode!()

  for {%{"doc" => board, "options" => options, "expected" => expected}, index} <-
        Enum.with_index(@boards) do
    @board board
    @options [hide_done: options["hide_done"], hide_snoozed: options["hide_snoozed"]]
    @expected expected

    test "lays out board #{index} as the JavaScript app does" do
      layout = layout(@board, @options)
      round = &Float.round(&1 / 1, 1)

      assert Map.new(layout.nodes, &{&1.id, Enum.map([&1.x, &1.y, &1.w, &1.h], round)}) ==
               Map.new(@expected["nodes"], fn node ->
                 {node["id"], Enum.map(~w(x y w h), &round.(node[&1]))}
               end)

      assert Enum.map(layout.links, &[&1.from, &1.to, &1.loop]) == @expected["links"]

      assert Enum.map(layout.nodes, & &1.text.title) ==
               Enum.map(@expected["nodes"], & &1["title"])
    end
  end

  test "finished work leaves the board, and a gate clears behind it" do
    board = %{
      nodes: [
        %{uuid: "a", done: true},
        %{uuid: "gate", gate: true},
        %{uuid: "b"},
        %{uuid: "spent", gate: true},
        %{uuid: "c", done: true}
      ],
      edges: [
        %{from: "a", to: "gate"},
        %{from: "gate", to: "b"},
        %{from: "a", to: "spent"},
        %{from: "spent", to: "c"}
      ]
    }

    layout = layout(board)
    assert shown(layout) == ["b", "gate"]
    assert node(layout, "gate").cleared
    assert board |> layout(hide_done: false) |> shown() == ["a", "b", "c", "gate", "spent"]
  end

  test "with everything finished, all of it shows and there is no band" do
    layout = layout(%{nodes: [%{uuid: "a", done: true}, %{uuid: "b", done: true}], edges: []})
    assert shown(layout) == ["a", "b"]
    assert layout.band == nil
  end

  test "ranks in the file leave a crowded column as its links put it" do
    nodes = [%{uuid: "a"}, %{uuid: "b", outrankedBy: ["a"]}, %{uuid: "c"}, %{uuid: "d"}]
    layout = layout(%{nodes: nodes, edges: []})
    assert Enum.map(~w(a b c d), &node(layout, &1).layer) == [0, 0, 0, 0]
  end

  test "a loop is marked and the rest still lays out" do
    edges = [%{from: "a", to: "b"}, %{from: "b", to: "a"}, %{from: "b", to: "c"}]
    layout = layout(%{nodes: [%{uuid: "a"}, %{uuid: "b"}, %{uuid: "c"}], edges: edges})
    assert layout.loop?
    assert Enum.map(layout.links, & &1.loop) == [true, true, false]
    assert Enum.map(~w(a b c), &node(layout, &1).layer) == [0, 1, 2]
  end

  test "an empty board has nothing to draw" do
    assert layout(%{nodes: [], edges: []}) == %Layout{}
  end
end
