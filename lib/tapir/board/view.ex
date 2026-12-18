defmodule Tapir.Board.View do
  @moduledoc """
  What the board shows of a document: which tasks, boxes and gates are on it,
  how each one stands, and the links between them. See "Derived state" in
  `docs/requirements.md`.

  Each node is a map. A temporary group is drawn as a box of its own, which
  has no task behind it.
  """

  alias Tapir.Board.{Document, Ranks}

  defstruct nodes: [],
            links: [],
            # how every task stands, shown or not, by uuid
            standings: %{},
            ranks_above: %{},
            snoozed_count: 0,
            finished_count: 0

  @temporary_box "temporary-group:"

  @doc "The id of the box a temporary group is drawn as."
  def temporary_box_id(name), do: @temporary_box <> name

  @doc """
  Options:

    * `:hide_done` - leave finished work off (default true)
    * `:hide_snoozed` - leave snoozed work off (default true)
  """
  def new(%Document{} = document, options \\ []) do
    hide_done? = Keyword.get(options, :hide_done, true)
    hide_snoozed? = Keyword.get(options, :hide_snoozed, true)

    nodes = document |> read_nodes() |> settle_done()
    links = read_links(document.links, nodes)
    nodes = settle_gates(nodes, links)

    asleep = if hide_snoozed?, do: ids(nodes, & &1.snoozed), else: MapSet.new()
    hidden = hidden(nodes, links, asleep, hide_done?)
    shown = Enum.reject(nodes, &(&1.id in hidden))

    open_members = Map.new(nodes, &{&1.id, Enum.reject(&1.members, fn id -> id in hidden end)})
    shown_ids = ids(shown)
    by_id = Map.new(nodes, &{&1.id, &1})
    links = Enum.filter(links, &drawn?(&1, by_id, shown_ids))
    linked = for link <- links, id <- [link.from, link.to], into: MapSet.new(), do: id

    %__MODULE__{
      nodes:
        shown
        |> drop_lone_gates(linked)
        |> Enum.map(&%{&1 | open_members: open_members[&1.id]}),
      links: links,
      standings: Map.new(nodes, &{&1.id, Map.take(&1, [:done, :done_by_members, :cleared])}),
      ranks_above: Ranks.above(document.tasks),
      snoozed_count: Enum.count(document.tasks, & &1.snooze_until),
      finished_count: Enum.count(nodes, &finished?/1)
    }
  end

  defp ids(nodes, keep? \\ fn _ -> true end) do
    for node <- nodes, keep?.(node), into: MapSet.new(), do: node.id
  end

  ## Reading

  defp read_nodes(document) do
    by_uuid = Map.new(document.tasks, &{&1.uuid, &1})
    holders = for task <- document.tasks, task.group, into: MapSet.new(), do: task.group
    ranked = Ranks.ranked(document.tasks)

    tasks =
      for task <- document.tasks do
        %{
          id: task.uuid,
          description: task.description,
          details: task.details,
          notes: task.notes,
          gate: task.gate,
          width: if(task.gate, do: 1, else: task.width),
          temporary: task.temporary,
          temporary_group: task.temporary_group,
          temporary_box: false,
          column: nil,
          # the box it is drawn in
          box:
            if(task.temporary_group, do: @temporary_box <> task.temporary_group, else: task.group),
          holds_tasks: task.uuid in holders,
          hide_when_cleared: task.hide_when_cleared,
          tags: task.tags,
          ticked: task.done,
          snoozed:
            task.snooze_until != nil or
              (task.group != nil and by_uuid[task.group].snooze_until != nil),
          ranked: task.uuid in ranked
        }
      end

    columns = Map.new(document.temporary_group_columns)

    temporary_boxes =
      for name <- tasks |> Enum.map(& &1.temporary_group) |> Enum.uniq() |> Enum.sort(), name do
        %{
          id: @temporary_box <> name,
          description: name,
          details: "",
          notes: "",
          gate: false,
          width: 1,
          temporary: false,
          temporary_group: nil,
          temporary_box: true,
          column: nil,
          box: nil,
          holds_tasks: true,
          hide_when_cleared: false,
          tags: [],
          ticked: false,
          snoozed: false,
          ranked: false
        }
      end

    nodes = tasks ++ temporary_boxes
    members = Enum.group_by(nodes, & &1.box, & &1.id)

    for node <- nodes do
      Map.merge(node, %{
        column: columns[node.temporary_group],
        members: Map.get(members, node.id, []),
        open_members: [],
        done: node.ticked,
        done_by_members: false,
        cleared: false,
        spent: false
      })
    end
  end

  # A box is done when it says so itself, or when everything in it is.
  defp settle_done(nodes) do
    ticked = ids(nodes, & &1.ticked)

    for node <- nodes do
      members_done? = node.members != [] and Enum.all?(node.members, &(&1 in ticked))

      %{
        node
        | done: node.ticked or members_done?,
          done_by_members: members_done? and not node.ticked
      }
    end
  end

  # A tag-link stands for one link from each task carrying its tag.
  defp read_links(links, nodes) do
    by_tag =
      for(node <- nodes, tag <- node.tags, do: {tag, node.id})
      |> Enum.group_by(&elem(&1, 0), &elem(&1, 1))

    Enum.flat_map(links, fn link ->
      sources = if link.from, do: [link.from], else: Map.get(by_tag, link.from_tag, [])
      Enum.map(sources, &%{from: &1, to: link.to, temporary: link.temporary, tag: link.from_tag})
    end)
  end

  ## Gates

  # A gate is cleared once it waits on something and all of it is finished; a
  # cleared gate counts as finished for the gates behind it. One waiting on a
  # loop never clears.
  defp settle_gates(nodes, links) do
    by_id = Map.new(nodes, &{&1.id, &1})
    before = Enum.group_by(links, & &1.to, & &1.from)
    later = Enum.group_by(links, & &1.from, & &1.to)
    waiting = Map.new(nodes, &{&1.id, length(Map.get(before, &1.id, []))})
    ready = for node <- nodes, waiting[node.id] == 0, do: node.id

    cleared = clear_gates(ready, waiting, MapSet.new(), by_id, before, later)
    finished? = &(by_id[&1].done or &1 in cleared)

    for node <- nodes do
      cleared? = node.id in cleared
      around = Map.get(before, node.id, []) ++ Map.get(later, node.id, [])

      spent? = cleared? and not node.hide_when_cleared and Enum.all?(around, finished?)
      %{node | cleared: cleared?, spent: spent?}
    end
  end

  defp clear_gates([], _waiting, cleared, _by_id, _before, _later), do: cleared

  defp clear_gates([id | rest], waiting, cleared, by_id, before, later) do
    waits = Map.get(before, id, [])

    cleared =
      if by_id[id].gate and waits != [] and
           Enum.all?(waits, &(by_id[&1].done or &1 in cleared)),
         do: MapSet.put(cleared, id),
         else: cleared

    {ready, waiting} =
      Enum.flat_map_reduce(Map.get(later, id, []), waiting, fn next, waiting ->
        left = waiting[next] - 1
        {if(left == 0, do: [next], else: []), Map.put(waiting, next, left)}
      end)

    clear_gates(ready ++ rest, waiting, cleared, by_id, before, later)
  end

  ## Hiding

  defp finished?(node), do: node.done or node.spent

  defp hidden(nodes, links, asleep, hide_done?) do
    finished = if hide_done?, do: ids(nodes, &finished?/1), else: MapSet.new()
    # a box whose every task is parked in a temporary group has nothing to draw
    emptied = ids(nodes, &(&1.holds_tasks and &1.members == []))
    awake = Enum.reject(nodes, &(&1.id in asleep))
    hidden = MapSet.union(finished, emptied)

    # With nothing left to show, show it all.
    all_hidden? = awake != [] and Enum.all?(awake, &(&1.id in hidden))
    hidden = if all_hidden?, do: asleep, else: MapSet.union(hidden, asleep)

    hidden = hide_members(hidden, nodes, hide_done?)

    hidden =
      nodes
      |> ids(fn node ->
        node.members != [] and Enum.all?(node.members, &(&1 in hidden)) and
          Enum.any?(node.members, &(&1 in asleep))
      end)
      |> MapSet.union(hidden)

    hidden =
      if hide_done? and not all_hidden? do
        before = Enum.group_by(links, & &1.to, & &1.from)
        hide_flagged_gates(hidden, Enum.filter(nodes, & &1.hide_when_cleared), before)
      else
        hidden
      end

    if awake != [] and Enum.all?(nodes, &(&1.id in hidden)), do: asleep, else: hidden
  end

  # A hidden box takes its tasks with it. Ticking a box closes it, but only
  # while finished work is hidden.
  defp hide_members(hidden, nodes, hide_done?) do
    for node <- nodes,
        node.id in hidden or (hide_done? and node.ticked),
        member <- node.members,
        into: hidden,
        do: member
  end

  # Repeated until it settles, so a chain of flagged gates folds away.
  defp hide_flagged_gates(hidden, gates, before) do
    more =
      ids(gates, fn gate ->
        waits = Map.get(before, gate.id, [])
        gate.id not in hidden and waits != [] and Enum.all?(waits, &(&1 in hidden))
      end)

    if MapSet.size(more) == 0,
      do: hidden,
      else: hidden |> MapSet.union(more) |> hide_flagged_gates(gates, before)
  end

  # Nothing comes before a task parked in a temporary group, and a box never
  # points at what it holds.
  defp drawn?(link, by_id, shown) do
    link.from in shown and link.to in shown and by_id[link.to].temporary_group == nil and
      by_id[link.from].box != link.to and by_id[link.to].box != link.from
  end

  # A gate with no link left on either side marks nothing.
  defp drop_lone_gates(nodes, linked) do
    case Enum.reject(nodes, &(&1.gate and &1.id not in linked)) do
      [] -> nodes
      kept -> kept
    end
  end
end
