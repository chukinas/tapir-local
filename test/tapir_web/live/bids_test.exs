defmodule TapirWeb.BidsTest do
  # Uses the configured test paths, so not async.
  use TapirWeb.ConnCase

  import Phoenix.LiveViewTest

  alias Tapir.Board
  alias Tapir.Board.Storage

  setup do
    storage = Storage.default()
    directory = Path.dirname(storage.checklist_path)
    File.rm_rf!(directory)
    File.mkdir_p!(directory)
    on_exit(fn -> File.rm_rf!(directory) end)

    nodes = [
      %{uuid: "box", description: "Review"},
      %{uuid: "a", description: "Read specs", group: "box"},
      %{uuid: "b", description: "Send RFQ"}
    ]

    File.write!(storage.checklist_path, Jason.encode!(%{nodes: nodes, edges: []}))
    %{storage: storage}
  end

  defp start(view, name, start_from) do
    view |> element("#new-bid") |> render_submit(%{name: name, start_from: start_from})
  end

  defp bid(storage, name) do
    storage.bids_directory |> Path.join(name <> ".json") |> File.read!() |> Jason.decode!()
  end

  test "starts a bid from the checklist and lists it", %{conn: conn} do
    {:ok, view, _html} = live(conn, ~p"/")
    assert has_element?(view, "#no-bids")

    start(view, " B26-0001 #2 Navy Yard ", "checklist")
    assert_redirect(view, "/bids/B26-0001%20%232%20Navy%20Yard")

    {:ok, home, _html} = live(conn, ~p"/")
    assert has_element?(home, "#bids a", "B26-0001 #2 Navy Yard")

    {:ok, page, _html} = live(conn, ~p"/bids/#{"B26-0001 #2 Navy Yard"}/list")
    assert has_element?(page, "#box-box", "Read specs")
    assert has_element?(page, "#ungrouped", "Send RFQ")
  end

  test "starts a bid from scratch", %{conn: conn, storage: storage} do
    {:ok, view, _html} = live(conn, ~p"/")
    start(view, "Scratch", "scratch")
    assert_redirect(view, ~p"/bids/Scratch")
    assert bid(storage, "Scratch")["fromScratch"]

    {:ok, page, _html} = live(conn, ~p"/bids/Scratch")
    assert has_element?(page, "#no-tasks")
  end

  test "says why a name can't be used", %{conn: conn} do
    {:ok, _} = Board.new_from_scratch("Taken")
    {:ok, view, _html} = live(conn, ~p"/")

    assert start(view, "", "checklist") =~ "Type a name"
    assert start(view, "a/b", "checklist") =~ "can&#39;t be used"
    assert start(view, "taken", "scratch") =~ "already a bid"
  end

  test "ticking a task saves it", %{conn: conn, storage: storage} do
    {:ok, _} = Board.new_from_checklist("Bid")
    {:ok, view, _html} = live(conn, ~p"/bids/Bid/list")
    assert has_element?(view, "#progress", "0 of 2 done")

    view |> element("#tick-a") |> render_click()
    assert has_element?(view, "#tick-a[aria-checked=true]")
    assert has_element?(view, "#tick-box[aria-checked=true][disabled]")
    assert has_element?(view, "#progress", "1 of 2 done")
    assert bid(storage, "Bid")["nodes"] == [%{"uuid" => "a", "done" => true}]

    view |> element("#tick-a") |> render_click()
    assert has_element?(view, "#tick-a[aria-checked=false]")
    assert bid(storage, "Bid")["nodes"] == []
  end

  test "two pages on one bid keep each other's ticks", %{conn: conn, storage: storage} do
    {:ok, _} = Board.new_from_checklist("Bid")
    {:ok, first, _html} = live(conn, ~p"/bids/Bid/list")
    {:ok, second, _html} = live(conn, ~p"/bids/Bid/list")

    first |> element("#tick-a") |> render_click()
    second |> element("#tick-b") |> render_click()

    assert has_element?(second, "#tick-a[aria-checked=true]")
    assert Enum.map(bid(storage, "Bid")["nodes"], & &1["uuid"]) == ["a", "b"]
  end

  test "a failed save leaves the task open", %{conn: conn, storage: storage} do
    {:ok, _} = Board.new_from_checklist("Bid")
    {:ok, view, _html} = live(conn, ~p"/bids/Bid/list")
    File.rm!(Path.join(storage.bids_directory, "Bid.json"))

    assert view |> element("#tick-a") |> render_click() =~ "moved or deleted"
    assert has_element?(view, "#tick-a[aria-checked=false]")
  end

  test "a bid that can't be opened goes back home", %{conn: conn} do
    assert {:error, {:live_redirect, %{to: "/", flash: %{"error" => message}}}} =
             live(conn, ~p"/bids/Missing")

    assert message =~ "Couldn't open Missing."
  end

  test "ticking a snoozed task ends its snooze", %{conn: conn, storage: storage} do
    {:ok, _} = Board.new_from_checklist("Bid")

    File.write!(
      Path.join(storage.bids_directory, "Bid.json"),
      Jason.encode!(%{nodes: [%{uuid: "b", snoozeUntil: "2099-01-01"}], edges: []})
    )

    {:ok, view, _html} = live(conn, ~p"/bids/Bid/list")
    assert has_element?(view, "#tick-b", "Snoozed until 2099-01-01")
    view |> element("#tick-b") |> render_click()
    assert bid(storage, "Bid")["nodes"] == [%{"uuid" => "b", "done" => true}]
  end

  test "the board hides a finished task until asked to show it", %{conn: conn, storage: storage} do
    {:ok, _} = Board.new_from_checklist("Bid")
    {:ok, view, _html} = live(conn, ~p"/bids/Bid")
    assert has_element?(view, "#next-up-band")
    assert has_element?(view, "#node-box-header", "Review")
    refute has_element?(view, "#toggle-done")

    view |> element("#tick-a") |> render_click()
    refute has_element?(view, "#node-a")
    refute has_element?(view, "#node-box")
    assert has_element?(view, "#progress", "1 of 2 done")
    assert bid(storage, "Bid")["nodes"] == [%{"uuid" => "a", "done" => true}]

    view |> element("#toggle-done", "Completed tasks hidden") |> render_click()
    assert has_element?(view, "#node-a #tick-a[aria-checked=true]")
    assert has_element?(view, "#tick-box[aria-checked=true]:not([phx-click])")
  end

  test "switches between the board and the list", %{conn: conn} do
    {:ok, _} = Board.new_from_checklist("Bid")
    {:ok, view, _html} = live(conn, ~p"/bids/Bid")
    view |> element("#switch-view", "List") |> render_click()
    assert_patch(view, ~p"/bids/Bid/list")
    refute has_element?(view, "#board")
    view |> element("#switch-view", "Board") |> render_click()
    assert has_element?(view, "#board #node-b", "Send RFQ")
  end
end
