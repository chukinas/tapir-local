defmodule Tapir.Board.Loops do
  @moduledoc """
  The order the links set, read task to task: a tag-link runs from every task
  carrying its tag, and a box's links run to and from every task inside it. A
  loop is a way round that order back to where it started, and no edit may
  make one.
  """

  alias Tapir.Board.Edits

  @doc "Each task's next steps, by uuid: the tasks that come straight after it."
  def steps(document) do
    stands_for = stands_for(document)

    by_tag =
      for(task <- document.tasks, tag <- task.tags, do: {tag, task.uuid})
      |> Enum.group_by(&elem(&1, 0), &elem(&1, 1))

    for link <- document.links,
        source <- if(link.from, do: [link.from], else: Map.get(by_tag, link.from_tag, [])),
        from <- stands_for.(source),
        to <- stands_for.(link.to),
        from != to,
        reduce: %{} do
      steps -> Map.update(steps, from, MapSet.new([to]), &MapSet.put(&1, to))
    end
  end

  @doc "What a task's links stand for: the tasks inside it, or itself when it holds none."
  def stands_for(document) do
    members = document.tasks |> Enum.filter(& &1.group) |> Enum.group_by(& &1.group, & &1.uuid)
    &Map.get(members, &1, [&1])
  end

  @doc "Every task the order leads to from `uuids`, them included: `:later` or `:earlier`."
  def reach(steps, uuids, direction) do
    steps = if direction == :later, do: steps, else: backwards(steps)
    walk(uuids, steps, MapSet.new(uuids))
  end

  defp backwards(steps) do
    for {from, tos} <- steps, to <- tos, reduce: %{} do
      back -> Map.update(back, to, MapSet.new([from]), &MapSet.put(&1, from))
    end
  end

  defp walk([], _steps, seen), do: seen

  defp walk([uuid | rest], steps, seen) do
    next = steps |> Map.get(uuid, MapSet.new()) |> Enum.reject(&(&1 in seen))
    walk(next ++ rest, steps, Enum.into(next, seen))
  end

  @doc """
  The loop an edit from `before` to `changed` makes, as the uuids round it,
  first and last the same; nil when it makes none. A loop the file already
  held is no loop of the edit's, but a new step on it is.
  """
  def made(before, changed) do
    old = steps(before)
    new = steps(changed)

    Enum.find_value(new, fn {from, tos} ->
      Enum.find_value(tos, fn to ->
        if not MapSet.member?(Map.get(old, from, MapSet.new()), to) do
          if path = path(new, to, from), do: [from | path]
        end
      end)
    end)
  end

  @doc "Why an edit is refused for making a loop, naming the tasks round it."
  def problem(document, loop) do
    "that would make a loop: " <> Enum.map_join(loop, " → ", &Edits.name(document, &1)) <> "."
  end

  # The shortest way from `start` to `target` along the steps, or nil.
  defp path(steps, start, target), do: path([[start]], steps, target, MapSet.new([start]))

  defp path([], _steps, _target, _seen), do: nil
  defp path([[target | _] = path | _], _steps, target, _seen), do: Enum.reverse(path)

  defp path([[uuid | _] = path | rest], steps, target, seen) do
    next = steps |> Map.get(uuid, MapSet.new()) |> Enum.reject(&(&1 in seen))
    path(rest ++ Enum.map(next, &[&1 | path]), steps, target, Enum.into(next, seen))
  end
end
