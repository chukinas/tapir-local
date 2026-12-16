defmodule Tapir.Board.Task do
  @moduledoc """
  One node of a board: a task, a group holding tasks, a gate or a template.

  `group` is the box the task sits in on this job. While that is a temporary
  box, `checklist_group` is the box the checklist file puts it in.
  `source` is the node as read, kept so unknown fields survive a save.
  """

  @enforce_keys [:uuid]
  defstruct [
    :uuid,
    :group,
    :checklist_group,
    :temporary_group,
    :snooze_until,
    :source,
    description: "",
    done: false,
    gate: false,
    template: false,
    temporary: false,
    notes: "",
    details: "",
    pinned: false,
    hide_when_cleared: false,
    tags: [],
    width: 1,
    outranked_by: []
  ]
end
