defmodule Tapir.Board.Document do
  @moduledoc """
  A whole board read from JSON, checked against the "Rules on load" in
  `docs/requirements.md`, and written back to JSON.
  """

  alias Tapir.Board.{ChecklistItems, InvalidFileError, Json, Link, Ranks, Task}

  defstruct tasks: [],
            templates: [],
            links: [],
            # {group name, column} pairs
            temporary_group_columns: [],
            # the JSON read, kept so unknown top-level keys survive a save
            source: nil,
            dropped_link_count: 0,
            dropped_rank_count: 0

  @columns ["before", "next", "after"]

  ## Reading

  @doc """
  Reads a board. Raises `InvalidFileError` when it breaks a rule.

  Options:

    * `:today` - the local date that snoozes are measured against
    * `:checklist_groups` - the box the checklist file gives each task that
      sits in a temporary box, by uuid
  """
  def load!(json, options \\ []) do
    today = Keyword.get_lazy(options, :today, &today/0)
    checklist_groups = Keyword.get(options, :checklist_groups, %{})

    nodes = Json.get(json, "nodes")
    check_nodes!(nodes)

    scratch? = Json.get(json, "fromScratch") == true

    {templates, tasks} =
      nodes
      |> Enum.map(&read_task(&1, Date.to_iso8601(today), checklist_groups))
      |> Enum.map(&if(scratch? or &1.temporary, do: %{&1 | item_ids: []}, else: &1))
      |> Enum.split_with(& &1.template)

    tasks = fold_in_old_ranks(tasks)
    check_templates_hold_nothing!(tasks, templates)

    {tasks, holders} = settle_groups(tasks)
    {tasks, dropped_rank_count} = settle_ranks(tasks)
    check_rank_loops!(tasks)

    tasks =
      for task <- tasks do
        if task.gate or task.uuid in holders, do: %{task | temporary_group: nil}, else: task
      end

    {links, dropped_link_count} = read_links(Json.get(json, "edges"), tasks)

    %__MODULE__{
      tasks: tasks,
      templates: templates,
      links: links,
      temporary_group_columns: read_columns(Json.get(json, "tempGroupColumns"), tasks),
      source: json,
      dropped_link_count: dropped_link_count,
      dropped_rank_count: dropped_rank_count
    }
  end

  @doc "The local date. Tests can set another as `:today` in the config."
  def today do
    Application.get_env(:tapir, :today) || NaiveDateTime.to_date(NaiveDateTime.local_now())
  end

  defp check_nodes!(nodes) do
    nodes
    |> Enum.with_index()
    |> Enum.reduce(MapSet.new(), fn {node, index}, seen ->
      unless Json.object?(node), do: invalid!("nodes[#{index}] is not an object.")
      uuid = Json.get(node, "uuid")
      unless is_binary(uuid) and uuid != "", do: invalid!("nodes[#{index}] has no uuid.")
      if uuid in seen, do: invalid!("Duplicate uuid: #{uuid}")

      check_node!(node, uuid)
      MapSet.put(seen, uuid)
    end)
  end

  defp check_node!(node, uuid) do
    gate? = Json.get(node, "gate") == true
    template? = Json.get(node, "template") == true
    has? = &Json.has_key?(node, &1)

    if has?.("width") do
      if gate?, do: invalid!("Gate #{uuid} can't carry a width.")

      unless width(node) do
        invalid!("Task #{uuid} has width #{show(node, "width")} — it must be a positive integer.")
      end
    end

    if has?.("outrankedBy") or has?.("rank") do
      if gate?, do: invalid!("Gate #{uuid} can't carry a rank.")
      if template?, do: invalid!("Template #{uuid} can't carry a rank.")
    end

    if has?.("snoozeUntil") do
      if gate?, do: invalid!("Gate #{uuid} can't be snoozed.")
      if template?, do: invalid!("Template #{uuid} can't be snoozed.")

      unless date_text?(Json.get(node, "snoozeUntil")) do
        invalid!(
          "Task #{uuid} has snoozeUntil #{show(node, "snoozeUntil")} — it must be a YYYY-MM-DD date."
        )
      end
    end

    if has?.("outrankedBy") and not is_list(Json.get(node, "outrankedBy")) do
      invalid!(
        "Task #{uuid} has outrankedBy #{show(node, "outrankedBy")} — it must be a list of uuids."
      )
    end

    if template?, do: check_template!(node, uuid)
  end

  defp check_template!(node, uuid) do
    flags = for key <- ~w(gate done projectSpecific review), Json.get(node, key) == true, do: key
    names = for key <- ~w(group parent tempGroup), text(node, key) != "", do: key

    if flags ++ names != [] do
      invalid!("Template #{uuid} can't carry #{Enum.join(flags ++ names, ", ")}.")
    end
  end

  defp read_task(node, today, checklist_groups) do
    uuid = Json.get(node, "uuid")
    gate? = Json.get(node, "gate") == true
    snooze_until = Json.get(node, "snoozeUntil")

    %Task{
      uuid: uuid,
      description: text(node, "description"),
      done: not gate? and Json.get(node, "done") == true,
      gate: gate?,
      template: Json.get(node, "template") == true,
      temporary: Json.get(node, "projectSpecific") == true,
      group: group(node),
      checklist_group: Map.get(checklist_groups, uuid),
      temporary_group: temporary_group(node),
      notes: text(node, "notes"),
      details: text(node, "details"),
      item_ids: item_ids(node),
      pinned: Json.get(node, "pinned") == true,
      hide_when_cleared: gate? and Json.get(node, "hideWhenCleared") == true,
      tags: if(gate?, do: [], else: tags(Json.get(node, "tags"))),
      width: width(node) || 1,
      # ISO dates compare as plain strings; one already reached is awake
      snooze_until: if(is_binary(snooze_until) and snooze_until > today, do: snooze_until),
      outranked_by: Json.get(node, "outrankedBy", []),
      source: node
    }
  end

  @doc "The ids recorded for the items in a node's permanent note."
  def item_ids(node) do
    ids = Json.get(node, "itemIds")
    pairs = if Json.object?(ids), do: for({text, id} <- ids.values, is_binary(id), do: {text, id})
    node |> text("details") |> ChecklistItems.items(pairs || []) |> ChecklistItems.to_record()
  end

  @doc "The box a node sits in. `parent` is the old spelling of `group`."
  def group(node) do
    Enum.find([text(node, "group"), text(node, "parent")], &(&1 != ""))
  end

  # `review: true` is the old spelling of a temporary group called "Review".
  defp temporary_group(node) do
    case String.trim(text(node, "tempGroup")) do
      "" -> if Json.get(node, "review") == true, do: "Review"
      name -> name
    end
  end

  defp tags(tags) when is_list(tags) do
    tags
    |> Enum.filter(&is_binary/1)
    |> Enum.map(&String.trim/1)
    |> Enum.reject(&(&1 == ""))
    |> Enum.uniq()
  end

  defp tags(_), do: []

  defp width(node) do
    case Json.get(node, "width") do
      width when is_integer(width) and width > 0 -> width
      width when is_float(width) and width >= 1 and trunc(width) == width -> trunc(width)
      _ -> nil
    end
  end

  defp date_text?(value), do: is_binary(value) and value =~ ~r/\A\d{4}-\d{2}-\d{2}\z/

  defp text(node, key) do
    case Json.get(node, key) do
      value when is_binary(value) -> value
      _ -> ""
    end
  end

  # `rank`, a sortable key, is the old spelling of `outrankedBy`: the tasks
  # carrying one form a single chain, each directly below the one before it.
  defp fold_in_old_ranks(tasks) do
    above =
      tasks
      |> Enum.filter(&is_binary(Json.get(&1.source, "rank")))
      |> Enum.sort_by(&{Json.get(&1.source, "rank"), &1.uuid})
      |> Enum.map(& &1.uuid)
      |> Enum.chunk_every(2, 1, :discard)
      |> Map.new(fn [upper, lower] -> {lower, [upper]} end)

    for task <- tasks do
      %{task | outranked_by: task.outranked_by ++ Map.get(above, task.uuid, [])}
    end
  end

  defp check_templates_hold_nothing!(tasks, templates) do
    template_uuids = MapSet.new(templates, & &1.uuid)

    for %{group: group} = task <- tasks, group in template_uuids do
      invalid!("Task #{task.uuid} sits inside template #{group} — templates hold nothing.")
    end
  end

  # Nesting goes one level deep, and gates stay out of it either way. A task
  # whose box isn't there goes back to the one the checklist file gives it.
  defp settle_groups(tasks) do
    by_uuid = Map.new(tasks, &{&1.uuid, &1})

    can_hold? = fn group, task ->
      holder = by_uuid[group]
      holder != nil and holder.uuid != task.uuid and not holder.gate and not task.gate
    end

    tasks =
      for task <- tasks do
        checklist_group = if can_hold?.(task.checklist_group, task), do: task.checklist_group
        group = if can_hold?.(task.group, task), do: task.group, else: checklist_group
        %{task | group: group, checklist_group: checklist_group}
      end

    holders = for %{group: group} when group != nil <- tasks, into: MapSet.new(), do: group

    tasks =
      for task <- tasks do
        if task.uuid in holders, do: %{task | group: nil, checklist_group: nil}, else: task
      end

    {tasks, holders}
  end

  defp settle_ranks(tasks) do
    by_uuid = Map.new(tasks, &{&1.uuid, &1})

    Enum.map_reduce(tasks, 0, fn task, dropped ->
      {kept, bad} =
        Enum.split_with(task.outranked_by, fn uuid ->
          upper = is_binary(uuid) && by_uuid[uuid]

          upper && upper.uuid != task.uuid && not upper.gate && task.group != uuid &&
            upper.group != task.uuid
        end)

      {%{task | outranked_by: Enum.uniq(kept)}, dropped + length(bad)}
    end)
  end

  defp check_rank_loops!(tasks) do
    above = Ranks.above(tasks)

    for task <- tasks, task.uuid in above[task.uuid] do
      invalid!("Task #{task.uuid} is ranked above itself through a loop of ranks.")
    end
  end

  defp read_links(edges, tasks) do
    uuids = MapSet.new(tasks, & &1.uuid)

    {links, _seen, dropped} =
      edges
      |> Enum.with_index()
      |> Enum.reduce({[], MapSet.new(), 0}, fn {edge, index}, {links, seen, dropped} ->
        unless Json.object?(edge), do: invalid!("edges[#{index}] is not an object.")
        link = read_link(edge)
        key = {link.from, link.from_tag, link.to}

        if valid_link?(link, uuids) and key not in seen do
          {[link | links], MapSet.put(seen, key), dropped}
        else
          {links, seen, dropped + 1}
        end
      end)

    {Enum.reverse(links), dropped}
  end

  defp read_link(edge) do
    from = text(edge, "from")
    from_tag = String.trim(text(edge, "fromTag"))

    %Link{
      from: if(from != "", do: from),
      from_tag: if(from_tag != "", do: from_tag),
      to: Json.get(edge, "to"),
      temporary: Json.get(edge, "temp") == true,
      source: edge
    }
  end

  defp valid_link?(%Link{from: nil, from_tag: nil}, _uuids), do: false
  defp valid_link?(%Link{from: nil, to: to}, uuids), do: to in uuids

  defp valid_link?(%Link{from: from, from_tag: nil, to: to}, uuids) do
    from != to and from in uuids and to in uuids
  end

  defp valid_link?(_both, _uuids), do: false

  defp read_columns(columns, tasks) do
    for name <- temporary_group_names(tasks),
        Json.object?(columns),
        column = Json.get(columns, name),
        column in @columns do
      {name, column}
    end
  end

  defp temporary_group_names(tasks) do
    tasks |> Enum.map(& &1.temporary_group) |> Enum.reject(&is_nil/1) |> Enum.uniq()
  end

  ## Editing

  @doc "Marks a task done or open. Finishing a snoozed task ends its snooze."
  def set_done(%__MODULE__{} = document, uuid, done?) do
    tasks =
      Enum.map(document.tasks, fn
        %Task{uuid: ^uuid, gate: false} = task when done? ->
          %{task | done: true, snooze_until: nil}

        %Task{uuid: ^uuid, gate: false} = task ->
          %{task | done: false}

        task ->
          task
      end)

    %{document | tasks: tasks}
  end

  @doc "Ends every snooze that is due by `today`. Returns how many there were too."
  def wake(%__MODULE__{} = document, today \\ today()) do
    today = Date.to_iso8601(today)
    due? = &(&1.snooze_until != nil and &1.snooze_until <= today)

    tasks = Enum.map(document.tasks, &if(due?.(&1), do: %{&1 | snooze_until: nil}, else: &1))
    {%{document | tasks: tasks}, Enum.count(document.tasks, due?)}
  end

  @doc """
  Reads an edited board back through the rules on load, so it ends up as it
  would after a save. Raises `InvalidFileError` when it breaks one.
  """
  def settle!(%__MODULE__{} = document) do
    checklist_groups =
      for task <- document.tasks, task.checklist_group, into: %{} do
        {task.uuid, task.checklist_group}
      end

    document |> to_json() |> load!(checklist_groups: checklist_groups)
  end

  ## Writing

  @doc "The whole board as one JSON object."
  def to_json(%__MODULE__{} = document) do
    names = temporary_group_names(document.tasks)
    columns = Enum.filter(document.temporary_group_columns, fn {name, _} -> name in names end)

    (document.source || Json.object())
    |> Json.drop(["outOfScope", "tempGroupColumns"])
    |> Json.put_if("tempGroupColumns", Json.object(columns), columns != [])
    |> Json.put("nodes", Enum.map(document.tasks ++ document.templates, &task_json/1))
    |> Json.put("edges", Enum.map(document.links, &link_json/1))
  end

  # Fields at their default are left out, and old spellings are dropped.
  defp task_json(%Task{} = task) do
    plain? = not task.gate and not task.template

    (task.source || Json.object())
    |> Json.put("uuid", task.uuid)
    |> Json.put("description", task.description)
    |> Json.drop(~w(category difficulty parent review outOfScope focus landmark rank))
    |> Json.put_if("template", true, task.template)
    |> Json.put_if("tags", task.tags, task.tags != [])
    |> Json.put_if("done", true, task.done and not task.gate)
    |> Json.put_if("gate", true, task.gate)
    |> Json.put_if("group", task.group, task.group != nil)
    |> Json.put_if("tempGroup", task.temporary_group, task.temporary_group != nil)
    |> Json.put_if("projectSpecific", true, task.temporary)
    |> Json.put_if("notes", task.notes, task.notes != "")
    |> Json.put_if("details", task.details, task.details != "")
    |> Json.put_if("itemIds", Json.object(task.item_ids), task.item_ids != [])
    |> Json.put_if("pinned", true, task.pinned)
    |> Json.put_if("hideWhenCleared", true, task.hide_when_cleared and task.gate)
    |> Json.put_if("width", task.width, task.width > 1 and not task.gate)
    |> Json.put_if("snoozeUntil", task.snooze_until, task.snooze_until != nil and plain?)
    |> Json.put_if("outrankedBy", task.outranked_by, task.outranked_by != [] and plain?)
  end

  defp link_json(%Link{} = link) do
    (link.source || Json.object())
    |> Json.put_if("fromTag", link.from_tag, link.from_tag != nil)
    |> Json.put_if("from", link.from, link.from != nil)
    |> Json.put("to", link.to)
    |> Json.put_if("temp", true, link.temporary)
  end

  defp show(node, key), do: Jason.encode!(Json.get(node, key))

  defp invalid!(message), do: raise(InvalidFileError, message)
end
