defmodule Tapir.Board.Edits do
  @moduledoc """
  The changes a board can take. Each takes a document and returns the changed
  one, or `{:error, message}` when the change isn't allowed. An edit to a task
  that isn't there changes nothing. Make them through `Tapir.Board.edit/2`.
  """

  alias Tapir.Board.{ChecklistItems, Document, Link, Loops, Task}

  ## Looking things up

  def task(%Document{} = document, uuid), do: Enum.find(document.tasks, &(&1.uuid == uuid))

  def members(document, uuid), do: Enum.filter(document.tasks, &(&1.group == uuid))

  @doc "Every tag a task or template carries, sorted."
  def tags(document) do
    (document.tasks ++ document.templates)
    |> Enum.flat_map(& &1.tags)
    |> Enum.uniq()
    |> Enum.sort_by(&String.downcase/1)
  end

  def tag_count(document, tag), do: Enum.count(document.tasks, &(tag in &1.tags))

  @doc "A task's description in quotes, cut short."
  def name(document, uuid) do
    description =
      case task(document, uuid) do
        nil -> ""
        task -> task.description
      end

    if String.length(description) > 34,
      do: "“" <> String.slice(description, 0, 33) <> "…”",
      else: "“" <> description <> "”"
  end

  ## Tasks

  @doc "A random (version 4) uuid."
  def new_uuid do
    <<a::48, _::4, b::12, _::2, c::62>> = :crypto.strong_rand_bytes(16)
    hex = Base.encode16(<<a::48, 4::4, b::12, 2::2, c::62>>, case: :lower)

    [{0, 8}, {8, 4}, {12, 4}, {16, 4}, {20, 12}]
    |> Enum.map_join("-", fn {start, length} -> binary_part(hex, start, length) end)
  end

  def add_task(document, %Task{} = task) do
    %{document | tasks: document.tasks ++ [%{task | description: one_line(task.description)}]}
  end

  def set_description(document, uuid, text) do
    case one_line(text) do
      "" -> document
      text -> update(document, uuid, &%{&1 | description: text})
    end
  end

  def set_notes(document, uuid, text) do
    update(document, uuid, &%{&1 | notes: String.trim_trailing(text)})
  end

  def set_details(document, uuid, text) do
    text = String.trim_trailing(text)

    update(document, uuid, fn task ->
      %{task | details: text, item_ids: ChecklistItems.carry(task.details, task.item_ids, text)}
    end)
  end

  @doc "Ticks or unticks the checklist item on a line of `:notes` or `:details`."
  def toggle_item(document, uuid, field, line) when field in [:notes, :details] do
    update(document, uuid, fn task ->
      Map.update!(task, field, &ChecklistItems.toggle(&1, line))
    end)
  end

  def set_temporary(document, uuid, temporary?) do
    update(document, uuid, &%{&1 | temporary: temporary?})
  end

  def set_hide_when_cleared(document, uuid, hide?) do
    update(document, uuid, &%{&1 | hide_when_cleared: hide? and &1.gate})
  end

  def set_width(document, uuid, width) when is_integer(width) and width > 0 do
    update(document, uuid, &if(&1.gate, do: &1, else: %{&1 | width: width}))
  end

  @longest_snooze 9999
  def longest_snooze, do: @longest_snooze

  @doc "Snoozes a task or box until that many midnights from now."
  def snooze(document, uuid, days) when days in 1..@longest_snooze do
    until = Document.today() |> Date.add(days) |> Date.to_iso8601()
    update(document, uuid, &if(&1.gate, do: &1, else: %{&1 | snooze_until: until}))
  end

  def end_snooze(document, uuid), do: update(document, uuid, &%{&1 | snooze_until: nil})

  def add_tag(document, uuid, tag) do
    tag = one_line(tag)

    document
    |> update(uuid, fn task ->
      if tag == "" or task.gate or tag in task.tags,
        do: task,
        else: %{task | tags: task.tags ++ [tag]}
    end)
    |> unless_loop(document)
  end

  def remove_tag(document, uuid, tag) do
    update(document, uuid, &%{&1 | tags: List.delete(&1.tags, tag)})
  end

  @doc "Turns a task into a gate or back. A gate holds nothing a task does."
  def set_gate(document, uuid, true) do
    document
    |> unrank(uuid)
    |> update(uuid, fn task ->
      %{
        task
        | gate: true,
          done: false,
          width: 1,
          tags: [],
          group: nil,
          checklist_group: nil,
          temporary_group: nil,
          snooze_until: nil
      }
    end)
  end

  def set_gate(document, uuid, false), do: update(document, uuid, &%{&1 | gate: false})

  ## Boxes

  @doc "Why a task can't go in a box, or nil when it can."
  def group_problem(document, uuid, box) do
    task = task(document, uuid)
    holder = task(document, box)

    cond do
      uuid == box -> "a task can't hold itself."
      task == nil or holder == nil -> "that task isn't here any more."
      task.gate or holder.gate -> "gates can't go in boxes or hold tasks."
      holder.group -> name(document, box) <> " is already inside a box, and boxes go one deep."
      members(document, uuid) != [] -> name(document, uuid) <> " holds tasks of its own."
      true -> loop_problem(document, update(document, uuid, &%{&1 | group: box}))
    end
  end

  @doc """
  Puts a task in a box, or takes it out with nil. A checklist task in a
  temporary box still belongs to its permanent one, and goes back there when
  taken out.
  """
  def set_group(document, uuid, nil) do
    update(document, uuid, &%{&1 | group: &1.checklist_group, checklist_group: nil})
  end

  def set_group(document, uuid, box) do
    case group_problem(document, uuid, box) do
      nil ->
        temporary_box? = task(document, box).temporary

        update(document, uuid, fn task ->
          permanent = task.checklist_group || permanent_group(document, task)

          %{
            task
            | group: box,
              checklist_group: if(temporary_box? and not task.temporary, do: permanent)
          }
        end)

      problem ->
        {:error, sentence(problem)}
    end
  end

  defp permanent_group(document, %Task{group: group}) do
    if group && not task(document, group).temporary, do: group
  end

  ## Links

  @doc """
  Why each task can't be linked before (`:before`) or after (`:after`) a
  task, by uuid. Those that can are left out.
  """
  def link_problems(document, uuid, side) do
    anchor = task(document, uuid)

    stands_for = Loops.stands_for(document)
    reach = &Loops.reach(Loops.steps(document), stands_for.(uuid), &1)

    # A link from `other` before the task loops when the task already leads
    # to it, and one after it loops when it already leads to the task.
    {linked, beyond} =
      case side do
        :before -> {for(link <- document.links, link.to == uuid, do: link.from), reach.(:later)}
        :after -> {for(link <- document.links, link.from == uuid, do: link.to), reach.(:earlier)}
      end

    for other <- document.tasks,
        problem = link_problem(document, anchor, other, linked, beyond, stands_for),
        into: %{},
        do: {other.uuid, problem}
  end

  defp link_problem(_document, nil, _other, _linked, _beyond, _stands_for),
    do: "that task isn't here any more."

  defp link_problem(document, anchor, other, linked, beyond, stands_for) do
    cond do
      other.uuid == anchor.uuid ->
        "a task can't depend on itself."

      other.group == anchor.uuid or anchor.group == other.uuid ->
        "a box and the task inside it don't need a link between them."

      other.uuid in linked ->
        "that link already exists."

      Enum.any?(stands_for.(other.uuid), &(&1 in beyond)) ->
        "that would make a loop: #{name(document, other.uuid)} already comes " <>
          "on the other side of #{name(document, anchor.uuid)}."

      true ->
        nil
    end
  end

  @doc "Links `other` before or after a task."
  def add_link(document, uuid, side, other, temporary?) do
    cond do
      task(document, other) == nil ->
        {:error, "That task isn't here any more."}

      problem = link_problems(document, uuid, side)[other] ->
        {:error, sentence(problem)}

      true ->
        {from, to} = if side == :before, do: {other, uuid}, else: {uuid, other}
        put_links(document, [%Link{from: from, to: to, temporary: temporary?}])
    end
  end

  @doc "Makes every task carrying a tag a prerequisite."
  def add_tag_link(document, uuid, tag, temporary?) do
    tag = one_line(tag)

    cond do
      tag == "" or task(document, uuid) == nil -> document
      tag_linked?(document, uuid, tag) -> {:error, "That tag-link already exists."}
      true -> document |> put_tag_link(uuid, tag, temporary?) |> unless_loop(document)
    end
  end

  @doc "Why a tag can't be linked before a task, or nil when it can."
  def tag_link_problem(document, uuid, tag) do
    loop_problem(document, put_tag_link(document, uuid, tag, false))
  end

  defp put_tag_link(document, uuid, tag, temporary?) do
    put_links(document, [%Link{from_tag: tag, to: uuid, temporary: temporary?}])
  end

  def tag_linked?(document, uuid, tag) do
    Enum.any?(document.links, fn link ->
      link.to == uuid and link.from_tag != nil and
        String.downcase(link.from_tag) == String.downcase(tag)
    end)
  end

  @doc "A new task linked before or after another, in the same boxes as it."
  def add_linked_task(document, %Task{} = task, uuid, side, temporary?) do
    case task(document, uuid) do
      nil ->
        {:error, "That task isn't here any more."}

      anchor ->
        task = %{task | group: anchor.group, temporary_group: anchor.temporary_group}
        document |> add_task(task) |> add_link(uuid, side, task.uuid, temporary?)
    end
  end

  @doc "Finds a link by its ends: `{from, from_tag, to}`."
  def link(document, ends), do: Enum.find(document.links, &(ends(&1) == ends))

  def ends(%Link{} = link), do: {link.from, link.from_tag, link.to}

  def remove_link(document, ends) do
    %{document | links: Enum.reject(document.links, &(ends(&1) == ends))}
  end

  def set_link_temporary(document, ends, temporary?) do
    links =
      for link <- document.links do
        if ends(link) == ends, do: %{link | temporary: temporary?}, else: link
      end

    %{document | links: links}
  end

  defp put_links(document, links), do: %{document | links: document.links ++ links}

  ## Deleting

  @doc """
  Deletes a task. What came before it is linked to what came after it, the
  ranks through it hold, and anything inside it comes out.
  """
  def delete(document, uuid) do
    bridges = bridges(document, uuid)
    document = unrank(document, uuid)

    tasks =
      for task <- document.tasks, task.uuid != uuid do
        if task.group == uuid,
          do: %{task | group: task.checklist_group, checklist_group: nil},
          else: task
      end

    links = Enum.reject(document.links, &(&1.from == uuid or &1.to == uuid))
    put_links(%{document | tasks: tasks, links: links}, bridges)
  end

  @doc "What deleting a task will do, such as “Delete, freeing 2 nested tasks”."
  def delete_summary(document, uuid) do
    members = length(members(document, uuid))
    {incoming, outgoing} = around(document, uuid)
    links = length(incoming) + length(outgoing)

    cond do
      members > 0 ->
        "Delete, freeing #{count(members, "nested task")}"

      bridges(document, uuid) != [] ->
        "Delete, rejoining #{count(length(incoming), "parent")} to " <>
          count(length(outgoing), "child", "children")

      links > 0 ->
        "Delete task and #{count(links, "link")}"

      true ->
        "Delete task"
    end
  end

  def count(number, one, many \\ nil)
  def count(1, one, _many), do: "1 #{one}"
  def count(number, one, many), do: "#{number} #{many || one <> "s"}"

  # A link that belongs to this job, on either side, makes a bridge that does.
  defp bridges(document, uuid) do
    {incoming, outgoing} = around(document, uuid)
    existing = MapSet.new(document.links, &ends/1)
    deleted = task(document, uuid)

    for before <- incoming, later <- outgoing, reduce: [] do
      bridges ->
        bridge = %Link{
          from: before.from,
          from_tag: before.from_tag,
          to: later.to,
          temporary: deleted.temporary or before.temporary or later.temporary
        }

        if needless?(document, bridge) or ends(bridge) in existing or
             Enum.any?(bridges, &(ends(&1) == ends(bridge))),
           do: bridges,
           else: bridges ++ [bridge]
    end
  end

  # A task never links to itself, or to the box it sits in.
  defp needless?(document, %Link{from: from, to: to}) do
    from != nil and
      (from == to or task(document, from).group == to or task(document, to).group == from)
  end

  # The links into a task, and those out of it: its tags' links included.
  defp around(document, uuid) do
    tags = if task = task(document, uuid), do: task.tags, else: []

    {Enum.filter(document.links, &(&1.to == uuid)),
     Enum.filter(document.links, fn link ->
       link.to != uuid and (link.from == uuid or (link.from_tag != nil and link.from_tag in tags))
     end)}
  end

  # Takes a task out of every rank, ranking those above it over those below.
  defp unrank(document, uuid) do
    above = if task = task(document, uuid), do: task.outranked_by, else: []

    tasks =
      for task <- document.tasks do
        cond do
          task.uuid == uuid ->
            %{task | outranked_by: []}

          uuid in task.outranked_by ->
            kept = List.delete(task.outranked_by, uuid)
            %{task | outranked_by: Enum.uniq(kept ++ List.delete(above, task.uuid))}

          true ->
            task
        end
      end

    %{document | tasks: tasks}
  end

  ## Helpers

  ## Temporary groups

  @doc "The names of the temporary groups in use: Review first, then the rest in order."
  def temporary_groups(document) do
    document.tasks
    |> Enum.map(& &1.temporary_group)
    |> Enum.reject(&is_nil/1)
    |> Enum.uniq()
    |> Enum.sort_by(&{&1 != "Review", String.downcase(&1), &1})
  end

  def parked(document, name), do: Enum.filter(document.tasks, &(&1.temporary_group == name))

  @doc "Parks a task in the temporary group of that name, or takes it out with nil."
  def park(document, uuid, name) do
    name = name && one_line(name)

    cond do
      name == "" -> document
      name && members(document, uuid) != [] -> {:error, "A box can't go in a temporary group."}
      true -> update(document, uuid, &if(&1.gate, do: &1, else: %{&1 | temporary_group: name}))
    end
  end

  @doc """
  Renames a temporary group. Under a name already in use the two become one,
  in that group's column.
  """
  def rename_temporary_group(document, old, new) do
    new = one_line(new)

    if new in ["", old] do
      document
    else
      column = temporary_group_column(document, old)
      merges? = parked(document, new) != []

      tasks =
        for task <- document.tasks do
          if task.temporary_group == old, do: %{task | temporary_group: new}, else: task
        end

      document = set_temporary_group_column(%{document | tasks: tasks}, old, nil)
      if merges?, do: document, else: set_temporary_group_column(document, new, column)
    end
  end

  @doc "Where a temporary group sits: `before`, `next` or `after` the band, or nil for Auto."
  def temporary_group_column(document, name) do
    document.temporary_group_columns |> List.keyfind(name, 0, {name, nil}) |> elem(1)
  end

  def set_temporary_group_column(document, name, column)
      when column in [nil, "before", "next", "after"] do
    columns = List.keydelete(document.temporary_group_columns, name, 0)
    columns = if column, do: columns ++ [{name, column}], else: columns
    %{document | temporary_group_columns: columns}
  end

  defp update(document, uuid, change) do
    tasks = for task <- document.tasks, do: if(task.uuid == uuid, do: change.(task), else: task)
    %{document | tasks: tasks}
  end

  ## Loops

  defp loop_problem(document, changed) do
    if loop = Loops.made(document, changed), do: Loops.problem(document, loop)
  end

  defp unless_loop(changed, document) do
    if problem = loop_problem(document, changed), do: {:error, sentence(problem)}, else: changed
  end

  defp one_line(text), do: text |> String.split() |> Enum.join(" ")

  defp sentence(text) do
    {first, rest} = String.split_at(text, 1)
    String.upcase(first) <> rest
  end
end
