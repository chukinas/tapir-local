defmodule Tapir.Board.Layout do
  @moduledoc """
  Where everything on the board goes. See "Layout" in `docs/requirements.md`.

  Boxes are not laid out: their tasks are, on the same grid as every other
  task, and the box is drawn around wherever they land. Cards then settle a
  column at a time into tight stacks, and everything draws in toward the
  middle of the board.
  """

  alias Tapir.Board.{CardText, Columns, View}

  defstruct nodes: [], links: [], band: nil, width: 0, height: 0, loop?: false

  @box_side 16
  @box_top 8
  @box_bottom 16
  @top_margin 18
  @bottom_margin 40
  @band_side 26
  @band_top 130
  # slack when comparing positions that went through different sums
  @slack 0.5

  @doc """
  Options:

    * `:columns` - the column each card must take, counted from 0, by id. The
      cards keep those columns, as Group Tunnel Vision's do.
    * `:band_column` - the Next Up Band's column, or nil for none. Left out,
      the band goes where the board's outstanding work begins.
  """
  def new(view, options \\ [])

  def new(%View{nodes: []}, _options), do: %__MODULE__{}

  def new(%View{} = view, options) do
    {boxes, cards} = Enum.split_with(view.nodes, &(&1.open_members != []))
    by_id = Map.new(view.nodes, &{&1.id, &1})
    links = card_links(view.links, by_id)
    columns = Keyword.get(options, :columns)
    {items, ring} = arrange(cards, boxes, Enum.map(links, & &1.ends), view, columns)

    cards = Enum.map(cards, &place_card(&1, items[&1.id]))
    placed = settle(boxes, cards, view)
    top = placed |> Enum.map(& &1.y) |> Enum.min()
    placed = Enum.map(placed, &%{&1 | y: &1.y + @top_margin - top})
    positions = Map.new(placed, &{&1.id, &1})

    looped = for %{ends: ends, link: link} <- links, ends in ring, into: MapSet.new(), do: link
    in_ring = for {from, to} <- ring, id <- [from, to], into: MapSet.new(), do: id

    %__MODULE__{
      nodes: Enum.map(view.nodes, &Map.put(positions[&1.id], :loop, &1.id in in_ring)),
      links: Enum.map(view.links, &draw_link(&1, positions, looped)),
      band: band(placed, positions, Keyword.get(options, :band_column, :auto)),
      width: placed |> Enum.map(&(&1.x + &1.w)) |> Enum.max(),
      height: (placed |> Enum.map(&(&1.y + &1.h)) |> Enum.max()) + @bottom_margin,
      loop?: MapSet.size(ring) > 0
    }
  end

  ## Columns

  # A box's own links belong to everything it holds.
  defp card_links(links, by_id) do
    stands_for = fn id ->
      if by_id[id].open_members == [], do: [id], else: by_id[id].open_members
    end

    links =
      for link <- links,
          from <- stands_for.(link.from),
          to <- stands_for.(link.to),
          from != to,
          do: %{ends: {from, to}, link: link}

    Enum.uniq_by(links, & &1.ends)
  end

  defp arrange(cards, boxes, links, view, columns) do
    by_id = Map.new(cards, &{&1.id, &1})
    in_box = for box <- boxes, id <- box.open_members, into: %{}, do: {id, box.id}
    refit = fn id, width -> by_id[id] |> CardText.lines(width) |> CardText.card_height() end

    items =
      for card <- cards do
        {width, height} = size(card)
        parked? = card.temporary_group != nil

        %{
          id: card.id,
          w: width,
          h: height,
          span: card.width,
          box: in_box[card.id],
          # nothing comes before a parked task, so it is held out of the first
          # column, which belongs to the work that starts the job
          floor: (columns && columns[card.id]) || if(parked?, do: 1, else: 0),
          spill: not card.gate and not parked? and columns == nil,
          ranked: card.ranked,
          column: card.column,
          parked: parked?,
          open: open_work?(card)
        }
      end

    run = &Columns.arrange(&1, links, view.ranks_above, refit)
    result = run.(items)

    if columns == nil and Enum.any?(items, & &1.column),
      do: pin_groups(items, result, run, 0, 4),
      else: result
  end

  # A temporary group set to a column is placed against the Next Up Band, only
  # known once everything has landed: lay out, find the band, pin the group
  # and lay out again until nothing moves. A group wanting the column before a
  # band in the first one holds everything else a column further right.
  defp pin_groups(_items, result, _run, _lift, 0), do: result

  defp pin_groups(items, {placed, _ring} = result, run, lift, passes) do
    case placed |> Map.values() |> band_layer() do
      nil ->
        result

      band ->
        lift_more? = band == 0 and Enum.any?(items, &(&1.column == "before"))
        {band, lift} = if lift_more?, do: {1, lift + 1}, else: {band, lift}
        columns = %{"before" => band - 1, "next" => band, "after" => band + 1}

        pinned =
          for item <- items do
            unpinned = if(item.parked, do: 1, else: 0) + lift
            %{item | floor: Map.get(columns, item.column, unpinned)}
          end

        if pinned == items,
          do: result,
          else: pin_groups(pinned, run.(pinned), run, lift, passes - 1)
    end
  end

  # The left-most column holding outstanding work.
  defp band_layer(items) do
    items |> Enum.filter(& &1.open) |> Enum.map(& &1.layer) |> Enum.min(fn -> nil end)
  end

  defp open_work?(node) do
    not node.gate and node.temporary_group == nil and not node.done and not node.snoozed
  end

  defp size(%{gate: true} = gate) do
    {_lines, diameter} = CardText.gate(gate)
    {diameter, diameter}
  end

  defp size(card) do
    width = Columns.card_width()
    {width, card |> CardText.lines(width) |> CardText.card_height()}
  end

  defp place_card(card, item) do
    text =
      if card.gate,
        do: %{title: card |> CardText.gate() |> elem(0), details: [], notes: []},
        else: CardText.lines(card, item.w)

    Map.merge(card, %{
      kind: if(card.gate, do: :gate, else: :card),
      x: item.x,
      y: item.y,
      w: item.w,
      h: item.h,
      layer: item.layer,
      last_layer: item.layer + card.width - 1,
      drawn_in: item.box,
      text: text,
      header: nil
    })
  end

  ## Settling

  # Each box and each card outside one is a unit, and moves as a whole. Units
  # are placed a column at a time, in the column they begin in, so a box
  # answers to the left-most column it spans.
  defp settle(boxes, cards, view) do
    by_id = Map.new(cards, &{&1.id, &1})
    box_units = Enum.map(boxes, &box_unit(&1, by_id, view))

    card_units =
      for card <- cards, card.drawn_in == nil do
        unit(%{card | y: 0}, [], card.layer, card.last_layer, card.y)
      end

    units = box_units ++ card_units

    {placed, _taken} =
      units
      |> Enum.group_by(& &1.first)
      |> Enum.sort_by(&elem(&1, 0))
      |> Enum.reduce({%{}, []}, fn {column, units}, state ->
        place_column(units, column, state, view)
      end)

    units
    |> Enum.map(&placed[&1.id])
    |> draw_to_middle(view.ranks_above)
    |> Enum.flat_map(&[&1.node | &1.members])
  end

  # `want` is the top it would like.
  defp unit(node, members, first, last, want) do
    ids = MapSet.new([node.id | Enum.map(members, & &1.id)])
    %{id: node.id, node: node, members: members, ids: ids, first: first, last: last, want: want}
  end

  # A box measured from its own top, with its tasks stacked inside it.
  defp box_unit(box, by_id, view) do
    members = Enum.map(box.open_members, &by_id[&1])
    x = (members |> Enum.map(& &1.x) |> Enum.min()) - @box_side
    width = (members |> Enum.map(&(&1.x + &1.w)) |> Enum.max()) + @box_side - x
    text = CardText.lines(box, width)
    header = CardText.header(text)

    first = members |> Enum.map(& &1.layer) |> Enum.min()
    last = members |> Enum.map(& &1.last_layer) |> Enum.max()
    average = Enum.sum(Enum.map(members, &middle/1)) / length(members)

    placed = stack_members(members, view)
    top = placed |> Map.values() |> Enum.map(& &1.y) |> Enum.min()
    bottom = placed |> Map.values() |> Enum.map(&(&1.y + &1.h)) |> Enum.max()
    inner_top = header.height + @box_top
    height = inner_top + bottom - top + @box_bottom

    node =
      Map.merge(box, %{
        kind: :box,
        x: x,
        y: 0,
        w: width,
        h: height,
        layer: first,
        last_layer: last,
        drawn_in: nil,
        text: text,
        header: header
      })

    members = for member <- members, do: shift(placed[member.id], inner_top - top)
    unit(node, members, first, last, average - height / 2)
  end

  # A member fed by another sits level with it; the rest stack from the top. A
  # wide member from a column further left holds its stretch of this one.
  defp stack_members(members, view) do
    ids = MapSet.new(members, & &1.id)

    feeds =
      view.links
      |> Enum.filter(&(&1.from in ids and &1.to in ids))
      |> Enum.group_by(& &1.to, & &1.from)

    members
    |> Enum.group_by(& &1.layer)
    |> Enum.sort_by(&elem(&1, 0))
    |> Enum.reduce(%{}, fn {column, members}, placed ->
      held = for {_, other} <- placed, column in other.layer..other.last_layer, do: other

      stacked =
        members
        |> Enum.map(fn member ->
          sources = for id <- Map.get(feeds, member.id, []), node = placed[id], do: middle(node)
          %{id: member.id, member: member, want: median(sources)}
        end)
        |> Enum.sort_by(&if(&1.want, do: {1, &1.want}, else: {0, &1.member.y}))
        |> by_rank(view.ranks_above)

      tops = stacked |> Enum.map(&{&1.member.h, &1.want || &1.member.h / 2}) |> Columns.stack()

      {placed, _below} =
        stacked
        |> Enum.zip(tops)
        |> Enum.reduce({placed, nil}, fn {%{member: member}, top}, {placed, below} ->
          top = if below, do: max(top, below), else: top
          member = %{member | y: clear_of(top, member.h, held)}
          {Map.put(placed, member.id, member), member.y + member.h + gap()}
        end)

      placed
    end)
  end

  defp clear_of(top, height, held) do
    moved =
      Enum.reduce(held, top, fn other, top ->
        bottom = other.y + other.h + gap()
        if top < bottom and top + height + gap() > other.y, do: bottom, else: top
      end)

    if moved == top, do: top, else: clear_of(moved, height, held)
  end

  defp place_column(units, column, {placed, taken}, view) do
    nodes =
      for {_, unit} <- placed, node <- [unit.node | unit.members], into: %{}, do: {node.id, node}

    units =
      units
      |> Enum.map(&%{&1 | want: level_top(&1, nodes, view.links) || &1.want})
      |> Enum.sort_by(&(&1.want + &1.node.h / 2))
      |> by_rank(view.ranks_above)

    # what is already held here, and in the columns anything new reaches into
    reach = Enum.reduce(units, column, &max(&1.last, &2))
    held = Enum.filter(taken, &(&1.first <= reach and &1.last >= column))

    new =
      if held == [] do
        pack(units, best_top(units))
      else
        top = held |> Enum.map(& &1.top) |> Enum.min()
        bottom = held |> Enum.map(& &1.bottom) |> Enum.max()
        count = Enum.count(units, &(&1.want + &1.node.h / 2 < (top + bottom) / 2))
        {above, below} = Enum.split(units, count)
        pack(above, top - stack_height(above)) ++ pack(below, bottom + gap())
      end

    spans =
      for %{node: node} = unit <- new do
        %{first: unit.first, last: unit.last, top: node.y, bottom: node.y + node.h}
      end

    {Enum.into(new, placed, &{&1.id, &1}), spans ++ taken}
  end

  # The top at which the unit's incoming links run level: the middle one's.
  defp level_top(unit, placed, links) do
    own = Map.new([unit.node | unit.members], &{&1.id, &1})

    tops =
      for link <- links,
          target = own[link.to],
          source = placed[link.from],
          # a link running backwards has no level
          source.x + source.w < target.x,
          do: middle(source) - middle(target)

    median(tops)
  end

  defp pack(units, top) do
    {units, _} =
      Enum.map_reduce(units, top, fn unit, top ->
        {move(unit, top), top + unit.node.h + gap()}
      end)

    units
  end

  # Each unit's height with the gap after it.
  defp stack_height(units), do: Enum.sum(Enum.map(units, &(&1.node.h + gap())))

  # Where a rigid stack best meets its units' wishes.
  defp best_top(units) do
    {total, _} =
      Enum.reduce(units, {0, 0}, fn unit, {total, offset} ->
        {total + unit.want - offset, offset + unit.node.h + gap()}
      end)

    total / length(units)
  end

  # Takes the first in order that nothing left to place outranks.
  defp by_rank([], _ranks_above), do: []

  defp by_rank(entries, ranks_above) do
    ids = Enum.map(entries, & &1.id)

    index =
      Enum.find_index(entries, fn entry ->
        above = Map.get(ranks_above, entry.id, MapSet.new())
        not Enum.any?(ids, &(&1 != entry.id and &1 in above))
      end)

    {entry, rest} = List.pop_at(entries, index || 0)
    [entry | by_rank(rest, ranks_above)]
  end

  ## Drawing in

  # Units take the free spot nearest the board's midline, those nearest it
  # first, until nothing moves. Nothing passes a unit it is ranked against.
  defp draw_to_middle(units, ranks_above) do
    top = units |> Enum.map(& &1.node.y) |> Enum.min()
    bottom = units |> Enum.map(&(&1.node.y + &1.node.h)) |> Enum.max()
    ids = Enum.map(units, & &1.id)

    neighbours =
      Map.new(units, fn unit ->
        others =
          for other <- units,
              other.id != unit.id,
              other.first <= unit.last and other.last >= unit.first,
              do: {other.id, ranked_against?(unit, other, ranks_above)}

        {unit.id, others}
      end)

    by_id = units |> Map.new(&{&1.id, &1}) |> draw_in(ids, neighbours, (top + bottom) / 2, 8)
    Enum.map(ids, &by_id[&1])
  end

  defp draw_in(units, _ids, _neighbours, _centre, 0), do: units

  defp draw_in(units, ids, neighbours, centre, passes) do
    moved =
      ids
      |> Enum.sort_by(&abs(middle(units[&1].node) - centre))
      |> Enum.reduce(units, fn id, units ->
        others = Enum.map(neighbours[id], fn {other, ranked?} -> {units[other].node, ranked?} end)
        unit = units[id]
        top = nearest_free(unit.node, others, centre - unit.node.h / 2)
        if top == unit.node.y, do: units, else: %{units | id => move(unit, top - unit.node.y)}
      end)

    if moved == units, do: units, else: draw_in(moved, ids, neighbours, centre, passes - 1)
  end

  defp nearest_free(%{y: y, h: height}, others, centred) do
    above = &(&1.y - gap() - height)
    below = &(&1.y + &1.h + gap())

    allowed? = fn top ->
      Enum.all?(others, fn {other, ranked?} ->
        free? = top <= above.(other) + @slack or top >= below.(other) - @slack

        keeps_rank? =
          cond do
            not ranked? -> true
            other.y >= y + height -> top <= above.(other) + @slack
            other.y + other.h <= y -> top >= below.(other) - @slack
            true -> true
          end

        free? and keeps_rank?
      end)
    end

    candidates = [centred | Enum.flat_map(others, fn {o, _} -> [above.(o), below.(o)] end)]

    Enum.reduce(candidates, y, fn top, best ->
      if abs(top - centred) < abs(best - centred) - @slack and allowed?.(top), do: top, else: best
    end)
  end

  defp ranked_against?(a, b, ranks_above) do
    outranked_by? = fn lower, upper ->
      Enum.any?(lower.ids, fn id ->
        not MapSet.disjoint?(Map.get(ranks_above, id, MapSet.new()), upper.ids)
      end)
    end

    outranked_by?.(a, b) or outranked_by?.(b, a)
  end

  defp move(unit, by) do
    %{unit | node: shift(unit.node, by), members: Enum.map(unit.members, &shift(&1, by))}
  end

  defp shift(node, by), do: %{node | y: node.y + by}
  defp middle(node), do: node.y + node.h / 2
  defp gap, do: Columns.card_gap()

  # The middle one, never a blend, so one link runs level.
  defp median([]), do: nil
  defp median(values), do: values |> Enum.sort() |> Enum.at(div(length(values) - 1, 2))

  ## The Next Up Band

  # It fits its column's cards side to side. A card in a box stretches it past
  # the box's own top and bottom.
  defp band(nodes, by_id, wanted) do
    tasks = Enum.filter(nodes, &(&1.kind == :card and &1.temporary_group == nil))
    first = if wanted == :auto, do: open_layer(tasks), else: wanted
    column = Enum.filter(tasks, &(&1.layer == first))

    if column != [] do
      spans = Enum.map(column, &if(&1.drawn_in, do: by_id[&1.drawn_in], else: &1))
      x = (column |> Enum.map(& &1.x) |> Enum.min()) - @band_side
      y = (spans |> Enum.map(& &1.y) |> Enum.min()) - @band_top

      %{
        x: x,
        y: y,
        w: (column |> Enum.map(&(&1.x + &1.w)) |> Enum.max()) + @band_side - x,
        h: (spans |> Enum.map(&(&1.y + &1.h)) |> Enum.max()) + @band_top - y
      }
    end
  end

  @doc "The column the Next Up Band stands on, or nil."
  def band_column(%__MODULE__{nodes: nodes}) do
    nodes |> Enum.filter(&(&1.kind == :card and &1.temporary_group == nil)) |> open_layer()
  end

  defp open_layer(nodes) do
    nodes |> Enum.filter(&open_work?/1) |> Enum.map(& &1.layer) |> Enum.min(fn -> nil end)
  end

  ## Links

  defp draw_link(link, by_id, looped) do
    from = by_id[link.from]
    to = by_id[link.to]
    {x1, y1} = {from.x + from.w, middle(from)}
    {x2, y2} = {to.x, middle(to)}

    # one running right to left loops up and around
    {reach, y3, y4} =
      if x2 > x1,
        do: {max(36, (x2 - x1) * 0.5), y1, y2},
        else: {70, y1, min(from.y, to.y) - 34}

    points = [{x1, y1}, {x1 + reach, y3}, {x2 - reach, y4}, {x2, y2}]
    [start | curve] = Enum.map(points, fn {x, y} -> "#{n(x)} #{n(y)}" end)

    Map.merge(link, %{
      path: "M #{start} C #{Enum.join(curve, ", ")}",
      title: "#{from.description} → #{to.description}",
      back: to.x <= from.x,
      # a link to a task in a box rides over the box's wall
      over: from.drawn_in != nil or to.drawn_in != nil,
      loop: link in looped
    })
  end

  @doc "A coordinate as text, to a hundredth of a pixel."
  def n(number) when is_integer(number), do: Integer.to_string(number)
  def n(number), do: :erlang.float_to_binary(number, [:compact, decimals: 2])
end
