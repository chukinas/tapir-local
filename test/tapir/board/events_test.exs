defmodule Tapir.Board.EventsTest do
  use ExUnit.Case, async: true

  alias Tapir.{BidFile, Board}
  alias Tapir.Board.{Document, Edits, Storage, Task}

  @moduletag :tmp_dir

  setup %{tmp_dir: directory} do
    storage = %Storage{
      checklist_path: Path.join(directory, "bid_checklist.json"),
      bids_directory: Path.join(directory, "bids")
    }

    nodes = [
      %{uuid: "box", description: "Review"},
      %{uuid: "a", description: "Specs", group: "box", details: "- [ ] one\n- [ ] two"},
      %{uuid: "b", description: "RFQ", tags: ["rfq"], notes: "ignored"},
      %{uuid: "c", description: "Price", outrankedBy: ["b"]},
      %{uuid: "d", description: "Submit", outrankedBy: ["c"]}
    ]

    edges = [%{from: "b", to: "c"}, %{from: "c", to: "d"}, %{fromTag: "rfq", to: "d"}]
    File.write!(storage.checklist_path, Jason.encode!(%{nodes: nodes, edges: edges}))
    {:ok, board} = Board.new_from_checklist("Bid", storage)
    %{storage: storage, board: board}
  end

  defp edit!(board, change) do
    {:ok, board} = Board.edit(board, change)
    board
  end

  defp undo!(board) do
    {:ok, board} = Board.undo(board)
    board
  end

  defp new_events(storage, count), do: storage |> BidFile.events("Bid") |> Enum.drop(count)

  test "a bid begins with where it started", %{storage: storage} do
    assert BidFile.events(storage, "Bid") == [%{"event" => "started", "from" => "checklist"}]
    {:ok, _} = Board.new_from_scratch("Scratch", storage)
    assert BidFile.events(storage, "Scratch") == [%{"event" => "started", "from" => "scratch"}]
  end

  test "writes what happened, and an undo as the opposite", %{board: board, storage: storage} do
    path = BidFile.path(storage, "Bid")
    checklist = File.read!(storage.checklist_path)

    board = edit!(board, &Edits.snooze(&1, "b", 2))
    date = Document.today() |> Date.add(2) |> Date.to_iso8601()
    before = File.read!(path)

    board = board |> edit!(&Document.set_done(&1, "b", true)) |> undo!()
    board = edit!(board, &Edits.toggle_item(&1, "a", :details, 1))
    board = edit!(board, &Edits.set_notes(&1, "c", "call vendor"))
    # nothing changes, so nothing happened
    edit!(board, &Edits.set_notes(&1, "c", "call vendor"))

    assert new_events(storage, 1) == [
             %{"event" => "snoozed-until", "task" => "b", "date" => date},
             %{"event" => "completed", "task" => "b"},
             %{"event" => "reopened", "task" => "b"},
             %{"event" => "snoozed-until", "task" => "b", "date" => date},
             %{"event" => "item-ticked", "task" => "a", "item" => "h7cmz7", "text" => "two"},
             %{"event" => "note-changed", "task" => "c", "text" => "call vendor"}
           ]

    assert String.starts_with?(File.read!(path), before)
    assert File.read!(storage.checklist_path) == checklist
  end

  test "each line says when", %{board: board, storage: storage} do
    edit!(board, &Document.set_done(&1, "b", true))
    line = storage |> BidFile.path("Bid") |> File.read!() |> String.split("\n") |> Enum.at(1)
    assert %{"id" => 2, "at" => at} = Jason.decode!(line)
    assert line =~ ~r/\A\{"id":2,"at":"[^"]+","task":"b","event":"completed"\}\z/
    assert {:ok, time, _offset} = DateTime.from_iso8601(at)
    assert abs(DateTime.diff(DateTime.utc_now(), time)) < 60
  end

  test "a ticked item can be moved and reworded without an event", context do
    %{board: board, storage: storage} = context
    {:ok, other} = Board.new_from_checklist("Other", storage)
    edit!(other, &Edits.toggle_item(&1, "a", :details, 0))

    {:ok, board} = Board.open_bid(board.bid_name, storage)
    board = edit!(board, &Edits.toggle_item(&1, "a", :details, 0))
    count = length(BidFile.events(storage, "Bid"))

    board = edit!(board, &Edits.set_details(&1, "a", "- [ ] new\n- [ ] two\n- [x] one"))
    board = edit!(board, &Edits.set_details(&1, "a", "- [ ] new\n- [ ] two\n- [x] one, or more"))
    assert new_events(storage, count) == []
    assert_reopens(board, storage)

    # the tick holds in the other bid too
    {:ok, other} = Board.open_bid("Other", storage)
    assert Edits.task(other.document, "a").details == "- [ ] new\n- [ ] two\n- [x] one, or more"

    board = undo!(board)
    assert new_events(storage, count) == []
    edit!(board, &Edits.set_details(&1, "a", "- [ ] new\n- [ ] two"))

    assert [%{"event" => "item-unticked", "task" => "a", "text" => "one"}] =
             new_events(storage, count)
  end

  test "deleting a task and undoing it keeps its place", %{board: board, storage: storage} do
    add = &Edits.add_task(&1, %Task{uuid: &2, description: &2, temporary: true})
    board = board |> edit!(&add.(&1, "t")) |> edit!(&add.(&1, "u"))
    board = board |> edit!(&Edits.add_link(&1, "t", :after, "c", true))
    count = length(BidFile.events(storage, "Bid"))
    board |> edit!(&Edits.delete(&1, "t")) |> undo!()

    assert [
             %{"event" => "deleted", "task" => "t"},
             %{"event" => "added", "task" => "t", "before" => "u", "fields" => _},
             %{"event" => "linked", "from" => "t", "to" => "c", "temporary" => true}
           ] = new_events(storage, count)

    assert_reopens(board, storage)
  end

  test "temporary groups, their columns and gates' hiding", %{board: board, storage: storage} do
    park = fn document, group ->
      tasks =
        Enum.map(
          document.tasks,
          &if(&1.uuid == "b", do: %{&1 | temporary_group: group}, else: &1)
        )

      columns = if group, do: [{group, "next"}], else: []
      %{document | tasks: tasks, temporary_group_columns: columns}
    end

    board = edit!(board, &park.(&1, "Review"))
    assert_reopens(board, storage)
    {:ok, reopened} = Board.open_bid("Bid", storage)
    assert reopened.document.temporary_group_columns == [{"Review", "next"}]
    undo!(board)

    assert new_events(storage, 1) == [
             %{"event" => "parked-in", "task" => "b", "group" => "Review"},
             %{
               "event" => "temporary-group-column-changed",
               "group" => "Review",
               "column" => "next"
             },
             %{"event" => "unparked", "task" => "b"},
             %{"event" => "temporary-group-column-changed", "group" => "Review", "column" => nil}
           ]

    {:ok, board} = Board.new_from_scratch("Scratch", storage)
    board = edit!(board, &Edits.add_task(&1, %Task{uuid: "g", description: "Gate", gate: true}))
    board = edit!(board, &Edits.set_hide_when_cleared(&1, "g", true))
    assert_reopens(board, storage, "Scratch")
    undo!(board)

    assert [%{"event" => "hidden-when-cleared"}, %{"event" => "shown-when-cleared"}] =
             storage |> BidFile.events("Scratch") |> Enum.take(-2)
  end

  test "a checklist change adds no event", %{board: board, storage: storage} do
    edit!(board, &Edits.set_description(&1, "b", "Renamed"))
    assert new_events(storage, 1) == []
  end

  test "a snooze that ran out adds no event", %{storage: storage} do
    path = BidFile.path(storage, "Bid")
    File.write!(path, ~s({"event":"snoozed-until","task":"b","date":"2020-01-01"}\n), [:append])
    {:ok, board} = Board.open_bid("Bid", storage)
    edit!(board, &Document.set_done(&1, "c", true))
    assert [_, %{"event" => "completed", "task" => "c"}] = new_events(storage, 1)
  end

  test "picks up after a last line left unfinished", %{storage: storage} do
    path = BidFile.path(storage, "Bid")
    File.write!(path, String.trim_trailing(File.read!(path)))
    {:ok, board} = Board.open_bid("Bid", storage)
    edit!(board, &Document.set_done(&1, "c", true))
    assert [_, %{"event" => "completed"}] = BidFile.events(storage, "Bid")
  end

  # Whatever is done, the files hold what the board shows, and lines already
  # written stay as they are.
  for scratch? <- [false, true], seed <- 1..4 do
    @tag scratch?: scratch?, seed: seed
    test "holds every edit and undo (from scratch: #{scratch?}, #{seed})", context do
      %{storage: storage, board: board, scratch?: scratch?, seed: seed} = context
      :rand.seed(:exsss, {seed, 2, 3})

      {name, board} =
        if scratch? do
          {:ok, board} = Board.new_from_scratch("Scratch", storage)
          {"Scratch", board}
        else
          {"Bid", board}
        end

      Enum.reduce(1..60, board, fn step, board ->
        before = File.read!(BidFile.path(storage, name))

        result =
          if :rand.uniform(4) == 1,
            do: Board.undo(board),
            else: Board.edit(board, &random_edit(&1, "n#{step}"))

        board =
          case result do
            {:ok, board} -> board
            {:error, message} when is_binary(message) -> board
          end

        assert String.starts_with?(File.read!(BidFile.path(storage, name)), before)
        assert_reopens(board, storage, name)
        board
      end)
    end
  end

  defp assert_reopens(board, storage, name \\ "Bid") do
    {:ok, reopened} = Board.open_bid(name, storage)
    assert contents(reopened.document) == contents(board.document)
  end

  # Where a task, link, rank or tag stands among the others isn't compared.
  defp contents(document) do
    tasks =
      for task <- document.tasks, into: %{} do
        task = Map.drop(Map.from_struct(task), [:source, :checklist_group])

        {task.uuid,
         %{task | tags: Enum.sort(task.tags), outranked_by: Enum.sort(task.outranked_by)}}
      end

    links = MapSet.new(document.links, &{Edits.ends(&1), &1.temporary})
    {tasks, links}
  end

  defp random_edit(document, new) do
    uuids = Enum.map(document.tasks, & &1.uuid)
    flag = :rand.uniform(2) == 1

    if uuids == [] do
      Edits.add_task(document, %Task{uuid: new, description: new, temporary: flag})
    else
      uuid = Enum.random(uuids)
      other = Enum.random(uuids)

      case :rand.uniform(21) do
        1 -> Edits.add_task(document, %Task{uuid: new, description: new, temporary: flag})
        2 -> Edits.set_description(document, uuid, "Name #{new}")
        3 -> Edits.set_notes(document, uuid, Enum.random(["", "note #{new}"]))
        4 -> Edits.set_details(document, uuid, Enum.random(notes(new)))
        5 -> Edits.toggle_item(document, uuid, :details, Enum.random(0..1))
        6 -> Document.set_done(document, uuid, flag)
        7 -> Edits.snooze(document, uuid, 3)
        8 -> Edits.end_snooze(document, uuid)
        9 -> Edits.set_temporary(document, uuid, flag)
        10 -> Edits.set_gate(document, uuid, flag)
        11 -> grouped(document, uuid, other, flag)
        12 -> Edits.add_tag(document, uuid, Enum.random(["rfq", "critical"]))
        13 -> Edits.remove_tag(document, uuid, "rfq")
        14 -> Edits.set_width(document, uuid, Enum.random(1..3))
        15 -> Edits.add_link(document, uuid, :before, other, flag)
        16 -> Edits.add_tag_link(document, uuid, "rfq", flag)
        17 -> change_a_link(document, flag)
        18 -> Edits.delete(document, uuid)
        19 -> Edits.set_pinned(document, uuid, flag)
        20 -> Edits.park(document, uuid, Enum.random([nil, "Review", "Hold"]))
        21 -> Edits.rename_temporary_group(document, "Hold", "Review")
      end
    end
  end

  defp notes(new) do
    [
      "",
      "- [x] one\n- [ ] #{new}",
      "- [x] one more\n- [x] two",
      "- [ ] two\n- [x] one",
      "- [x] one\n- [x] one"
    ]
  end

  defp grouped(document, uuid, other, flag) do
    cond do
      flag -> Edits.set_group(document, uuid, nil)
      problem = Edits.group_problem(document, uuid, other) -> {:error, problem}
      true -> Edits.set_group(document, uuid, other)
    end
  end

  defp change_a_link(%{links: []} = document, _flag), do: document

  defp change_a_link(document, flag) do
    ends = document.links |> Enum.random() |> Edits.ends()

    if :rand.uniform(2) == 1,
      do: Edits.remove_link(document, ends),
      else: Edits.set_link_temporary(document, ends, flag)
  end
end
