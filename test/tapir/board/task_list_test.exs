defmodule Tapir.Board.TaskListTest do
  use ExUnit.Case, async: true

  alias Tapir.Board.{Document, Task, TaskList}

  defp sections(tasks), do: TaskList.sections(%Document{tasks: tasks})

  test "gathers tasks by temporary group, then box, then the rest" do
    sections =
      sections([
        %Task{uuid: "loose"},
        %Task{uuid: "gate", gate: true},
        %Task{uuid: "box", description: "Box"},
        %Task{uuid: "a", group: "box"},
        %Task{uuid: "parked", group: "box", temporary_group: "Waiting"}
      ])

    assert Enum.map(sections, &{&1.title, Enum.map(&1.tasks, fn task -> task.uuid end)}) ==
             [{"Waiting", ["parked"]}, {"Box", ["a"]}, {"Ungrouped", ["loose"]}]

    assert TaskList.progress(sections) == {0, 3}
  end

  test "a box is done by its own tick or by its tasks" do
    box = %Task{uuid: "box"}
    member = %Task{uuid: "a", group: "box"}

    assert [%{done: false, derived: false}] = sections([box, member])
    assert [%{done: true, derived: true}] = sections([box, %{member | done: true}])
    assert [%{done: true, derived: false}] = sections([%{box | done: true}, member])
  end
end
