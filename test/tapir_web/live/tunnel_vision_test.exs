defmodule TapirWeb.TunnelVisionTest do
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
      %{uuid: "a", description: "Read specs", group: "box"},
      %{uuid: "a2", description: "Mark up", group: "box"},
      %{uuid: "b", description: "Send RFQ", details: "- [ ] vendors"},
      %{uuid: "c", description: "Price"},
      %{uuid: "d", description: "Submit"},
      %{uuid: "gate", description: "Ready", gate: true}
    ]

    edges = [%{from: "b", to: "c"}, %{from: "c", to: "gate"}, %{from: "gate", to: "d"}]
    File.write!(storage.checklist_path, Jason.encode!(%{nodes: nodes, edges: edges}))
    {:ok, _} = Board.new_from_checklist("Bid")
    {:ok, view, _html} = live(conn, ~p"/bids/Bid")
    %{storage: storage, view: view, conn: conn}
  end

  defp click(view, selector), do: view |> element(selector) |> render_click()

  defp screen_order(view) do
    html = view |> element("#tunnel-vision-list") |> render()
    ~r/id="tunnel-vision-task-([^"]+)"/ |> Regex.scan(html) |> Enum.map(&List.last/1)
  end

  defp remembered(view) do
    assert_push_event(view, "tunnel_vision_remember", %{value: value})
    value
  end

  defp events(storage), do: storage |> Tapir.BidFile.events("Bid") |> tl()

  describe "picking" do
    test "numbers the picked tasks, and Start! opens the screen on them", %{view: view} do
      click(view, "#tunnel-vision-button")
      assert has_element?(view, "#tunnel-vision-start[disabled]")
      click(view, "#node-c")
      click(view, "#node-b")
      assert has_element?(view, "#tunnel-vision-pick-c", "1")
      assert has_element?(view, "#tunnel-vision-pick-b", "2")
      refute has_element?(view, "#details")

      # a gate and a box can't be picked; a picked one comes back out
      click(view, "#node-box")
      click(view, "#node-gate")
      click(view, "#node-c")
      assert has_element?(view, "#tunnel-vision-pick-b", "1")
      click(view, "#node-c")

      click(view, "#tunnel-vision-start")
      assert screen_order(view) == ~w(b c)
      assert has_element?(view, "#tunnel-vision-details-b")
      refute has_element?(view, "#tunnel-vision-details-c")
      refute has_element?(view, "#tunnel-vision-start")
    end

    test "a third task opens the screen", %{view: view} do
      click(view, "#tunnel-vision-button")
      for uuid <- ~w(d a c), do: click(view, "#node-" <> uuid)
      assert screen_order(view) == ~w(d a c)
      assert %{pick: ~w(d a c), open: true, last: "screen"} = remembered(view)
    end

    test "Escape stops picking and leaves the remembered pick", %{view: view} do
      click(view, "#node-c")
      click(view, "#card-tunnel-vision")
      render_hook(view, "tunnel_vision_closed", %{})
      click(view, "#tunnel-vision-button")
      assert has_element?(view, "#tunnel-vision-pick-c", "1")
      click(view, "#node-b")
      render_hook(view, "escape")
      refute has_element?(view, "#tunnel-vision-start")

      click(view, "#tunnel-vision-button")
      assert has_element?(view, "#tunnel-vision-pick-c", "1")
      refute has_element?(view, "#tunnel-vision-pick-b")
    end
  end

  describe "the screen" do
    setup %{view: view} do
      click(view, "#tunnel-vision-button")
      click(view, "#node-b")
      click(view, "#node-c")
      click(view, "#tunnel-vision-start")
      :ok
    end

    test "the task card's button puts its task first", %{view: view} do
      render_hook(view, "tunnel_vision_closed", %{})
      click(view, "#node-d")
      click(view, "#card-tunnel-vision")
      assert screen_order(view) == ~w(d b c)
    end

    test "ticking moves a card below the open ones, and the last open one ends it", context do
      %{view: view, storage: storage} = context
      click(view, "#tunnel-vision-tick-b")
      assert screen_order(view) == ~w(c b)
      assert has_element?(view, "#tunnel-vision-task-b.opacity-50")
      assert has_element?(view, "#tunnel-vision-up-c[disabled]")
      assert has_element?(view, "#tunnel-vision-down-c[disabled]")

      click(view, "#tunnel-vision-tick-b")
      assert screen_order(view) == ~w(c b)
      click(view, "#tunnel-vision-tick-b")

      click(view, "#tunnel-vision-tick-c")
      assert_push_event(view, "tunnel_vision_close", %{})
      render_hook(view, "tunnel_vision_closed", %{})
      refute has_element?(view, "#tunnel-vision-screen")

      assert [_, _, _, %{"event" => "completed", "task" => "c"}] = events(storage)
      click(view, "#tunnel-vision-button")
      refute has_element?(view, "[id^=tunnel-vision-pick-]")
    end

    test "cards move, and come off the screen", %{view: view} do
      click(view, "#tunnel-vision-down-b")
      assert screen_order(view) == ~w(c b)
      click(view, "#tunnel-vision-drop-b")
      assert screen_order(view) == ~w(c)
      click(view, "#tunnel-vision-drop-c")
      assert_push_event(view, "tunnel_vision_close", %{})
    end

    test "notes edit in place", %{view: view, storage: storage} do
      view
      |> element("#tunnel-vision-notes-c")
      |> render_hook("set_text", %{uuid: "c", field: "notes", value: "call vendor"})

      assert [%{"event" => "note-changed", "text" => "call vendor"}] = events(storage)
    end

    test "the scratchpad saves as a temporary task, also as the screen closes", context do
      %{view: view, storage: storage} = context
      render_hook(view, "save_scratchpad", %{scratchpad: "  "})
      assert events(storage) == []

      render_hook(view, "save_scratchpad", %{scratchpad: "- [ ] ask GC\n"})
      render_hook(view, "tunnel_vision_closed", %{scratchpad: "last thought"})
      refute has_element?(view, "#tunnel-vision-screen")

      assert [
               %{"event" => "added", "fields" => first},
               %{"event" => "added", "fields" => second}
             ] = events(storage)

      assert %{"notes" => "- [ ] ask GC", "projectSpecific" => true} = first
      assert first["description"] =~ ~r/\AScratchpad \d{4}-\d\d-\d\d \d\d:\d\d\z/
      assert second["notes"] == "last thought"
    end
  end

  test "a reload reopens the screen on what is left of the pick", %{view: view} do
    render_hook(view, "tunnel_vision_restore", %{
      "pick" => ["c", "gone", "box"],
      "open" => true,
      "last" => "screen"
    })

    assert screen_order(view) == ~w(c)
  end

  test "T opens the selected task, else the last Tunnel Vision", %{view: view} do
    render_hook(view, "tunnel_vision_key", %{})
    refute has_element?(view, "#tunnel-vision-screen")

    click(view, "#node-c")
    render_hook(view, "tunnel_vision_key", %{})
    assert screen_order(view) == ~w(c)
    render_hook(view, "tunnel_vision_closed", %{})

    render_hook(view, "tunnel_vision_key", %{})
    assert screen_order(view) == ~w(c)
  end

  describe "Group Tunnel Vision" do
    test "shows one box alone, until closed", %{view: view} do
      click(view, "#node-box")
      click(view, "#card-tunnel-vision")
      assert has_element?(view, "#tunnel-vision-button", "Tunnel Vision: Review")
      assert has_element?(view, "#board[class*='black_80%']")
      assert has_element?(view, "#node-a")
      refute has_element?(view, "#node-c")
      refute has_element?(view, "#details")
      assert_push_event(view, "fit", %{})

      # worked as on the board
      click(view, "#node-a")
      assert has_element?(view, "#details")
      render_hook(view, "escape")
      refute has_element?(view, "#details")
      assert has_element?(view, "#node-a")

      render_hook(view, "escape")
      refute has_element?(view, "#group-tunnel-vision-close")
      assert has_element?(view, "#node-c")
      assert has_element?(view, "#tunnel-vision-button", "Tunnel Vision")
    end

    test "T reopens it, and it closes once the box holds no task", %{view: view} do
      click(view, "#node-box")
      render_hook(view, "tunnel_vision_key", %{})
      click(view, "#group-tunnel-vision-close")
      render_hook(view, "tunnel_vision_key", %{})
      assert has_element?(view, "#group-tunnel-vision-close")

      for uuid <- ~w(a a2) do
        click(view, "#node-" <> uuid)
        click(view, "#delete-task")
        click(view, "#delete-task")
      end

      refute has_element?(view, "#group-tunnel-vision-close")
    end
  end

  describe "keyboard shortcuts panel" do
    defp rows(html) do
      html
      |> LazyHTML.from_fragment()
      |> LazyHTML.query("tbody")
      |> Enum.map(fn section ->
        {section |> LazyHTML.query("th") |> LazyHTML.text() |> String.trim(),
         section
         |> LazyHTML.query("tr:has(td)")
         |> Enum.map(fn row ->
           row |> LazyHTML.query("td") |> Enum.map(&(&1 |> LazyHTML.text() |> String.trim()))
         end)}
      end)
    end

    test "? opens a panel of every keyboard shortcut, in its groups", %{view: view} do
      assert has_element?(view, "#shortcuts-button[popovertarget=shortcuts]", "?")
      assert has_element?(view, "#shortcuts[popover]")

      assert view |> element("#shortcuts") |> render() |> rows() == [
               {"On the board",
                [
                  [
                    "T",
                    "Open Tunnel Vision on the active task, or with nothing selected, the last Tunnel Vision opened"
                  ],
                  ["Delete", "Delete the active task, gate, box or link"],
                  ["N", "Add a new task, as + Task does"],
                  ["/", "Open the Search Card"],
                  ["Ctrl+Z", "Undo"],
                  ["Esc", "Close what's open, innermost first"]
                ]},
               {"In any multi-line text box",
                [
                  ["Ctrl+J", "Move the cursor down a line"],
                  ["Ctrl+K", "Move the cursor up a line"]
                ]},
               {"In a note box or the scratchpad",
                [
                  ["Ctrl+L", "Add a checklist marker to the line, or tick / untick it"],
                  ["Enter", "On a checklist line, start the next item"],
                  ["Ctrl+Enter", "Save the note; in the scratchpad, save it as a task"]
                ]},
               {"In the search box", [["Enter", "Next match"], ["Shift+Enter", "Previous match"]]}
             ]
    end

    # The panel is a popover inside the screen: Escape closes the innermost
    # open thing, the panel, in the browser; the screen hears none of it.
    test "GIVEN the Tunnel Vision screen is open and the shortcuts panel is open over it, WHEN Escape is pressed, THEN the panel closes and the Tunnel Vision screen stays open",
         %{view: view} do
      click(view, "#tunnel-vision-button")
      click(view, "#node-b")
      click(view, "#tunnel-vision-start")

      assert has_element?(
               view,
               "#tunnel-vision-screen #tunnel-vision-shortcuts-button[popovertarget=tunnel-vision-shortcuts]"
             )

      assert has_element?(view, "#tunnel-vision-screen #tunnel-vision-shortcuts[popover]")

      render_hook(view, "escape", %{})
      assert has_element?(view, "#tunnel-vision-screen")
    end
  end
end
