defmodule Tapir.Board.Events do
  @moduledoc """
  A bid file: what happened on one job, oldest first, one JSON object per
  line. Lines are only ever added. See "Bid events" in `docs/requirements.md`.

  `replay!/1` plays a file's lines into the bid as `Tapir.Board.Files` joins
  it, and `between/4` works out the events that lead from one such bid to
  another. An event is a `{name, [{key, value}]}` pair.
  """

  alias Tapir.Board.{Files, InvalidFileError, Json}

  # A field that holds one value, the event that sets it, the key its value
  # goes under, and the event that clears it.
  @values [
    {"snoozeUntil", "snoozed-until", "date", "woken"},
    {"group", "moved-into", "box", "moved-out"},
    {"tempGroup", "parked-in", "group", "unparked"}
  ]
  # A text or number, changed by one event. Null stands for none.
  @contents [
    {"description", "renamed", "description"},
    {"details", "permanent-note-changed", "text"},
    {"notes", "note-changed", "text"},
    {"width", "width-changed", "columns"}
  ]
  # A field that is on or off.
  @flags [
    {"pinned", "note-listed", "note-unlisted"},
    {"hideWhenCleared", "hidden-when-cleared", "shown-when-cleared"}
  ]
  # A field that lists things, added and taken away one by one.
  @lists [
    {"outrankedBy", "ranked-below", "unranked-below", "above"},
    {"tags", "tagged", "untagged", "tag"}
  ]

  # What a gate can't hold.
  @task_only ~w(done width tags group tempGroup snoozeUntil outrankedBy)
  # What a checklist task can hold on one job.
  @job_fields ~w(uuid done notes tempGroup snoozeUntil group outrankedBy detailsChecked)

  ## Reading and writing lines

  @doc """
  The bid a file's text leads to. Raises `InvalidFileError` when a line can't
  be read.
  """
  def replay!(text) do
    events =
      for {line, number} <- text |> String.split("\n") |> Enum.with_index(1),
          String.trim(line) != "",
          do: {number, read_line!(line, number)}

    case events do
      [{_, {"started", _} = started} | rest] ->
        rest |> Enum.reduce(start(started), &play_line!/2) |> to_json()

      _ ->
        raise InvalidFileError, "The bid file doesn't begin with a “started” event."
    end
  end

  defp read_line!(line, number) do
    with {:ok, json} <- Json.decode(line),
         true <- Json.object?(json),
         name when is_binary(name) <- Json.get(json, "event") do
      {name, json.values}
    else
      _ -> raise InvalidFileError, "Line #{number} of the bid file isn't an event."
    end
  end

  defp play_line!({number, {name, _} = event}, bid) do
    play(bid, event)
  rescue
    _ in [FunctionClauseError, KeyError, MatchError, ArgumentError] ->
      raise InvalidFileError,
            "Line #{number} of the bid file has a “#{name}” event that can't be read."
  end

  @doc "The lines that add events to a file holding `text`."
  def lines(events, text) do
    count = text |> String.split("\n") |> Enum.count(&(String.trim(&1) != ""))
    at = now()

    lines =
      for {{name, values}, id} <- Enum.with_index(events, count + 1) do
        [Jason.encode!(line(id, at, name, values)), "\n"]
      end

    # An editor may have left the last line unfinished.
    unfinished? = text != "" and not String.ends_with?(text, "\n")
    IO.iodata_to_binary(if(unfinished? and lines != [], do: ["\n" | lines], else: lines))
  end

  @doc """
  One line's object: its number, time and task, if any, ahead of the event, so
  the lines read down like a table.
  """
  def line(id, at, name, values) do
    {task, values} = List.keytake(values, "task", 0) || {nil, values}
    Json.object([{"id", id}, {"at", at}] ++ List.wrap(task) ++ [{"event", name} | values])
  end

  # The local time with its distance from UTC, such as 2026-12-16T13:05:10-05:00.
  defp now do
    utc = NaiveDateTime.utc_now(:second)
    local = utc |> NaiveDateTime.to_erl() |> :calendar.universal_time_to_local_time()
    local = NaiveDateTime.from_erl!(local)
    minutes = local |> NaiveDateTime.diff(utc, :second) |> div(60)
    two = &(&1 |> Integer.to_string() |> String.pad_leading(2, "0"))
    sign = if minutes < 0, do: "-", else: "+"

    "#{NaiveDateTime.to_iso8601(local)}#{sign}#{two.(div(abs(minutes), 60))}:#{two.(rem(abs(minutes), 60))}"
  end

  ## The bid, taken apart

  # `order` holds every uuid in `nodes`, in file order. A node is whole when
  # the task belongs to this job; else it is a checklist task's progress.
  defp start({"started", values}) do
    %{
      scratch?: value!(values, "from") == "scratch",
      order: [],
      nodes: %{},
      links: [],
      columns: []
    }
  end

  defp from_json(json) do
    nodes = Json.get(json, "nodes")

    %{
      scratch?: Json.get(json, "fromScratch") == true,
      order: Enum.map(nodes, &Json.get(&1, "uuid")),
      nodes: Map.new(nodes, &{Json.get(&1, "uuid"), &1}),
      links: Json.get(json, "edges"),
      columns: Json.get(json, "tempGroupColumns", Json.object()).values
    }
  end

  defp to_json(bid) do
    Json.object([{"nodes", Enum.map(bid.order, &bid.nodes[&1])}, {"edges", bid.links}])
    |> Json.put_if("fromScratch", true, bid.scratch?)
    |> Json.put_if("tempGroupColumns", Json.object(bid.columns), bid.columns != [])
  end

  defp whole?(bid, uuid) do
    node = bid.nodes[uuid]
    node != nil and (bid.scratch? or Json.get(node, "projectSpecific") == true)
  end

  ## Playing events

  defp play(bid, {"added", values}), do: put_whole(bid, values)

  defp play(bid, {"made-temporary", values}) do
    if List.keymember?(values, "fields", 0),
      do: bid |> drop_node(task!(values)) |> put_whole(values),
      else: change(bid, values, &Json.put(&1, "projectSpecific", true))
  end

  defp play(%{scratch?: true} = bid, {"made-permanent", values}),
    do: change(bid, values, &Json.delete(&1, "projectSpecific"))

  # The task joins the checklist, and so does what hung on it being temporary.
  # Its progress on this job stays.
  defp play(bid, {"made-permanent", values}) do
    bid = change(bid, values, &progress/1)

    nodes =
      Map.new(bid.nodes, fn {other, node} ->
        if whole?(bid, other), do: {other, node}, else: {other, only_temporary(node, bid)}
      end)

    links = Enum.filter(bid.links, &(Json.get(&1, "temp") == true or on_job?(&1, bid)))
    Enum.reduce(bid.order, %{bid | nodes: nodes, links: links}, &prune(&2, &1))
  end

  defp play(bid, {"deleted", values}) do
    uuid = task!(values)
    bid = drop_node(bid, uuid)
    links = Enum.reject(bid.links, &(uuid in [Json.get(&1, "from"), Json.get(&1, "to")]))
    %{bid | links: links}
  end

  defp play(bid, {"turned-into-gate", values}) do
    change(bid, values, &(&1 |> Json.drop(@task_only) |> Json.put("gate", true)))
  end

  defp play(bid, {"turned-into-task", values}), do: change(bid, values, &Json.delete(&1, "gate"))

  defp play(bid, {"completed", values}) do
    change(bid, values, &(&1 |> Json.delete("snoozeUntil") |> Json.put("done", true)))
  end

  defp play(bid, {"reopened", values}), do: change(bid, values, &Json.delete(&1, "done"))

  for {field, set, key, clear} <- @values do
    defp play(bid, {unquote(set), values}) do
      change(bid, values, &Json.put(&1, unquote(field), value!(values, unquote(key))))
    end

    defp play(bid, {unquote(clear), values}),
      do: change(bid, values, &Json.delete(&1, unquote(field)))
  end

  for {field, name, key} <- @contents do
    defp play(bid, {unquote(name), values}) do
      value = value!(values, unquote(key))
      change(bid, values, &Json.put_if(&1, unquote(field), value, value != nil))
    end
  end

  for {field, on, off} <- @flags do
    defp play(bid, {unquote(on), values}),
      do: change(bid, values, &Json.put(&1, unquote(field), true))

    defp play(bid, {unquote(off), values}),
      do: change(bid, values, &Json.delete(&1, unquote(field)))
  end

  for {field, add, remove, key} <- @lists do
    defp play(bid, {unquote(add), values}) do
      change_list(bid, values, unquote(field), &(&1 ++ [value!(values, unquote(key))]))
    end

    defp play(bid, {unquote(remove), values}) do
      change_list(bid, values, unquote(field), &List.delete(&1, value!(values, unquote(key))))
    end
  end

  # An item goes by its id. Its text is the wording at the time.
  defp play(bid, {"item-ticked", values}) do
    item = Json.object([{"id", value!(values, "item")}, {"text", value!(values, "text")}])
    change_list(bid, values, "detailsChecked", &(&1 ++ [item]))
  end

  defp play(bid, {"item-unticked", values}) do
    id = value!(values, "item")

    change_list(bid, values, "detailsChecked", fn items ->
      Enum.reject(items, &(item(&1) == id))
    end)
  end

  defp play(bid, {"linked", values}) do
    %{bid | links: Enum.reject(bid.links, &(ends(&1) == ends!(values))) ++ [link(values)]}
  end

  defp play(bid, {"unlinked", values}) do
    %{bid | links: Enum.reject(bid.links, &(ends(&1) == ends!(values)))}
  end

  # It may have been the checklist's until then.
  defp play(bid, {"link-made-temporary", values}),
    do: play(bid, {"linked", values ++ [{"temporary", true}]})

  # Between two checklist tasks, the link joins the checklist.
  defp play(bid, {"link-made-permanent", values}) do
    bid = change_link(bid, values, &Json.delete(&1, "temp"))

    %{
      bid
      | links: Enum.filter(bid.links, &(ends(&1) != ends!(values) or on_job?(&1, bid)))
    }
  end

  defp play(bid, {"temporary-group-column-changed", values}) do
    group = value!(values, "group")
    column = value!(values, "column")

    columns =
      if column,
        do: List.keystore(bid.columns, group, 0, {group, column}),
        else: List.keydelete(bid.columns, group, 0)

    %{bid | columns: columns}
  end

  # A new whole node goes last, or ahead of the one named.
  defp put_whole(bid, values) do
    uuid = task!(values)
    %Jason.OrderedObject{values: fields} = value!(values, "fields")
    before = value(values, "before")
    at = before && Enum.find_index(bid.order, &(&1 == before))

    %{
      bid
      | nodes: Map.put(bid.nodes, uuid, Json.object([{"uuid", uuid} | fields])),
        order: List.insert_at(List.delete(bid.order, uuid), at || -1, uuid)
    }
  end

  defp drop_node(bid, uuid) do
    %{bid | nodes: Map.delete(bid.nodes, uuid), order: List.delete(bid.order, uuid)}
  end

  # A checklist task has no node until something happens to it.
  defp change(bid, values, change) do
    uuid = task!(values)
    known? = is_map_key(bid.nodes, uuid)
    node = change.(Map.get(bid.nodes, uuid, Json.object([{"uuid", uuid}])))

    prune(
      %{
        bid
        | nodes: Map.put(bid.nodes, uuid, node),
          order: if(known?, do: bid.order, else: bid.order ++ [uuid])
      },
      uuid
    )
  end

  defp change_list(bid, values, field, change) do
    change(bid, values, fn node ->
      list = change.(Json.get(node, field, []))
      Json.put_if(node, field, list, list != [])
    end)
  end

  # Progress with nothing left in it goes.
  defp prune(bid, uuid) do
    if not whole?(bid, uuid) and match?(%{values: [{"uuid", _}]}, bid.nodes[uuid]),
      do: drop_node(bid, uuid),
      else: bid
  end

  defp progress(node) do
    ticked = Files.ticked(node)

    Json.object(Enum.filter(node.values, fn {key, _} -> key in @job_fields end))
    |> Json.put_if("detailsChecked", ticked, ticked != [])
  end

  defp item(ticked), do: Json.get(ticked, "id")

  # A checklist task's box and ranks are the bid's while they name one of its
  # own tasks.
  defp only_temporary(node, bid) do
    ranks = Enum.filter(Json.get(node, "outrankedBy", []), &whole?(bid, &1))
    group = Json.get(node, "group")

    node
    |> Json.put_if("outrankedBy", ranks, ranks != [])
    |> Json.put_if("group", group, group != nil and whole?(bid, group))
  end

  defp on_job?(link, bid) do
    bid.scratch? or whole?(bid, Json.get(link, "from")) or whole?(bid, Json.get(link, "to"))
  end

  defp change_link(bid, values, change) do
    links = Enum.map(bid.links, &if(ends(&1) == ends!(values), do: change.(&1), else: &1))
    %{bid | links: links}
  end

  defp link(values) do
    {from, tag, to} = ends!(values)

    Json.object([{"to", to}])
    |> Json.put_if("from", from, from != nil)
    |> Json.put_if("fromTag", tag, tag != nil)
    |> Json.put_if("temp", true, value(values, "temporary") == true)
  end

  defp ends(link), do: {Json.get(link, "from"), Json.get(link, "fromTag"), Json.get(link, "to")}

  defp ends!(values), do: {value(values, "from"), value(values, "from-tag"), value!(values, "to")}

  defp task!(values), do: value!(values, "task")

  defp value(values, key), do: values |> List.keyfind(key, 0, {key, nil}) |> elem(1)

  defp value!(values, key) do
    case List.keyfind(values, key, 0) do
      {_, value} -> value
      nil -> raise KeyError, key: key, term: values
    end
  end

  ## Working out events

  @doc "The event every bid file begins with."
  def started(from_scratch?) do
    {"started", [{"from", if(from_scratch?, do: "scratch", else: "checklist")}]}
  end

  @doc """
  The events leading from one bid to another. `was_there` and `is_there` hold
  everything on the board at either time, the checklist's included: the uuid
  of each task and the `{from, from_tag, to}` of each link. They tell what was
  deleted from what joined the checklist.
  """
  def between(old, new, was_there, is_there) do
    wanted = from_json(new)

    {from_json(old), []}
    |> delete_gone(is_there)
    |> release_permanent(wanted)
    |> add_whole(wanted, was_there)
    |> change_nodes(wanted)
    |> change_links(wanted, was_there, is_there)
    |> change_columns(wanted)
    |> elem(1)
    |> Enum.reverse()
  end

  # Each event is played as it is found, so the ones after it take up from
  # what it did.
  defp emit({bid, events}, name, values) do
    event = {name, values}
    {play(bid, event), [event | events]}
  end

  defp each(progress, items, step), do: Enum.reduce(items, progress, &step.(&2, &1))

  defp delete_gone({bid, _} = progress, is_there) do
    each(
      progress,
      Enum.reject(bid.order, &(&1 in is_there)),
      &emit(&1, "deleted", [{"task", &2}])
    )
  end

  defp release_permanent({bid, _} = progress, wanted) do
    uuids = Enum.filter(bid.order, &(whole?(bid, &1) and not whole?(wanted, &1)))
    each(progress, uuids, &emit(&1, "made-permanent", [{"task", &2}]))
  end

  defp add_whole(progress, wanted, was_there) do
    whole = Enum.filter(wanted.order, &whole?(wanted, &1))

    each(progress, whole, fn {bid, _} = progress, uuid ->
      if whole?(bid, uuid) do
        progress
      else
        later = whole |> Enum.drop_while(&(&1 != uuid)) |> Enum.find(&whole?(bid, &1))
        name = if uuid in was_there, do: "made-temporary", else: "added"

        emit(
          progress,
          name,
          [{"task", uuid}, {"fields", Json.delete(wanted.nodes[uuid], "uuid")}] ++
            if(later, do: [{"before", later}], else: [])
        )
      end
    end)
  end

  defp change_nodes({bid, _} = progress, wanted) do
    each(progress, Enum.uniq(wanted.order ++ bid.order), fn progress, uuid ->
      node = Map.get(wanted.nodes, uuid, Json.object())

      progress
      |> change_scratch(uuid, node)
      |> switch(uuid, node, "gate", "turned-into-gate", "turned-into-task")
      |> switch(uuid, node, "done", "completed", "reopened")
      |> each(@values, fn progress, {field, set, key, clear} ->
        change_field(progress, uuid, node, field, fn
          nil -> {clear, []}
          value -> {set, [{key, value}]}
        end)
      end)
      |> each(@contents, fn progress, {field, name, key} ->
        change_field(progress, uuid, node, field, &{name, [{key, &1}]})
      end)
      |> each(@flags, fn progress, {field, on, off} ->
        switch(progress, uuid, node, field, on, off)
      end)
      |> each(@lists, fn {bid, _} = progress, {field, add, remove, key} ->
        old = current(bid, uuid, field, [])
        new = Json.get(node, field, [])

        progress
        |> each(old -- new, &emit(&1, remove, [{"task", uuid}, {key, &2}]))
        |> each(new -- old, &emit(&1, add, [{"task", uuid}, {key, &2}]))
      end)
      |> change_ticks(uuid, Json.get(node, "detailsChecked", []))
    end)
  end

  # A reworded item is still the same one, so only ids are compared.
  defp change_ticks({bid, _} = progress, uuid, new) do
    old = current(bid, uuid, "detailsChecked", [])

    missing = fn items, others ->
      Enum.reject(items, &(item(&1) in Enum.map(others, fn other -> item(other) end)))
    end

    values = &[{"task", uuid}, {"item", item(&1)}, {"text", Json.get(&1, "text")}]

    progress
    |> each(missing.(old, new), &emit(&1, "item-unticked", values.(&2)))
    |> each(missing.(new, old), &emit(&1, "item-ticked", values.(&2)))
  end

  # On a bid of its own, temporary is only a mark.
  defp change_scratch({%{scratch?: true}, _} = progress, uuid, node),
    do: switch(progress, uuid, node, "projectSpecific", "made-temporary", "made-permanent")

  defp change_scratch(progress, _uuid, _node), do: progress

  defp switch(progress, uuid, node, field, on, off) do
    change_field(progress, uuid, node, field, &{if(&1 == true, do: on, else: off), []})
  end

  defp change_field({bid, _} = progress, uuid, node, field, event) do
    new = Json.get(node, field)

    if new == current(bid, uuid, field, nil) do
      progress
    else
      {name, values} = event.(new)
      emit(progress, name, [{"task", uuid} | values])
    end
  end

  defp current(bid, uuid, field, default) do
    Json.get(Map.get(bid.nodes, uuid, Json.object()), field, default)
  end

  defp change_links({bid, _} = progress, wanted, was_there, is_there) do
    old = Map.new(bid.links, &{ends(&1), &1})
    new = Map.new(wanted.links, &{ends(&1), &1})
    temporary? = &(Json.get(&1, "temp") == true)

    progress
    |> each(bid.links, fn progress, link ->
      cond do
        is_map_key(new, ends(link)) -> progress
        ends(link) in is_there -> emit(progress, "link-made-permanent", end_values(link))
        true -> emit(progress, "unlinked", end_values(link))
      end
    end)
    |> each(wanted.links, fn progress, link ->
      case old[ends(link)] do
        nil ->
          if temporary?.(link) and ends(link) in was_there,
            do: emit(progress, "link-made-temporary", end_values(link)),
            else: emit(progress, "linked", end_values(link) ++ [{"temporary", temporary?.(link)}])

        was ->
          case {temporary?.(was), temporary?.(link)} do
            {false, true} -> emit(progress, "link-made-temporary", end_values(link))
            {true, false} -> emit(progress, "link-made-permanent", end_values(link))
            _ -> progress
          end
      end
    end)
  end

  defp end_values(link) do
    {from, tag, to} = ends(link)
    if(tag, do: [{"from-tag", tag}], else: [{"from", from}]) ++ [{"to", to}]
  end

  defp change_columns({bid, _} = progress, wanted) do
    groups = Enum.uniq(Enum.map(bid.columns ++ wanted.columns, &elem(&1, 0)))

    each(progress, groups, fn {bid, _} = progress, group ->
      column = value(wanted.columns, group)

      if column == value(bid.columns, group),
        do: progress,
        else:
          emit(progress, "temporary-group-column-changed", [{"group", group}, {"column", column}])
    end)
  end
end
