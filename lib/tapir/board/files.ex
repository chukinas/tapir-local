defmodule Tapir.Board.Files do
  @moduledoc """
  Joins the checklist and a bid into one board, and splits a board back into
  the two. See "The data files" in `docs/requirements.md`. A bid here is what
  its events lead to (see `Tapir.Board.Events`).

  A from-scratch bid holds its whole board alone.
  """

  alias Tapir.Board.{ChecklistItems, Document, InvalidFileError, Json}

  # The fields of a checklist task that belong to one job.
  @job_fields ~w(done notes tempGroup review snoozeUntil)

  @doc "Decodes a file's text. `name` starts the message when it can't be read."
  def decode!(text, name) do
    json =
      case Json.decode(text) do
        {:ok, json} -> json
        {:error, error} -> invalid!("#{name} is not valid JSON: #{Exception.message(error)}")
      end

    unless Json.object?(json), do: invalid!("#{name} is not an object with nodes and edges.")
    unless is_list(Json.get(json, "nodes")), do: invalid!("#{name} is missing a nodes array.")
    unless is_list(Json.get(json, "edges")), do: invalid!("#{name} is missing an edges array.")
    json
  end

  def empty, do: Json.object([{"nodes", []}, {"edges", []}])

  def empty_from_scratch, do: Json.object([{"fromScratch", true}, {"nodes", []}, {"edges", []}])

  def from_scratch?(json), do: Json.get(json, "fromScratch") == true

  ## Joining

  @doc """
  Joins the two files. Returns the board with the checklist file's unknown
  top-level keys and the number of bid entries dropped for naming no
  checklist task.
  """
  def join!(checklist, bid, options \\ []) do
    checklist_nodes = Enum.map(Json.get(checklist, "nodes"), &clean_checklist_node/1)

    by_uuid =
      for node <- checklist_nodes,
          Json.object?(node),
          into: %{},
          do: {Json.get(node, "uuid"), node}

    # A bid entry that isn't an object is passed on for the document to refuse.
    {progress, others} =
      Enum.split_with(Json.get(bid, "nodes"), fn node ->
        Json.object?(node) and is_map_key(by_uuid, Json.get(node, "uuid"))
      end)

    {temporary, orphans} =
      Enum.split_with(others, fn node ->
        not Json.object?(node) or Json.get(node, "projectSpecific") == true
      end)

    joined = Enum.reduce(progress, by_uuid, &join_progress(&2, &1, by_uuid))

    # Two checklist nodes sharing a uuid both reach the duplicate check.
    nodes =
      for node <- checklist_nodes do
        if Json.object?(node), do: joined[Json.get(node, "uuid")], else: node
      end

    edges =
      Enum.map(Json.get(checklist, "edges"), &clean_checklist_edge/1) ++
        Enum.reject(Json.get(bid, "edges"), &checklist_edge?(&1, by_uuid))

    checklist_groups =
      for {uuid, node} <- by_uuid,
          group = Document.group(node),
          group != Document.group(joined[uuid]),
          into: %{},
          do: {uuid, group}

    document =
      bid
      |> Json.put("nodes", nodes ++ temporary)
      |> Json.put("edges", edges)
      |> Document.load!(Keyword.put(options, :checklist_groups, checklist_groups))

    %{
      document: document,
      checklist_extras: Json.drop(checklist, ~w(nodes edges tempGroupColumns)),
      orphan_count: length(orphans)
    }
  end

  defp clean_checklist_node(node) do
    if Json.object?(node) do
      node = Json.drop(node, @job_fields ++ ~w(projectSpecific detailsChecked))
      update_details(node, &ChecklistItems.untick_all/1)
    else
      node
    end
  end

  defp clean_checklist_edge(edge) do
    if Json.object?(edge), do: Json.delete(edge, "temp"), else: edge
  end

  defp join_progress(joined, entry, checklist) do
    uuid = Json.get(entry, "uuid")

    if Json.get(joined[uuid], "template") == true do
      joined
    else
      Map.update!(joined, uuid, fn node ->
        node
        |> join_job_fields(entry)
        |> join_group(entry, checklist)
        |> join_ranks(entry, checklist)
        |> join_ticks(Json.get(entry, "detailsChecked", []))
      end)
    end
  end

  defp join_job_fields(node, entry) do
    # The checklist may have made a gate of it since: a gate is never snoozed.
    entry = if Json.get(node, "gate") == true, do: Json.delete(entry, "snoozeUntil"), else: entry

    for key <- @job_fields, Json.has_key?(entry, key), reduce: node do
      node -> Json.put(node, key, Json.get(entry, key))
    end
  end

  defp join_group(node, entry, checklist) do
    group = Document.group(entry)

    if group && not is_map_key(checklist, group) do
      node |> Json.put("group", group) |> Json.delete("parent")
    else
      node
    end
  end

  defp join_ranks(node, entry, checklist) do
    with false <- Json.get(node, "gate") == true,
         ranks when is_list(ranks) <- Json.get(entry, "outrankedBy"),
         [_ | _] = temporary <- Enum.reject(ranks, &is_map_key(checklist, &1)) do
      permanent = Json.get(node, "outrankedBy")
      Json.put(node, "outrankedBy", if(is_list(permanent), do: permanent, else: []) ++ temporary)
    else
      _ -> node
    end
  end

  # A tick on an item the note lacks is passed over.
  defp join_ticks(node, ticked) do
    ids = Enum.map(ticked, &Json.get(&1, "id"))
    update_details(node, &ChecklistItems.tick(&1, Document.item_ids(node), ids))
  end

  # A bid link between checklist tasks, not marked temporary: the checklist
  # file's own links stand.
  defp checklist_edge?(edge, checklist) do
    Json.object?(edge) and Json.get(edge, "temp") != true and
      is_map_key(checklist, Json.get(edge, "to")) and
      (Json.get(edge, "from") in [nil, ""] or is_map_key(checklist, Json.get(edge, "from")))
  end

  ## Splitting

  @doc "Splits a board into `{checklist, bid}`."
  def split(%Document{} = document, checklist_extras) do
    json = Document.to_json(document)
    temporary = for task <- document.tasks, task.temporary, into: MapSet.new(), do: task.uuid
    checklist_groups = Map.new(document.tasks, &{&1.uuid, &1.checklist_group})

    {checklist_nodes, bid_nodes} =
      Enum.reduce(Json.get(json, "nodes"), {[], []}, fn node, {checklist_nodes, bid_nodes} ->
        uuid = Json.get(node, "uuid")

        if uuid in temporary do
          {checklist_nodes, [node | bid_nodes]}
        else
          {permanent, entry} = split_node(node, temporary, checklist_groups[uuid])
          entries = if entry, do: [entry | bid_nodes], else: bid_nodes
          {[permanent | checklist_nodes], entries}
        end
      end)

    {bid_edges, checklist_edges} =
      Enum.split_with(Json.get(json, "edges"), fn edge ->
        Json.get(edge, "temp") == true or Json.get(edge, "from") in temporary or
          Json.get(edge, "to") in temporary
      end)

    checklist =
      checklist_extras
      |> Json.put("nodes", Enum.reverse(checklist_nodes))
      |> Json.put("edges", checklist_edges)

    bid =
      json
      |> Json.put("nodes", Enum.reverse(bid_nodes))
      |> Json.put("edges", bid_edges)

    {checklist, bid}
  end

  # A checklist task's permanent fields, and its progress on this job: nil
  # when it has none.
  defp split_node(node, temporary, checklist_group) do
    job = for key <- @job_fields, Json.has_key?(node, key), do: {key, Json.get(node, key)}
    group = Json.get(node, "group")
    in_temporary_box? = group in temporary

    {temporary_ranks, permanent_ranks} =
      Enum.split_with(Json.get(node, "outrankedBy", []), &(&1 in temporary))

    ticked = ticked(node)

    progress =
      job ++
        if(in_temporary_box?, do: [{"group", group}], else: []) ++
        if(temporary_ranks != [], do: [{"outrankedBy", temporary_ranks}], else: []) ++
        if(ticked != [], do: [{"detailsChecked", ticked}], else: [])

    permanent_group = if in_temporary_box?, do: checklist_group, else: group

    permanent =
      node
      |> Json.drop(@job_fields ++ ~w(projectSpecific detailsChecked))
      |> Json.put_if("group", permanent_group, permanent_group != nil)
      |> Json.put_if("outrankedBy", permanent_ranks, permanent_ranks != [])
      |> update_details(&ChecklistItems.untick_all/1)

    entry = if progress != [], do: Json.object([{"uuid", Json.get(node, "uuid")} | progress])
    {permanent, entry}
  end

  @doc "The ticked items of a node's permanent note, each with its id and text."
  def ticked(node) do
    for %{ticked: true} = item <-
          ChecklistItems.items(Json.get(node, "details", ""), Document.item_ids(node)),
        do: Json.object([{"id", item.id}, {"text", item.text}])
  end

  defp update_details(node, change) do
    case Json.get(node, "details") do
      details when is_binary(details) -> Json.put(node, "details", change.(details))
      _ -> node
    end
  end

  defp invalid!(message), do: raise(InvalidFileError, message)
end
