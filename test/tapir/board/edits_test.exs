defmodule Tapir.Board.EditsTest do
  use ExUnit.Case, async: true

  alias Tapir.Board
  alias Tapir.Board.{Edits, Loops, Storage, Task}

  @moduletag :tmp_dir

  setup %{tmp_dir: directory} do
    storage = %Storage{
      checklist_path: Path.join(directory, "bid_checklist.json"),
      bids_directory: Path.join(directory, "bids")
    }

    nodes = [
      %{uuid: "box", description: "Review"},
      %{uuid: "a", description: "Read specs", group: "box", details: "- [ ] one\n- [ ] two"},
      %{uuid: "b", description: "Send RFQ", tags: ["rfq"]},
      %{uuid: "c", description: "Price", outrankedBy: ["b"]},
      %{uuid: "d", description: "Submit", outrankedBy: ["c"]}
    ]

    edges = [%{from: "b", to: "c"}, %{from: "c", to: "d"}]
    File.write!(storage.checklist_path, Jason.encode!(%{nodes: nodes, edges: edges}))
    {:ok, board} = Board.new_from_checklist("Bid", storage)
    %{storage: storage, board: board}
  end

  defp edit!(board, change) do
    {:ok, board} = Board.edit(board, change)
    board
  end

  defp checklist(storage), do: read(storage.checklist_path)
  defp bid(storage), do: Tapir.BidFile.read(storage, "Bid")
  defp read(path), do: path |> File.read!() |> Jason.decode!()
  defp node(file, uuid), do: Enum.find(file["nodes"], &(&1["uuid"] == uuid))
  defp links(board), do: Enum.map(board.document.links, &{&1.from || &1.from_tag, &1.to})

  test "a temporary task goes to the bid, a permanent one to the checklist", context do
    %{board: board, storage: storage} = context
    before = checklist(storage)

    board =
      edit!(board, &Edits.add_task(&1, %Task{uuid: "t", description: " New \n", temporary: true}))

    assert %{"description" => "New", "projectSpecific" => true} = node(bid(storage), "t")
    assert checklist(storage) == before

    edit!(board, &Edits.add_task(&1, %Task{uuid: "p", description: "Kept"}))
    assert %{"description" => "Kept"} = node(checklist(storage), "p")
  end

  test "undo walks back through the edits, and saves", %{board: board, storage: storage} do
    original = checklist(storage)
    board = edit!(board, &Edits.set_description(&1, "b", "Send gear RFQ"))
    board = edit!(board, &Edits.set_notes(&1, "b", "call vendor  \n"))
    assert node(bid(storage), "b")["notes"] == "call vendor"

    {:ok, board} = Board.undo(board)
    assert node(bid(storage), "b") == nil
    {:ok, board} = Board.undo(board)
    assert checklist(storage)["edges"] == original["edges"]
    assert node(checklist(storage), "b")["description"] == "Send RFQ"
    assert {:ok, ^board} = Board.undo(board)
  end

  test "an edit that changes nothing leaves no undo step", %{board: board} do
    assert edit!(board, &Edits.set_description(&1, "b", "  ")).history == []
    assert edit!(board, &Edits.set_width(&1, "b", 1)).history == []
    assert edit!(board, &Edits.add_tag(&1, "b", "rfq")).history == []
  end

  test "an edit lands on top of what something else saved", %{board: board, storage: storage} do
    {:ok, other} = Board.open_bid("Bid", storage)
    edit!(other, &Edits.set_notes(&1, "c", "from the other page"))
    board = edit!(board, &Edits.set_notes(&1, "b", "mine"))

    assert node(bid(storage), "c")["notes"] == "from the other page"
    assert node(bid(storage), "b")["notes"] == "mine"
    assert length(board.history) == 1
  end

  test "deleting rejoins links and ranks", %{board: board} do
    assert Edits.delete_summary(board.document, "c") == "Delete, rejoining 1 parent to 1 child"
    board = edit!(board, &Edits.delete(&1, "c"))
    assert links(board) == [{"b", "d"}]
    assert Edits.task(board.document, "d").outranked_by == ["b"]
  end

  test "deleting a job's own task keeps the rejoined link to the job", context do
    %{board: board, storage: storage} = context
    task = %Task{uuid: "t", description: "Between", temporary: true}

    board
    |> edit!(&Edits.remove_link(&1, {"b", nil, "c"}))
    |> edit!(&Edits.add_linked_task(&1, task, "b", :after, true))
    |> edit!(&Edits.add_link(&1, "t", :after, "c", true))
    |> edit!(&Edits.delete(&1, "t"))

    assert bid(storage)["edges"] == [%{"from" => "b", "to" => "c", "temp" => true}]
    assert checklist(storage)["edges"] == [%{"from" => "c", "to" => "d"}]
  end

  test "deleting a box frees what it held", %{board: board} do
    assert Edits.delete_summary(board.document, "box") == "Delete, freeing 1 nested task"
    board = edit!(board, &Edits.delete(&1, "box"))
    assert Edits.task(board.document, "a").group == nil
  end

  test "a checklist task visits a temporary box and goes home", context do
    %{board: board, storage: storage} = context
    box = %Task{uuid: "t", description: "This week", temporary: true}
    board = board |> edit!(&Edits.add_task(&1, box)) |> edit!(&Edits.set_group(&1, "a", "t"))

    assert node(bid(storage), "a")["group"] == "t"
    assert node(checklist(storage), "a")["group"] == "box"

    out = edit!(board, &Edits.set_group(&1, "a", nil))
    assert Edits.task(out.document, "a").group == "box"

    {:ok, board} = Board.undo(out)
    board = edit!(board, &Edits.delete(&1, "t"))
    assert Edits.task(board.document, "a").group == "box"

    board = edit!(board, &Edits.set_group(&1, "a", nil))
    assert Edits.task(board.document, "a").group == nil
    refute Map.has_key?(node(checklist(storage), "a"), "group")
  end

  test "boxes go one deep", %{board: board} do
    assert {:error, "Gates" <> _} =
             board
             |> edit!(&Edits.set_gate(&1, "d", true))
             |> Board.edit(&Edits.set_group(&1, "b", "d"))

    assert {:error, "“Review” holds tasks of its own."} =
             Board.edit(board, &Edits.set_group(&1, "box", "b"))

    assert {:error, "“Read specs” is already inside" <> _} =
             Board.edit(board, &Edits.set_group(&1, "b", "a"))
  end

  test "links refuse repeats, loops and a task's own box", %{board: board} do
    problems = Edits.link_problems(board.document, "b", :before)
    assert problems |> Map.keys() |> Enum.sort() == ["b", "c", "d"]
    assert problems["d"] =~ "loop"

    assert %{"c" => "that link already exists."} =
             Edits.link_problems(board.document, "b", :after)

    assert {:error, "A box and the task" <> _} =
             Board.edit(board, &Edits.add_link(&1, "a", :after, "box", true))
  end

  test "a link to a box loops through the tasks inside it", %{board: board} do
    board = edit!(board, &Edits.add_link(&1, "box", :after, "b", true))
    problems = Edits.link_problems(board.document, "d", :after)
    assert problems["box"] =~ "loop"
    assert problems["a"] =~ "loop"

    assert {:error, "That would make a loop" <> _} =
             Board.edit(board, &Edits.add_link(&1, "d", :after, "a", true))
  end

  test "a tag-link refuses a loop through a task carrying the tag", %{board: board} do
    board = edit!(board, &Edits.add_tag(&1, "d", "rfq"))
    assert Edits.tag_link_problem(board.document, "c", "rfq") =~ "loop"

    assert {:error, "That would make a loop: “Submit” → “Price” → “Submit”."} =
             Board.edit(board, &Edits.add_tag_link(&1, "c", "rfq", true))

    assert Edits.tag_link_problem(board.document, "box", "rfq") == nil
  end

  test "a tag refuses a loop through a tag-link", %{board: board} do
    board = edit!(board, &Edits.add_tag_link(&1, "b", "final", true))

    assert {:error, "That would make a loop: “Submit” → “Send RFQ” → “Price” → “Submit”."} =
             Board.edit(board, &Edits.add_tag(&1, "d", "final"))
  end

  test "a box refuses a task its links would loop through", %{board: board} do
    board = edit!(board, &Edits.add_link(&1, "box", :after, "b", true))
    assert Edits.group_problem(board.document, "d", "box") =~ "loop"

    assert {:error, "That would make a loop" <> _} =
             Board.edit(board, &Edits.set_group(&1, "d", "box"))
  end

  test "no edit makes a loop, while a loop the file holds stays editable", %{board: board} do
    loop = %Tapir.Board.Link{from: "d", to: "b"}

    assert {:error, "That would make a loop: “Submit” → “Send RFQ” → “Price” → “Submit”."} =
             Board.edit(board, &%{&1 | links: &1.links ++ [loop]})

    looped = %{board.document | links: board.document.links ++ [loop]}
    assert Loops.made(looped, Edits.set_description(looped, "a", "Read the specs")) == nil
    assert Loops.made(looped, %{looped | links: looped.links ++ [%{loop | from: "d", to: "c"}]})
  end

  test "a tag-link takes one per tag", %{board: board} do
    board = edit!(board, &Edits.add_tag_link(&1, "box", "rfq", true))
    assert {"rfq", "box"} in links(board)
    assert {:error, _} = Board.edit(board, &Edits.add_tag_link(&1, "box", "RFQ", true))
  end

  test "a gate carries nothing of a task's", %{board: board} do
    board = edit!(board, &Edits.set_gate(&1, "c", true))
    assert %{gate: true, outranked_by: []} = Edits.task(board.document, "c")
    assert Edits.task(board.document, "d").outranked_by == ["b"]
  end

  test "ticks a checklist item on this job alone", %{board: board, storage: storage} do
    board = edit!(board, &Edits.toggle_item(&1, "a", :details, 1))
    assert Edits.task(board.document, "a").details == "- [ ] one\n- [x] two"
    assert node(bid(storage), "a")["detailsChecked"] == [%{"id" => "h7cmz7", "text" => "two"}]
    assert node(checklist(storage), "a")["details"] == "- [ ] one\n- [ ] two"
  end

  test "makes version 4 uuids" do
    assert Edits.new_uuid() =~
             ~r/\A[0-9a-f]{8}-[0-9a-f]{4}-4[0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}\z/
  end

  test "renaming a temporary group to one in use joins them, in that one's column", context do
    board =
      context.board
      |> edit!(&Edits.park(&1, "b", "Hold"))
      |> edit!(&Edits.park(&1, "c", "Review"))
      |> edit!(&Edits.set_temporary_group_column(&1, "Hold", "before"))
      |> edit!(&Edits.set_temporary_group_column(&1, "Review", "after"))

    assert Edits.temporary_groups(board.document) == ["Review", "Hold"]
    board = edit!(board, &Edits.rename_temporary_group(&1, "Hold", "Review"))
    assert Enum.map(Edits.parked(board.document, "Review"), & &1.uuid) == ["b", "c"]
    assert board.document.temporary_group_columns == [{"Review", "after"}]

    assert edit!(board, &Edits.rename_temporary_group(&1, "Review", " ")) == board
    assert {:error, _} = Board.edit(board, &Edits.park(&1, "box", "Review"))
  end
end
