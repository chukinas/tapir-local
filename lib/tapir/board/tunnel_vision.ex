defmodule Tapir.Board.TunnelVision do
  @moduledoc """
  The rules of Tunnel Vision: which tasks can be picked, the order of the
  picked tasks on the Tunnel Vision screen, and Group Tunnel Vision's narrowed
  board. See "Tunnel Vision" in `docs/requirements.md`.

  A pick is a list of up to three task uuids, in pick order.
  """

  alias Tapir.Board.{Document, Edits, Layout, Task, View}

  @most 3

  def most, do: @most

  @doc "Whether a task can be picked: a task holding no box, never a gate."
  def pickable?(document, uuid) do
    case Edits.task(document, uuid) do
      %Task{gate: false} -> Edits.members(document, uuid) == []
      _ -> false
    end
  end

  @doc "The pick without the tasks that left the board or can't be picked."
  def keep(document, pick), do: Enum.filter(pick, &pickable?(document, &1))

  @doc "Adds a task to the pick, or takes it back out."
  def toggle(pick, uuid) do
    cond do
      uuid in pick -> List.delete(pick, uuid)
      length(pick) < @most -> pick ++ [uuid]
      true -> pick
    end
  end

  @doc """
  The pick with a task first: the others keep their order behind it, and the
  last drops out past three.
  """
  def put_first(pick, uuid), do: Enum.take([uuid | List.delete(pick, uuid)], @most)

  @doc "The picked tasks as the screen stacks them: the open ones, then the completed ones."
  def stacked(document, pick) do
    tasks = document |> keep(pick) |> Enum.map(&Edits.task(document, &1))
    {done, open} = Enum.split_with(tasks, & &1.done)
    open ++ done
  end

  @doc """
  The pick once a task on the screen is ticked or unticked: a ticked task goes
  below every completed one, an unticked one just above them.
  """
  def after_done(document, pick, uuid, done?) do
    rest = List.delete(pick, uuid)

    if done? do
      rest ++ [uuid]
    else
      {open, done} = rest |> keep_order(document) |> Enum.split_with(&(not done?(document, &1)))
      open ++ [uuid | done]
    end
  end

  @doc """
  Swaps a card with the one above (-1) or below (1) it among cards of its own
  kind, open or completed. The pick follows the cards' new order.
  """
  def move(document, pick, uuid, by) when by in [-1, 1] do
    order = document |> stacked(pick) |> Enum.map(& &1.uuid)
    index = Enum.find_index(order, &(&1 == uuid))
    at = index && index + by
    other = at && at >= 0 && Enum.at(order, at)

    if other && done?(document, other) == done?(document, uuid) do
      order |> List.replace_at(index, other) |> List.replace_at(index + by, uuid)
    else
      order
    end
  end

  @doc "Whether a card can move up (-1) or down (1)."
  def can_move?(document, pick, uuid, by),
    do: move(document, pick, uuid, by) != stacked_uuids(document, pick)

  defp stacked_uuids(document, pick), do: document |> stacked(pick) |> Enum.map(& &1.uuid)

  # Open first, as the screen shows them.
  defp keep_order(pick, document) do
    {done, open} = Enum.split_with(pick, &done?(document, &1))
    open ++ done
  end

  defp done?(document, uuid), do: Edits.task(document, uuid).done

  @doc """
  The task the scratchpad becomes: open, temporary, named for when it was
  saved, its text in the per-job note.
  """
  def scratchpad_task(text, %NaiveDateTime{} = now) do
    stamp = Calendar.strftime(now, "%Y-%m-%d %H:%M")

    %Task{
      uuid: Edits.new_uuid(),
      description: "Scratchpad " <> stamp,
      notes: text,
      temporary: true
    }
  end

  ## Group Tunnel Vision

  @doc "Whether Group Tunnel Vision can open on a task: one holding a box."
  def group?(%Document{} = document, uuid) do
    match?(%Task{gate: false}, Edits.task(document, uuid)) and Edits.members(document, uuid) != []
  end

  @doc """
  The board narrowed to one box and the tasks shown inside it, from the view
  and layout of the whole board. The tasks keep their columns' order, with
  empty columns closed up, and the Next Up Band stays on its column when the
  box reaches it. Nil when the box isn't shown or holds nothing shown.
  """
  def group_layout(%View{} = view, %Layout{} = whole, uuid) do
    with %{open_members: [_ | _] = members} = box <- Enum.find(view.nodes, &(&1.id == uuid)) do
      ids = MapSet.new([uuid | members])
      layers = Map.new(whole.nodes, &{&1.id, &1.layer})
      used = members |> Enum.map(&layers[&1]) |> Enum.uniq() |> Enum.sort()
      closed_up = used |> Enum.with_index() |> Map.new()
      columns = Map.new(members, &{&1, closed_up[layers[&1]]})

      narrowed = %View{
        view
        | nodes: [box | Enum.filter(view.nodes, &(&1.id in members))],
          links: Enum.filter(view.links, &(&1.from in ids and &1.to in ids))
      }

      Layout.new(narrowed,
        columns: columns,
        band_column: closed_up[Layout.band_column(whole)]
      )
    else
      _ -> nil
    end
  end
end
