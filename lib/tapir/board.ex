defmodule Tapir.Board do
  @moduledoc """
  An open board: the checklist joined with one bid, or a from-scratch bid on
  its own. Open one, then `edit/2` it.

  The checklist file holds how things stand. A bid file holds what happened,
  as events, and a save only adds to it (see `Tapir.Board.Events`).

  Errors are `{:error, reason}`, where the reason is a message saying why a
  file can't be read as a board, `:invalid_name`, `:already_exists`,
  `:changed_on_disk`, or a file error such as `:enoent`.
  """

  alias Tapir.Board.{Document, Edits, Events, Files, InvalidFileError, Json, Loops, Storage}

  @enforce_keys [:storage, :document]
  defstruct [
    :storage,
    :document,
    # nil until the board is saved as a bid
    :bid_name,
    # each file's text as last read or written; nil when it isn't open
    :checklist_text,
    :bid_text,
    # the bid as its file leads to, and everything then on the board
    :saved,
    from_scratch: false,
    checklist_extras: nil,
    orphan_count: 0,
    # the documents before each edit, latest first
    history: []
  ]

  def list_bids(storage \\ Storage.default()), do: Storage.list_bids(storage)

  # How many edits can be undone.
  @history_length 40

  @doc "The checklist fresh, with no bid open."
  def open_checklist(storage \\ Storage.default(), options \\ []) do
    reading(fn ->
      with {:ok, text} <- Storage.read(storage.checklist_path) do
        {:ok, join!(storage, text, nil, Files.empty(), options)}
      end
    end)
  end

  @doc "A bid, joined with the checklist unless it was started from scratch."
  def open_bid(name, storage \\ Storage.default(), options \\ []) do
    reading(fn ->
      with {:ok, path} <- Storage.bid_path(storage, name),
           {:ok, text} <- Storage.read(path) do
        bid = Events.replay!(text)

        if Files.from_scratch?(bid) do
          document = Document.load!(bid, options)

          {:ok,
           saved(%__MODULE__{
             storage: storage,
             document: document,
             bid_name: name,
             bid_text: text,
             from_scratch: true
           })}
        else
          with {:ok, checklist_text} <- Storage.read(storage.checklist_path) do
            board = join!(storage, checklist_text, text, bid, options)
            {:ok, %{board | bid_name: name}}
          end
        end
      end
    end)
  end

  @doc "Creates a bid holding the checklist fresh, and opens it."
  def new_from_checklist(name, storage \\ Storage.default()) do
    with {:ok, board} <- open_checklist(storage), do: save_as(board, name)
  end

  @doc "Creates an empty from-scratch bid and opens it."
  def new_from_scratch(name, storage \\ Storage.default()) do
    with :ok <- Storage.create_bid(storage, name, Events.lines([Events.started(true)], "")) do
      open_bid(name, storage)
    end
  end

  @doc "Writes the board's job to a new bid file, which it saves to from then on."
  def save_as(%__MODULE__{} = board, name) do
    {_checklist, bid} = parts(board)
    empty = if board.from_scratch, do: Files.empty_from_scratch(), else: Files.empty()

    checklist =
      for task <- board.document.tasks, not task.temporary, not board.from_scratch, do: task.uuid

    events = Events.between(empty, bid, checklist, everything(board.document))
    text = Events.lines([Events.started(board.from_scratch) | events], "")

    with :ok <- Storage.create_bid(board.storage, name, text) do
      save(saved(%{board | bid_name: name, bid_text: text}))
    end
  end

  @doc """
  Saves what changed: the checklist's part to its file, and the job's part as
  events added to the bid file. With no bid open, the job's part waits for
  `save_as/2` (see `job_pending?/1`).

  When either file was changed by something else since it was read, neither is
  written.
  """
  def save(%__MODULE__{} = board) do
    {checklist, bid} = parts(board)
    checklist_text = checklist && Json.encode(checklist)
    checklist? = checklist != nil and not same?(board.checklist_text, checklist_text)
    added = added_lines(board, bid)

    writes =
      if(checklist?, do: [{board.storage.checklist_path, board.checklist_text}], else: []) ++
        if(added != "", do: [{bid_path(board), board.bid_text}], else: [])

    with :ok <- each_ok(writes, fn {path, text} -> Storage.check_unchanged(path, text) end),
         :ok <-
           if(checklist?,
             do: Storage.replace(board.storage.checklist_path, checklist_text),
             else: :ok
           ),
         :ok <- if(added != "", do: Storage.append(bid_path(board), added), else: :ok) do
      board = if checklist?, do: %{board | checklist_text: checklist_text}, else: board

      {:ok,
       if(board.bid_name, do: saved(%{board | bid_text: board.bid_text <> added}), else: board)}
    end
  end

  defp added_lines(%__MODULE__{bid_name: nil}, _bid), do: ""

  defp added_lines(%__MODULE__{saved: {old, was_there}} = board, bid) do
    old
    |> Events.between(bid, was_there, everything(board.document))
    |> Events.lines(board.bid_text)
  end

  @doc """
  Changes the board and saves it. `change` takes the document and returns the
  changed one, or `{:error, message}` (see `Tapir.Board.Edits`). When
  something else has changed the files, the change is made to what they hold
  by then, and only it can be undone.
  """

  def edit(%__MODULE__{bid_name: name} = board, change) when is_binary(name) do
    with {:error, :changed_on_disk} <- try_edit(board, change),
         {:ok, board} <- open_bid(name, board.storage) do
      try_edit(board, change)
    end
  end

  defp try_edit(board, change) do
    {board, _count} = wake(board)

    reading(fn ->
      with %Document{} = changed <- change.(board.document) do
        document = Document.settle!(changed)

        cond do
          Document.to_json(document) == Document.to_json(board.document) ->
            {:ok, board}

          loop = Loops.made(board.document, document) ->
            {:error, String.replace_prefix(Loops.problem(document, loop), "that", "That")}

          true ->
            history = Enum.take([board.document | board.history], @history_length)
            save(%{board | document: document, history: history})
        end
      end
    end)
  end

  @doc "Marks a task done or open and saves."
  def set_done(board, uuid, done?), do: edit(board, &Document.set_done(&1, uuid, done?))

  @doc "Takes back the latest edit and saves."
  def undo(%__MODULE__{history: []} = board), do: {:ok, board}

  def undo(%__MODULE__{history: [document | history]} = board) do
    # It may be from before a midnight that ended a snooze.
    {document, _count} = Document.wake(document)
    save(%{board | document: document, history: history})
  end

  @doc """
  Ends the snoozes that are due, and says how many there were. It adds no
  event: the one that began the snooze holds the date.
  """
  def wake(%__MODULE__{} = board) do
    {document, count} = Document.wake(board.document)
    {saved(%{board | document: document}), count}
  end

  @doc """
  Gives the open bid a new name: its file is renamed. Refused when the file was
  changed by something else since it was read.
  """
  def rename(%__MODULE__{bid_name: old} = board, new) when is_binary(old) do
    new = String.trim(new)

    with {:ok, path} <- Storage.bid_path(board.storage, old),
         :ok <- Storage.check_unchanged(path, board.bid_text),
         :ok <- Storage.rename_bid(board.storage, old, new) do
      {:ok, %{board | bid_name: new}}
    end
  end

  @doc "Whether the board holds job changes with no bid file to go to."
  def job_pending?(%__MODULE__{bid_name: nil} = board) do
    {_checklist, bid} = parts(board)
    Json.encode(bid) != Json.encode(Files.empty())
  end

  def job_pending?(%__MODULE__{}), do: false

  defp join!(storage, checklist_text, bid_text, bid, options) do
    joined =
      checklist_text |> Files.decode!("The checklist file") |> Files.join!(bid, options)

    saved(%__MODULE__{
      storage: storage,
      document: joined.document,
      checklist_text: checklist_text,
      checklist_extras: joined.checklist_extras,
      orphan_count: joined.orphan_count,
      bid_text: bid_text
    })
  end

  # Takes the board as it stands for what its files hold.
  defp saved(board) do
    {_checklist, bid} = parts(board)
    %{board | saved: {bid, everything(board.document)}}
  end

  # Every task's uuid and every link's ends.
  defp everything(document) do
    tasks = Enum.map(document.tasks ++ document.templates, & &1.uuid)
    MapSet.new(tasks ++ Enum.map(document.links, &Edits.ends/1))
  end

  # The checklist's part, nil for a from-scratch bid, and the job's.
  defp parts(%__MODULE__{from_scratch: true} = board), do: {nil, Document.to_json(board.document)}
  defp parts(%__MODULE__{} = board), do: Files.split(board.document, board.checklist_extras)

  defp bid_path(%__MODULE__{bid_name: nil}), do: nil

  defp bid_path(%__MODULE__{} = board) do
    {:ok, path} = Storage.bid_path(board.storage, board.bid_name)
    path
  end

  # Git on Windows may hand the file back with CRLF line endings.
  defp same?(old, new), do: String.replace(old, "\r\n", "\n") == new

  defp each_ok(items, check) do
    Enum.reduce_while(items, :ok, fn item, :ok ->
      case check.(item) do
        :ok -> {:cont, :ok}
        error -> {:halt, error}
      end
    end)
  end

  defp reading(read) do
    read.()
  rescue
    error in InvalidFileError -> {:error, error.message}
  end
end
