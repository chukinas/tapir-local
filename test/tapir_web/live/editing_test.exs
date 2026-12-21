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

  defp bid(storage), do: Tapir.BidFile.read(storage, "Bid")

  defp click(view, selector), do: view |> element(selector) |> render_click()

  # The width task b opens with, read afresh from the saved bid.
  defp saved_width(conn) do
    {:ok, view, _html} = live(conn, ~p"/bids/Bid")
    click(view, "#node-b")

    view
    |> element("#set-width input[name=width]")
    |> render()
    |> then(&Regex.run(~r/value="(\d+)"/, &1))
    |> List.last()
  end

  defp set_text(view, field, value) do
    uuid =
      view |> element("#details") |> render() |> then(&Regex.run(~r/data-uuid="([^"]+)"/, &1))

    view
    |> element("#details [data-field=#{field}]")
    |> render_hook("set_text", %{uuid: List.last(uuid), field: field, value: value})
  end

  test "links keep their ends as keys, and what leaves the board fades out", %{view: view} do
    assert has_element?(view, ~s([data-link="|b|c"][phx-remove]))
    assert has_element?(view, "#node-c[phx-remove]")
    assert has_element?(view, "#node-box[phx-remove]")
    assert has_element?(view, "#node-box-header[phx-remove]")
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

  test "the link bar holds back a tag that would make a loop", %{view: view} do
    click(view, "#node-b")
    click(view, "#add-dependent")
    click(view, "#node-a")

    click(view, "#add-prerequisite")
    view |> element("#link-search") |> render_change(%{query: "spec"})
    refute has_element?(view, "#tag-hit-0")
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

    assert bid(storage)["nodes"] == [
             %{"uuid" => "b", "detailsChecked" => [%{"id" => "4wasue", "text" => "vendors"}]}
           ]
  end

  test "the Task Card pops up centred on the screen as the + button drops, and back",
       %{view: view} do
    assert has_element?(view, "#add-task[phx-mounted][phx-remove*='scale-50']")
    click(view, "#node-b")
    assert has_element?(view, "#task-card.left-1\\/2[phx-mounted*='scale-60']")
    assert has_element?(view, "#task-card[phx-remove*='translate-y-full']")
    refute has_element?(view, "#task-card[class*='400px']")
  end

  test "the selected task's outline and glow keep their size at any zoom", %{view: view} do
    refute has_element?(view, "#node-b[class*='--unzoom']")
    click(view, "#node-b")
    assert has_element?(view, "#node-b[class*='outline-[length:calc(3px*var(--unzoom']")
    assert has_element?(view, "#node-b[class*='shadow-[0_0_calc(18px*var(--unzoom']")
    refute has_element?(view, "#node-c[class*='--unzoom']")

    click(view, "#node-box")
    assert has_element?(view, "#node-box[class*='stroke-width:calc(3px*var(--unzoom']")
    refute has_element?(view, "#node-b[class*='--unzoom']")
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

  test "the width saves a moment after each change, without leaving the box",
       %{conn: conn, view: view} do
    click(view, "#node-b")
    assert has_element?(view, "#set-width input[phx-debounce='300']")

    view |> element("#set-width") |> render_change(%{width: "2"})
    assert saved_width(conn) == "2"
    view |> element("#set-width") |> render_change(%{width: "3"})
    assert saved_width(conn) == "3"
  end

  test "an emptied width box waits for a number, and goes back if left empty",
       %{conn: conn, view: view} do
    click(view, "#node-b")
    view |> element("#set-width") |> render_change(%{width: "2"})
    input = "#set-width input[name=width]"

    id =
      view |> element(input) |> render() |> then(&Regex.run(~r/id="([^"]+)"/, &1)) |> List.last()

    view |> element("#set-width") |> render_change(%{width: ""})
    assert has_element?(view, "##{id}")
    assert saved_width(conn) == "2"

    view |> element(input) |> render_blur(%{value: ""})
    refute has_element?(view, "##{id}")
    assert has_element?(view, input <> "[value='2']")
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

  describe "temporary groups" do
    defp events(storage), do: storage |> Tapir.BidFile.events("Bid") |> tl()

    defp park(view, uuid, group) do
      click(view, "#node-#{uuid}")
      click(view, "#temporary-group")
      click(view, "#temporary-group")
      view |> element("#new-group") |> render_submit(%{group: group})
    end

    # Elements go by the group's name in Base64.
    defp box(name), do: "#temporary-group-" <> Base.url_encode64(name, padding: false)

    test "parks a task and takes it back out", %{view: view, storage: storage} do
      park(view, "b", " Waiting  on GC ")
      assert has_element?(view, box("Waiting on GC"))
      refute has_element?(view, "#temporary-group-list")
      assert has_element?(view, "#temporary-group[aria-pressed=true][title*='Waiting on GC']")

      click(view, "#node-c")
      click(view, "#temporary-group")
      click(view, "#park-0")
      click(view, "#temporary-group")
      assert has_element?(view, "#park-0[aria-pressed=true]", "Waiting on GC")
      click(view, "#park-0")

      assert events(storage) == [
               %{"event" => "parked-in", "task" => "b", "group" => "Waiting on GC"},
               %{"event" => "parked-in", "task" => "c", "group" => "Waiting on GC"},
               %{"event" => "unparked", "task" => "c"}
             ]
    end

    test "the button steps through the list, the field and back", %{view: view} do
      click(view, "#node-b")
      click(view, "#temporary-group")
      assert has_element?(view, "#temporary-group-list")
      refute has_element?(view, "#new-group")
      click(view, "#temporary-group")
      view |> element("#new-group") |> render_submit(%{group: "  "})
      assert has_element?(view, "#new-group")
      click(view, "#temporary-group")
      refute has_element?(view, "#temporary-group-list")

      click(view, "#temporary-group")
      render_hook(view, "escape")
      refute has_element?(view, "#temporary-group-list")
      assert has_element?(view, "#details")
    end

    test "boxes and gates can't be parked", %{view: view} do
      click(view, "#node-box")
      refute has_element?(view, "#temporary-group")
      click(view, "#node-c")
      click(view, "#type-gate")
      refute has_element?(view, "#temporary-group")
    end

    test "adds a task to a group, for this job alone", %{view: view, storage: storage} do
      park(view, "b", "Review")
      click(view, "#permanent-mode")
      click(view, box("Review") <> "-add")
      assert has_element?(view, "#details [data-fresh]")

      assert %{"event" => "added", "fields" => fields} = List.last(events(storage))
      assert %{"tempGroup" => "Review", "projectSpecific" => true} = fields

      render_hook(view, "escape")
      refute has_element?(view, "#details")
      assert %{"event" => "deleted"} = List.last(events(storage))
    end

    test "renames a group, moves it and opens its tasks", %{view: view, storage: storage} do
      park(view, "b", "Review")
      click(view, box("Review") <> "-header")
      refute has_element?(view, "#details")
      click(view, "#column-next")
      assert has_element?(view, "#column-next[aria-pressed=true]")

      rename = %{uuid: "Review", field: "group-name", value: "Hold"}
      view |> element("#group-panel [data-field=group-name]") |> render_hook("set_text", rename)
      assert has_element?(view, "#group-panel [data-saved=Hold]")
      assert has_element?(view, "#column-next[aria-pressed=true]")
      assert bid(storage)["tempGroupColumns"] == %{"Hold" => "next"}

      click(view, "#column-auto")
      refute bid(storage)["tempGroupColumns"]

      click(view, "#group-task-b")
      refute has_element?(view, "#group-panel")
      assert has_element?(view, "#details #description-b")
    end

    test "the panel goes with the group", %{view: view} do
      park(view, "b", "Review")
      click(view, box("Review") <> "-header")
      assert has_element?(view, "#group-panel")
      click(view, "#undo")
      refute has_element?(view, "#group-panel")
      refute has_element?(view, box("Review"))
    end
  end

  describe "renaming the bid" do
    defp rename(view, name) do
      click(view, "#bid-name")
      view |> element("#rename-bid") |> render_submit(%{name: name})
    end

    test "renames the file, and the address follows", %{view: view, storage: storage} do
      click(view, "#node-b")
      click(view, "#details-done")
      rename(view, " Bid two ")
      assert_patch(view, "/bids/Bid%20two")
      assert has_element?(view, "#bid-name", "Bid two")
      refute File.exists?(Tapir.BidFile.path(storage, "Bid"))
      assert %{"event" => "completed"} = List.last(Tapir.BidFile.events(storage, "Bid two"))

      # edits go on to the new file
      click(view, "#node-c")
      click(view, "#details-done")

      assert %{"event" => "completed", "task" => "c"} =
               List.last(Tapir.BidFile.events(storage, "Bid two"))
    end

    test "a taken or bad name leaves the box open", %{view: view, storage: storage} do
      {:ok, _} = Tapir.Board.new_from_scratch("Other", storage)
      rename(view, "other")
      assert render(view) =~ "There is already a bid with that name."
      assert has_element?(view, "#rename-bid")
      view |> element("#rename-bid") |> render_submit(%{name: "a/b"})
      assert has_element?(view, "#rename-bid")

      render_hook(view, "escape")
      refute has_element?(view, "#rename-bid")
      assert File.exists?(Tapir.BidFile.path(storage, "Bid"))
    end

    test "the same name, or other capitals", %{view: view, storage: storage} do
      rename(view, "Bid")
      refute has_element?(view, "#rename-bid")
      rename(view, "BID")
      assert_patch(view, "/bids/BID")

      assert Path.wildcard(Path.join(storage.bids_directory, "*")) |> Enum.map(&Path.basename/1) ==
               ["BID.jsonl"]
    end

    test "refused when the file changed outside the page", %{view: view, storage: storage} do
      File.write!(Tapir.BidFile.path(storage, "Bid"), ~s({"event":"completed","task":"c"}\n), [
        :append
      ])

      rename(view, "Moved")
      assert render(view) =~ "Not renamed."
      assert File.exists?(Tapir.BidFile.path(storage, "Bid"))
    end
  end

  describe "drag to regroup" do
    defp drop(view, uuid, box), do: render_hook(view, "drop_in_group", %{uuid: uuid, box: box})

    test "a card dropped on a box goes in it, and one step undoes it", %{view: view} do
      drop(view, "b", "box")
      assert has_element?(view, "#node-b[data-box=box]")
      click(view, "#undo")
      refute has_element?(view, "#node-b[data-box]")
    end

    test "a card dropped on empty board leaves its box", %{view: view} do
      drop(view, "a", nil)
      refute has_element?(view, "#node-a[data-box]")
    end

    test "a card dropped on a temporary group goes in it", %{view: view} do
      park(view, "c", "Hold")
      drop(view, "b", "temporary-group:Hold")
      assert has_element?(view, "#node-b[data-box='temporary-group:Hold']")
    end

    test "out of a temporary group, a card goes back to its usual box", %{view: view} do
      park(view, "a", "Hold")
      assert has_element?(view, "#node-a[data-box='temporary-group:Hold']")
      drop(view, "a", nil)
      assert has_element?(view, "#node-a[data-box=box]")
    end

    test "from a temporary group straight into a box", %{view: view} do
      park(view, "b", "Hold")
      drop(view, "b", "box")
      assert has_element?(view, "#node-b[data-box=box]")
      click(view, "#undo")
      assert has_element?(view, "#node-b[data-box='temporary-group:Hold']")
    end

    test "cards can't be dragged while picking", %{view: view} do
      assert has_element?(view, "#board[data-drag=true]")
      click(view, "#node-c")
      click(view, "#add-prerequisite")
      assert has_element?(view, "#board[data-drag=false]")
    end
  end
end
