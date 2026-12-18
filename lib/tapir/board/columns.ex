defmodule Tapir.Board.Columns do
  @moduledoc """
  The first half of the board's layout: which column each card sits in, and a
  first arrangement of each column that keeps links short and uncrossed.

  An item is a map with an `id`, a size (`w`, `h`), the columns it spans
  (`span`), the first column it may take (`floor`), and whether it may `spill`
  out of a crowded column and is `ranked`. Each comes back with a `layer` (its
  column) and a position (`x`, `y`).
  """

  @card_width 216
  @column_gap 88
  @card_gap 22

  # Past this many tasks, one of the first columns spills right by rank.
  @crowd 3
  @spilling_columns 3

  def card_width, do: @card_width
  def card_gap, do: @card_gap

  @doc """
  Arranges the items. `refit` gives a wide item's height at a width, and
  `ranks_above` each item's higher ranked ones. Returns the items by id and
  the links of every loop, as a set of `{from, to}`.
  """
  def arrange([], _links, _ranks_above, _refit), do: {%{}, MapSet.new()}

  def arrange(items, links, ranks_above, refit) do
    ids = Enum.map(items, & &1.id)
    later = Enum.group_by(links, &elem(&1, 0), &elem(&1, 1))
    before = Enum.group_by(links, &elem(&1, 1), &elem(&1, 0))
    closing = closing_links(ids, before, later)

    feeds =
      Map.new(ids, fn id ->
        {id, before |> Map.get(id, []) |> Enum.reject(&({&1, id} in closing))}
      end)

    layers = assign_layers(items, feeds, later, closing, ranks_above)
    first = layers |> Map.values() |> Enum.min()
    items = Enum.map(items, &Map.put(&1, :layer, layers[&1.id] - first))

    {items, columns} = place_columns(items, refit)
    by_id = Map.new(items, &{&1.id, &1})

    order = items |> stack_columns(length(columns)) |> order_columns(before, later)
    y = order |> settle(by_id, before, later) |> level(order, by_id) |> close_gaps(order, by_id)
    top = y |> Map.values() |> Enum.min()

    placed =
      Map.new(items, fn item ->
        {_x, width} = Enum.at(columns, item.layer)
        x = if item.span == 1, do: item.x + (width - item.w) / 2, else: item.x
        {item.id, %{item | x: x} |> Map.put(:y, y[item.id] - top)}
      end)

    {placed, ring(closing, later)}
  end

  ## Loops

  # A loop has no left-to-right reading, so the links closing one are found
  # with a depth-first walk and set aside. It starts where the work starts, so
  # the link set aside is the one reaching backwards.
  defp closing_links(ids, before, later) do
    roots = Enum.filter(ids, &(Map.get(before, &1, []) == []))

    {_state, closing} =
      Enum.reduce(roots ++ ids, {%{}, MapSet.new()}, fn id, {state, closing} ->
        if state[id], do: {state, closing}, else: walk(id, later, state, closing)
      end)

    closing
  end

  defp walk(id, later, state, closing) do
    {state, closing} =
      Enum.reduce(Map.get(later, id, []), {Map.put(state, id, :open), closing}, fn
        next, {state, closing} ->
          case state[next] do
            :open -> {state, MapSet.put(closing, {id, next})}
            :closed -> {state, closing}
            nil -> walk(next, later, state, closing)
          end
      end)

    {Map.put(state, id, :closed), closing}
  end

  # Every link of each loop, found by walking its closing link back around.
  defp ring(closing, later) do
    for {from, to} = link <- closing, reduce: MapSet.new() do
      ring ->
        path = path([[to]], from, later, MapSet.new([to]))

        path
        |> Enum.zip(tl(path))
        |> Enum.reduce(ring, fn {next, id}, ring -> MapSet.put(ring, {id, next}) end)
        |> MapSet.put(link)
    end
  end

  # The shortest way to `target`, last step first.
  defp path([[target | _] = path | _], target, _later, _seen), do: path

  defp path([[id | _] = path | rest], target, later, seen) do
    next = later |> Map.get(id, []) |> Enum.reject(&(&1 in seen))
    path(rest ++ Enum.map(next, &[&1 | path]), target, later, Enum.into(next, seen))
  end

  ## Columns

  defp assign_layers(items, feeds, later, closing, ranks_above) do
    by_id = Map.new(items, &{&1.id, &1})
    waiting = Map.new(feeds, fn {id, sources} -> {id, length(sources)} end)
    ready = for item <- items, waiting[item.id] == 0, do: item.id
    order = dependency_order(ready, waiting, later, closing, [])
    layers = layer_all(order, by_id, feeds, %{})

    if Enum.any?(items, &(&1.spill and &1.ranked)) do
      first = layers |> Map.values() |> Enum.min()
      relayer = &layer_all(order, by_id, feeds, &1)
      spilling = Enum.filter(items, & &1.spill)

      {layers, _bumps, _spills} =
        Enum.reduce(first..(first + @spilling_columns - 1), {layers, %{}, %{}}, fn column,
                                                                                   state ->
          spill(column, state, spilling, ranks_above, relayer)
        end)

      layers
    else
      layers
    end
  end

  defp dependency_order([], _waiting, _later, _closing, order), do: Enum.reverse(order)

  defp dependency_order([id | rest], waiting, later, closing, order) do
    {ready, waiting} =
      later
      |> Map.get(id, [])
      |> Enum.reject(&({id, &1} in closing))
      |> Enum.flat_map_reduce(waiting, fn next, waiting ->
        left = waiting[next] - 1
        {if(left == 0, do: [next], else: []), Map.put(waiting, next, left)}
      end)

    dependency_order(rest ++ ready, waiting, later, closing, [id | order])
  end

  # One column right of the last column its latest prerequisite spans.
  defp layer_all(order, by_id, feeds, bumps) do
    Enum.reduce(order, %{}, fn id, layers ->
      floor = max(by_id[id].floor, Map.get(bumps, id, 0))

      layer =
        Enum.reduce(feeds[id], floor, fn source, layer ->
          max(layer, layers[source] + by_id[source].span)
        end)

      Map.put(layers, id, layer)
    end)
  end

  # The lowest ranked task of a crowded column moves one column right, with
  # what it feeds, until the column has room or nothing in it is outranked.
  defp spill(column, {layers, bumps, spills} = state, items, ranks_above, relayer) do
    crowd = Enum.filter(items, &(layers[&1.id] == column))

    with true <- length(crowd) > @crowd,
         {count, id} when count > 0 <-
           crowd
           |> Enum.map(&{outranked_count(&1, crowd, spills, ranks_above), &1.id})
           |> Enum.max() do
      bumps = Map.put(bumps, id, column + 1)
      state = {relayer.(bumps), bumps, Map.update(spills, id, 1, &(&1 + 1))}
      spill(column, state, items, ranks_above, relayer)
    else
      _ -> state
    end
  end

  # Between ranked tasks, one spilled more often outranks one spilled less.
  defp outranked_count(item, crowd, spills, ranks_above) do
    count = Map.get(spills, item.id, 0)
    above = Map.get(ranks_above, item.id, MapSet.new())

    Enum.count(crowd, fn other ->
      other_count = Map.get(spills, other.id, 0)

      other.id != item.id and item.ranked and other.ranked and
        if(count == other_count, do: other.id in above, else: other_count > count)
    end)
  end

  # Columns are as wide as their widest card. A wide card stretches across the
  # columns it spans, gaps included, and is measured again at that width.
  defp place_columns(items, refit) do
    count = items |> Enum.map(&(&1.layer + &1.span)) |> Enum.max()
    narrow = items |> Enum.filter(&(&1.span == 1)) |> Enum.group_by(& &1.layer, & &1.w)

    {columns, _x} =
      Enum.map_reduce(0..(count - 1), 0, fn layer, x ->
        width = narrow |> Map.get(layer, [@card_width]) |> Enum.max()
        {{x, width}, x + width + @column_gap}
      end)

    items =
      for item <- items do
        {x, _width} = Enum.at(columns, item.layer)
        item = Map.put(item, :x, x)

        if item.span == 1 do
          item
        else
          {last_x, last_width} = Enum.at(columns, item.layer + item.span - 1)
          width = last_x + last_width - x
          %{item | w: width, h: refit.(item.id, width)}
        end
      end

    {items, columns}
  end

  defp stack_columns(items, count) do
    by_layer = Enum.group_by(items, & &1.layer, & &1.id)
    Enum.map(0..(count - 1), &Map.get(by_layer, &1, []))
  end

  ## Order within each column

  # Sorts each column by the middle of what its cards are linked to, sweeping
  # right then left, to cut crossings.
  defp order_columns(columns, before, later) do
    positions = columns |> Enum.flat_map(&Enum.with_index/1) |> Map.new()

    {columns, _positions} =
      Enum.reduce(0..11, {columns, positions}, fn pass, state ->
        {indexes, sources} = sweep(pass, length(columns), before, later)

        Enum.reduce(indexes, state, fn index, {columns, positions} ->
          column = columns |> Enum.at(index) |> Enum.sort_by(&middle(&1, sources, positions))
          positions = column |> Enum.with_index() |> Enum.into(positions)
          {List.replace_at(columns, index, column), positions}
        end)
      end)

    columns
  end

  # Even passes run left to right, lining up with what comes before; odd ones
  # run back, lining up with what comes after.
  defp sweep(pass, count, before, _later) when rem(pass, 2) == 0 do
    {Enum.drop(0..(count - 1), 1), before}
  end

  defp sweep(_pass, count, _before, later) do
    {0..(count - 1) |> Enum.drop(-1) |> Enum.reverse(), later}
  end

  defp middle(id, sources, positions) do
    values = sources |> Map.get(id, []) |> Enum.map(&positions[&1]) |> Enum.sort()
    half = div(length(values), 2)

    cond do
      values == [] -> positions[id]
      rem(length(values), 2) == 1 -> Enum.at(values, half)
      true -> (Enum.at(values, half - 1) + Enum.at(values, half)) / 2
    end
  end

  ## Height on the page

  @doc """
  Stacks cards in the order given, none overlapping, each as near as possible
  to the centre it would like. Takes `{height, wanted centre}` pairs and
  returns each one's top.
  """
  def stack(cards) do
    {offsets, _} =
      Enum.map_reduce(cards, 0, fn {height, _}, offset ->
        {offset, offset + height + @card_gap}
      end)

    # Neighbours that would overlap are pooled and share their average wish.
    cards
    |> Enum.zip(offsets)
    |> Enum.reduce([], fn {{height, centre}, offset}, pools ->
      pool({centre - height / 2 - offset, 1}, pools)
    end)
    |> Enum.reverse()
    |> Enum.flat_map(fn {value, count} -> List.duplicate(value, count) end)
    |> Enum.zip_with(offsets, &(&1 + &2))
  end

  defp pool({value, count}, [{above, above_count} | pools]) when above > value do
    total = count + above_count
    pool({(value * count + above * above_count) / total, total}, pools)
  end

  defp pool(pool, pools), do: [pool | pools]

  # Each column settles toward the average height of what it is linked to.
  defp settle(columns, by_id, before, later) do
    start = Enum.reduce(columns, %{}, &put_stack(&2, &1, by_id, fn _ -> 0 end))

    Enum.reduce(0..23, start, fn pass, y ->
      {indexes, sources} = sweep(pass, length(columns), before, later)

      Enum.reduce(indexes, y, fn index, y ->
        put_stack(y, Enum.at(columns, index), by_id, fn id ->
          linked = Map.get(sources, id, [id])
          Enum.sum(Enum.map(linked, &centre(&1, y, by_id))) / length(linked)
        end)
      end)
    end)
  end

  defp put_stack(y, column, by_id, wish) do
    tops = column |> Enum.map(&{by_id[&1].h, wish.(&1)}) |> stack()
    column |> Enum.zip(tops) |> Enum.into(y)
  end

  defp centre(id, y, by_id), do: y[id] + by_id[id].h / 2

  # Takes out any drift between the first and last column, so the board reads
  # as a level band rather than a climb.
  defp level(y, columns, by_id) do
    middles =
      for {[_ | _] = column, index} <- Enum.with_index(columns) do
        centres = column |> Enum.map(&centre(&1, y, by_id)) |> Enum.sort()
        {index, Enum.at(centres, div(length(centres), 2))}
      end

    {first, first_middle} = List.first(middles)
    {last, last_middle} = List.last(middles)
    slope = if first == last, do: 0, else: (last_middle - first_middle) / (last - first)

    for {column, index} <- Enum.with_index(columns), id <- column, reduce: y do
      y -> Map.update!(y, id, &(&1 - slope * (index - first)))
    end
  end

  # Caps the gap between neighbours, keeping each column centred where it was.
  defp close_gaps(y, columns, by_id) do
    Enum.reduce(columns, y, fn column, y ->
      case Enum.sort_by(column, &y[&1]) do
        [first, _ | _] = sorted ->
          tops = capped_tops(sorted, y, by_id)
          height = by_id[List.last(sorted)].h
          was = y[first] + y[List.last(sorted)] + height
          now = hd(tops) + List.last(tops) + height
          sorted |> Enum.zip(Enum.map(tops, &(&1 + (was - now) / 2))) |> Enum.into(y)

        _ ->
          y
      end
    end)
  end

  defp capped_tops([first | rest], y, by_id) do
    {tops, _} =
      Enum.map_reduce(rest, {y[first] + by_id[first].h, 0}, fn id, {bottom, shift} ->
        extra = max(0, y[id] - shift - bottom - @card_gap * 3)
        top = y[id] - shift - extra
        {top, {top + by_id[id].h, shift + extra}}
      end)

    [y[first] | tops]
  end
end
