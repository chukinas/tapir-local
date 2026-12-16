defmodule Tapir.Board.Ranks do
  @moduledoc """
  Ranks are pairs: each task lists those ranked directly above it, and pairs
  join into chains. A group's ranks pass to the tasks it holds: a member takes
  on its group's own pairs, and a pair naming a group names its members too.
  """

  @doc "For each task, every task ranked above it, directly or through a chain."
  def above(tasks) do
    by_uuid = Map.new(tasks, &{&1.uuid, &1})
    members = Enum.group_by(tasks, & &1.group, & &1.uuid)

    direct =
      Map.new(tasks, fn task ->
        group_ranks = if task.group, do: by_uuid[task.group].outranked_by, else: []
        uppers = Enum.flat_map(task.outranked_by ++ group_ranks, &[&1 | Map.get(members, &1, [])])
        {task.uuid, uppers}
      end)

    Map.new(direct, fn {uuid, uppers} -> {uuid, follow(uppers, direct, MapSet.new())} end)
  end

  @doc "The tasks in any pair, and those whose group is in one."
  def ranked(tasks) do
    paired =
      for task <- tasks, task.outranked_by != [], into: MapSet.new(), do: task.uuid

    paired = tasks |> Enum.flat_map(& &1.outranked_by) |> Enum.into(paired)

    for task <- tasks,
        task.uuid in paired or task.group in paired,
        into: MapSet.new(),
        do: task.uuid
  end

  defp follow([], _direct, seen), do: seen

  defp follow([uuid | rest], direct, seen) do
    if uuid in seen,
      do: follow(rest, direct, seen),
      else: follow(direct[uuid] ++ rest, direct, MapSet.put(seen, uuid))
  end
end
