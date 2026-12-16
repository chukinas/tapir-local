defmodule Tapir.BoardTest do
  use ExUnit.Case, async: true

  alias Tapir.Board
  alias Tapir.Board.{Storage, Task}

  @moduletag :tmp_dir

  setup %{tmp_dir: directory} do
    storage = %Storage{
      checklist_path: Path.join(directory, "bid_checklist.json"),
      bids_directory: Path.join(directory, "bids")
    }

    nodes = [%{uuid: "a", description: "Task A"}, %{uuid: "b", description: "Task B"}]
    write_json(storage.checklist_path, %{nodes: nodes, edges: [%{from: "a", to: "b"}]})
    {:ok, board} = Board.open_checklist(storage)
    {:ok, board} = Board.save(board)
    %{storage: storage, board: board}
  end

  defp write_json(path, value), do: File.write!(path, Jason.encode!(value))
  defp read_json(path), do: path |> File.read!() |> Jason.decode!()
  defp bid_path(storage, name), do: Path.join(storage.bids_directory, name <> ".json")

  defp change(board, uuid, fields) do
    update_in(board.document.tasks, fn tasks ->
      Enum.map(tasks, &if(&1.uuid == uuid, do: struct!(&1, fields), else: &1))
    end)
  end

  test "job changes wait for a bid file, then save to it", %{storage: storage, board: board} do
    checklist = File.read!(storage.checklist_path)
    refute Board.job_pending?(board)

    {:ok, board} = board |> change("a", done: true) |> Board.save()
    assert Board.job_pending?(board)
    assert Board.list_bids(storage) == {:ok, []}

    {:ok, board} = Board.save_as(board, "B26-0001 Navy Yard")
    refute Board.job_pending?(board)
    {:ok, _board} = board |> change("b", notes: "call GC") |> Board.save()

    assert read_json(bid_path(storage, "B26-0001 Navy Yard"))["nodes"] ==
             [%{"uuid" => "a", "done" => true}, %{"uuid" => "b", "notes" => "call GC"}]

    assert File.read!(storage.checklist_path) == checklist
    assert {:ok, [%{name: "B26-0001 Navy Yard"}]} = Board.list_bids(storage)

    {:ok, reopened} = Board.open_bid("B26-0001 Navy Yard", storage)
    assert [%{done: true}, %{notes: "call GC"}] = reopened.document.tasks
  end

  test "checklist changes save with no bid open", %{storage: storage, board: board} do
    {:ok, _} = board |> change("a", description: "Renamed") |> Board.save()
    assert [%{"description" => "Renamed"}, _] = read_json(storage.checklist_path)["nodes"]
  end

  test "a from-scratch bid holds its board alone", %{storage: storage} do
    File.rm!(storage.checklist_path)
    {:ok, board} = Board.new_from_scratch("Scratch", storage)
    assert board.from_scratch and board.document.tasks == []

    board = put_in(board.document.tasks, [%Task{uuid: "n", description: "New"}])
    {:ok, _} = Board.save(board)

    assert read_json(bid_path(storage, "Scratch")) == %{
             "fromScratch" => true,
             "nodes" => [%{"uuid" => "n", "description" => "New"}],
             "edges" => []
           }

    refute File.exists?(storage.checklist_path)
  end

  test "never overwrites a file changed by something else", %{storage: storage, board: board} do
    {:ok, board} = Board.save_as(board, "Bid")
    bid = File.read!(bid_path(storage, "Bid"))
    write_json(storage.checklist_path, %{nodes: [%{uuid: "other"}], edges: []})
    changed = File.read!(storage.checklist_path)

    board = change(board, "a", description: "Renamed", done: true)
    assert Board.save(board) == {:error, :changed_on_disk}
    assert File.read!(storage.checklist_path) == changed
    assert File.read!(bid_path(storage, "Bid")) == bid
  end

  test "never overwrites an existing bid", %{storage: storage, board: board} do
    {:ok, _} = Board.save_as(board, "Bid")
    assert Board.save_as(board, "bid") == {:error, :already_exists}
    assert Board.new_from_scratch("Bid", storage) == {:error, :already_exists}
  end

  test "refuses names that aren't plain file names", %{storage: storage, board: board} do
    for name <- ["", " ", "../escape", "a/b", "a\\b", ".hidden", "a:b", "CON", "end.", "a\n"] do
      assert Board.save_as(board, name) == {:error, :invalid_name}
      assert Board.open_bid(name, storage) == {:error, :invalid_name}
    end
  end

  test "says why a file can't be opened", %{storage: storage} do
    assert Board.open_bid("Missing", storage) == {:error, :enoent}

    File.mkdir_p!(storage.bids_directory)
    File.write!(bid_path(storage, "Broken"), "{")
    assert {:error, "The bid file is not valid JSON" <> _} = Board.open_bid("Broken", storage)
  end

  test "CRLF line endings alone don't cause a write", %{storage: storage} do
    text = storage.checklist_path |> File.read!() |> String.replace("\n", "\r\n")
    File.write!(storage.checklist_path, text)
    {:ok, board} = Board.open_checklist(storage)
    {:ok, _} = Board.save(board)
    assert File.read!(storage.checklist_path) == text
  end
end
