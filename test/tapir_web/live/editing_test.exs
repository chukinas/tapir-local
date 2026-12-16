defmodule TapirWeb.EditingTest do
  # Uses the configured test paths, so not async.
  use TapirWeb.ConnCase

  import Phoenix.LiveViewTest

  alias Tapir.Board
  alias Tapir.Board.Storage

  setup %{conn: conn} do
    storage = Storage.default()
    directory = Path.dirname(storage.checklist_path)
    File.rm_rf!(directory)
    File.mkdir_p!(directory)
    on_exit(fn -> File.rm_rf!(directory) end)

    nodes = [
      %{uuid: "box", description: "Review"},
      %{uuid: "a", description: "Read specs", group: "box", tags: ["specs"]},
      %{uuid: "b", description: "Send RFQ", details: "- [ ] vendors"},
      %{uuid: "c", description: "Submit"}
    ]

    edges = [%{from: "b", to: "c"}]
    File.write!(storage.checklist_path, Jason.encode!(%{nodes: nodes, edges: edges}))
    {:ok, _} = Board.new_from_checklist("Bid")
    {:ok, view, _html} = live(conn, ~p"/bids/Bid")
    %{storage: storage, view: view}
  end

  defp checklist(storage), do: storage.checklist_path |> File.read!() |> Jason.decode!()

  defp bid(storage) do
    storage.bids_directory |> Path.join("Bid.json") |> File.read!() |> Jason.decode!()
  end

  defp click(view, selector), do: view |> element(selector) |> render_click()

  defp set_text(view, field, value) do
    uuid =
      view |> element("#details") |> render() |> then(&Regex.run(~r/data-uuid="([^"]+)"/, &1))

    view
    |> element("#details [data-field=#{field}]")
    |> render_hook("set_text", %{uuid: List.last(uuid), field: field, value: value})
  end

  test "adds a task to this job and names it", %{view: view, storage: storage} do
    before = checklist(storage)
    click(view, "#add-task")
    assert has_element?(view, "#details [data-field=description][data-fresh]")
    set_text(view, "description", "Call the GC")

    assert [%{"description" => "Call the GC", "projectSpecific" => true}] = bid(storage)["nodes"]
    assert checklist(storage) == before
  end

  test "Escape takes a task just added away again", %{view: view, storage: storage} do
    click(view, "#add-task")
    render_hook(view, "escape")
    assert bid(storage)["nodes"] == []
    refute has_element?(view, "#details")
    assert has_element?(view, "#undo[disabled]")
  end

  test "permanent mode adds to the checklist", %{view: view, storage: storage} do
    click(view, "#permanent-mode")
    assert has_element?(view, "#permanent-frame")
    click(view, "#add-task")
    assert List.last(checklist(storage)["nodes"])["description"] == "New task"
    assert bid(storage)["nodes"] == []
  end

  test "links by clicking the board, and refuses a loop", %{view: view, storage: storage} do
    click(view, "#node-b")
    click(view, "#add-dependent")
    click(view, "#node-a")
    assert bid(storage)["edges"] == [%{"from" => "b", "to" => "a", "temp" => true}]
    assert has_element?(view, "#details #links-out", "Read specs")

    click(view, "#add-prerequisite")
    assert has_element?(view, "#node-c[title*=loop]")
    assert click(view, "#node-c") =~ "would make a loop"
  end

  test "names a new task, or picks a tag, from the link bar", %{view: view, storage: storage} do
    click(view, "#node-c")
    click(view, "#add-prerequisite")
    view |> element("#link-search") |> render_change(%{query: "spec"})
    assert has_element?(view, "#hit-a", "in Review")
    click(view, "#tag-hit-0")
    assert bid(storage)["edges"] == [%{"fromTag" => "specs", "to" => "c", "temp" => true}]

    click(view, "#add-prerequisite")
    view |> element("#link-search") |> render_submit(%{query: "Get addenda"})
    assert has_element?(view, "#details #links-out", "Submit")
    assert [%{"description" => "Get addenda"}] = bid(storage)["nodes"]
  end

  test "deletes on the second click, and undoes it", %{view: view, storage: storage} do
    before = checklist(storage)
    click(view, "#node-b")
    click(view, "#delete-task")
    assert has_element?(view, "#delete-summary", "for every bid")
    assert checklist(storage) == before

    click(view, "#delete-task")
    refute has_element?(view, "#node-b")
    assert checklist(storage)["edges"] == []

    click(view, "#undo")
    assert has_element?(view, "#node-b")
    assert checklist(storage) == before
  end

  test "makes a box around a task", %{view: view} do
    click(view, "#node-c")
    click(view, "#pick-box")
    view |> element("#link-search") |> render_submit(%{query: "Closing"})
    assert has_element?(view, "#details", "holds 1 task")

    view |> element("#add-inside") |> render_submit(%{name: "Sign bid form"})
    assert has_element?(view, "#details", "holds 2 tasks")
  end

  test "edits a link", %{view: view, storage: storage} do
    click(view, "[phx-click=select_link][phx-value-from=b]")
    click(view, "#link-temporary")
    assert [%{"temp" => true}] = bid(storage)["edges"]
    click(view, "#delete-link")
    refute has_element?(view, "#link-card")
    assert bid(storage)["edges"] == []
  end

  test "ticks a checklist item on its card", %{view: view, storage: storage} do
    click(view, "#node-b [phx-click=toggle_item]")
    assert bid(storage)["nodes"] == [%{"uuid" => "b", "detailsChecked" => ["vendors"]}]
  end

  test "ticking the selected task off the board closes its details", %{view: view} do
    click(view, "#node-b")
    click(view, "#tick-b")
    refute has_element?(view, "#details")

    click(view, "#node-c")
    click(view, "#details-done")
    assert has_element?(view, "#details #not-drawn")
    click(view, "#not-drawn button")
    assert has_element?(view, "#node-c")
  end

  test "keeps the width when a new one is refused", %{view: view} do
    click(view, "#node-b")
    view |> element("#set-width") |> render_change(%{width: "0"})
    assert has_element?(view, "#set-width input[name=width][value='1']")
    view |> element("#set-width") |> render_change(%{width: "2"})
    assert has_element?(view, "#set-width input[name=width][value='2']")
  end

  test "searches the board and steps through what it finds", %{view: view} do
    click(view, "#open-search")
    view |> element("#board-search") |> render_change(%{search: "s"})
    assert has_element?(view, "#search-count", "3 found")
    view |> element("#board-search") |> render_change(%{search: "VENDORS"})
    assert has_element?(view, "#search-count", "1 found")
    assert has_element?(view, "#node-b mark", "vendors")
    refute has_element?(view, "#node-c mark")

    view |> element("#search-query") |> render_hook("step_search", %{direction: 1, search: "s"})
    assert has_element?(view, "#search-count", "1 of 3")
    assert_push_event(view, "centre", %{uuid: _})

    click(view, "#previous-hit")
    assert has_element?(view, "#search-count", "3 of 3")

    view |> element("#board-search") |> render_change(%{search: "nowhere"})
    assert has_element?(view, "#search-count", "none")
    assert has_element?(view, "#next-hit[disabled]")
  end

  test "Escape closes the details before the search", %{view: view} do
    click(view, "#open-search")
    view |> element("#board-search") |> render_change(%{search: "submit"})
    click(view, "#node-c")
    render_hook(view, "escape")
    refute has_element?(view, "#details")
    assert has_element?(view, "#search-card")
    render_hook(view, "escape")
    refute has_element?(view, "#search-card")
    refute has_element?(view, "mark")
  end

  test "marks text safely", %{view: view} do
    click(view, "#node-c")
    set_text(view, "notes", "<b>bold</b> & more")
    click(view, "#open-search")
    view |> element("#board-search") |> render_change(%{search: "<b>"})
    assert has_element?(view, "#node-c mark", "<b>")
    refute has_element?(view, "#node-c b")
  end

  describe "snoozing" do
    setup do
      Application.put_env(:tapir, :today, ~D[2026-12-30])
      on_exit(fn -> Application.delete_env(:tapir, :today) end)
    end

    defp snooze(view, uuid, days) do
      click(view, "#node-#{uuid}")
      click(view, "#open-snooze")
      view |> element("#snooze-form") |> render_submit(%{days: days})
    end

    test "takes a task off the board until its date", %{view: view, storage: storage} do
      snooze(view, "b", "3")
      refute has_element?(view, "#node-b")
      refute has_element?(view, "#details")
      assert bid(storage)["nodes"] == [%{"uuid" => "b", "snoozeUntil" => "2027-01-02"}]

      click(view, "#undo")
      assert has_element?(view, "#node-b")
      assert bid(storage)["nodes"] == []
    end

    test "wakes a task on the click", %{view: view, storage: storage} do
      snooze(view, "b", "1")
      click(view, "#toggle-snoozed")
      click(view, "#node-b")
      assert has_element?(view, "#open-snooze[aria-pressed=true]", "Snoozed")
      click(view, "#open-snooze")
      assert has_element?(view, "#snoozed-until", "Thu 31 Dec")
      click(view, "#end-snooze")
      refute has_element?(view, "#snooze-row")
      assert bid(storage)["nodes"] == []
    end

    test "takes a box's tasks with it", %{view: view} do
      click(view, "#node-box")
      click(view, "#open-snooze")
      view |> element("#snooze-form") |> render_submit(%{days: "2"})
      refute has_element?(view, "#node-a")
    end

    test "refuses a count that isn't a number of days", %{view: view, storage: storage} do
      for days <- ["0", "-1", "1.5", "", "soon"], do: snooze_count_refused(view, days)
      assert bid(storage)["nodes"] == []
    end

    defp snooze_count_refused(view, days) do
      unless has_element?(view, "#snooze-row") do
        click(view, "#node-b")
        click(view, "#open-snooze")
      end

      view |> element("#snooze-form") |> render_submit(%{days: days})
      assert has_element?(view, "#snooze-row")
    end

    test "Escape brings the buttons back first", %{view: view} do
      click(view, "#node-b")
      click(view, "#open-snooze")
      refute has_element?(view, "#delete-task")
      render_hook(view, "escape")
      assert has_element?(view, "#delete-task")
      render_hook(view, "escape")
      refute has_element?(view, "#details")
    end

    test "gates can't be snoozed", %{view: view} do
      click(view, "#node-c")
      click(view, "#type-gate")
      refute has_element?(view, "#open-snooze")
    end

    test "midnight brings tasks back, and Undo can't send them away", %{view: view} do
      snooze(view, "b", "1")
      click(view, "#node-c")
      click(view, "#temporary")

      send(view.pid, :wake)
      refute has_element?(view, "#node-b")

      Application.put_env(:tapir, :today, ~D[2026-12-31])
      send(view.pid, :wake)
      assert has_element?(view, "#node-b")
      assert render(view) =~ "1 snoozed task woke up."

      click(view, "#undo")
      assert has_element?(view, "#node-b")
    end
  end
end
