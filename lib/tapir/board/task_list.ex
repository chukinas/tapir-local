defmodule Tapir.Board.TaskList do
  @moduledoc """
  A board read as a plain list: its tasks in sections, one per temporary
  group and one per box, then the tasks in neither. Gates are left out.
  """

  alias Tapir.Board.{Document, Task}

  @doc """
  The sections holding any tasks. `box` is the task a section's box is, or nil.
  A box is `done` when it says so itself or when every task in it is done.
  """
  def sections(%Document{tasks: tasks}) do
    holders = holders(tasks)
    items = Enum.reject(tasks, &(&1.gate or &1.uuid in holders))
    by_temporary_group = Enum.group_by(items, & &1.temporary_group)
    by_box = by_temporary_group |> Map.get(nil, []) |> Enum.group_by(& &1.group)

    temporary =
      by_temporary_group
      |> Map.delete(nil)
      |> Enum.sort_by(fn {name, _} -> String.downcase(name) end)
      |> Enum.map(fn {name, tasks} -> section("temporary-" <> name, name, nil, tasks) end)

    boxes =
      for box <- tasks, members = by_box[box.uuid] do
        section("box-" <> box.uuid, box.description, box, members)
      end

    ungrouped = by_box |> Map.get(nil, []) |> then(&section("ungrouped", "Ungrouped", nil, &1))
    Enum.reject(temporary ++ boxes ++ [ungrouped], &(&1.tasks == []))
  end

  @doc "How many tasks are done, and how many there are, leaving out boxes and gates."
  def progress(sections) do
    tasks = Enum.flat_map(sections, & &1.tasks)
    {Enum.count(tasks, & &1.done), length(tasks)}
  end

  defp holders(tasks) do
    for %Task{group: group} when group != nil <- tasks, into: MapSet.new(), do: group
  end

  defp section(id, title, box, tasks) do
    all_done? = Enum.all?(tasks, & &1.done)

    %{
      id: id,
      title: title,
      box: box,
      tasks: tasks,
      done: all_done? or (box != nil and box.done),
      # finished by its contents alone, so there is nothing of its own to untick
      derived: all_done? and not (box != nil and box.done)
    }
  end
end
